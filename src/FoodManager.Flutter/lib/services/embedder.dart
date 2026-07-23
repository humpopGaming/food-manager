import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:onnxruntime/onnxruntime.dart';

const int _maxTokens = 128;
const int _hiddenSize = 384;
const int _padTokenId = 0;
const int _clsTokenId = 101;
const int _sepTokenId = 102;
const int _unkTokenId = 100;

/// Embeds text into a 384-dim vector using the bundled MiniLM ONNX model.
/// Dart port of `OnnxEmbedder` from the original app: WordPiece tokenizer,
/// mean-pooling of `last_hidden_state` over the attention mask.
///
/// Model loading (~5-6s cold) and inference both run on a dedicated,
/// long-lived worker isolate spawned on first use — `OrtSession.run()` is a
/// blocking FFI call, so doing this on the calling isolate previously froze
/// the UI thread long enough to trigger an Android ANR on add-item.
class Embedder {
  SendPort? _workerCommandPort;
  bool _failed = false;
  Future<void>? _readyFuture;

  Future<List<double>> embed(String text) async {
    debugPrint('DragDebug embed() called for "$text"');
    await (_readyFuture ??= _spawnWorker());
    if (_failed || _workerCommandPort == null) {
      debugPrint('DragDebug embed() aborting, embedder previously failed to load');
      return <double>[];
    }

    final ReceivePort replyPort = ReceivePort();
    _workerCommandPort!.send(_EmbedRequest(text, replyPort.sendPort));
    final _EmbedResponse response = await replyPort.first as _EmbedResponse;
    replyPort.close();
    return response.vector;
  }

  Future<void> _spawnWorker() async {
    try {
      final ByteData modelData = await rootBundle.load('assets/model/model.onnx');
      final String vocabText = await rootBundle.loadString('assets/model/vocab.txt');
      final TransferableTypedData transferableModel =
          TransferableTypedData.fromList(<Uint8List>[modelData.buffer.asUint8List()]);

      final ReceivePort initPort = ReceivePort();
      final Completer<void> ready = Completer<void>();
      late final StreamSubscription<dynamic> subscription;
      subscription = initPort.listen((dynamic message) {
        if (message is SendPort) {
          _workerCommandPort = message;
        } else if (message is _ReadyMessage) {
          if (message.success) {
            debugPrint('DragDebug embedder model+vocab loaded OK');
          } else {
            _failed = true;
            debugPrint('DragDebug embedder load FAILED: ${message.error}');
          }
          subscription.cancel();
          initPort.close();
          if (!ready.isCompleted) {
            ready.complete();
          }
        }
      });

      await Isolate.spawn(_workerMain, _InitMessage(initPort.sendPort, transferableModel, vocabText));
      await ready.future;
    } catch (e, st) {
      _failed = true;
      debugPrint('DragDebug embedder load FAILED: $e\n$st');
    }
  }
}

class _InitMessage {
  _InitMessage(this.replyTo, this.modelBytes, this.vocabText);

  final SendPort replyTo;
  final TransferableTypedData modelBytes;
  final String vocabText;
}

class _ReadyMessage {
  _ReadyMessage({required this.success, this.error});

  final bool success;
  final String? error;
}

class _EmbedRequest {
  _EmbedRequest(this.text, this.replyPort);

  final String text;
  final SendPort replyPort;
}

class _EmbedResponse {
  _EmbedResponse(this.vector);

  final List<double> vector;
}

/// Entry point for the worker isolate: owns `OrtEnv`/`OrtSession`/vocab for
/// the app's lifetime and serially processes embed requests. `OrtEnv` is
/// per-isolate static state, so this isolate builds its own session rather
/// than reusing anything from the main isolate.
Future<void> _workerMain(_InitMessage init) async {
  final ReceivePort commandPort = ReceivePort();
  init.replyTo.send(commandPort.sendPort);

  late final OrtSession session;
  late final Map<String, int> vocab;
  try {
    final Uint8List modelBytes = init.modelBytes.materialize().asUint8List();
    final OrtSessionOptions options = OrtSessionOptions();
    session = OrtSession.fromBuffer(modelBytes, options);
    options.release();

    final Map<String, int> parsedVocab = <String, int>{};
    final List<String> vocabLines = init.vocabText.split('\n');
    for (int i = 0; i < vocabLines.length; i++) {
      final String word = vocabLines[i].trim();
      if (word.isNotEmpty) {
        parsedVocab[word] = i;
      }
    }
    vocab = parsedVocab;
  } catch (e) {
    init.replyTo.send(_ReadyMessage(success: false, error: e.toString()));
    return;
  }
  init.replyTo.send(_ReadyMessage(success: true));

  await for (final dynamic message in commandPort) {
    if (message is! _EmbedRequest) {
      continue;
    }
    try {
      final List<double> vector = _embed(message.text, session, vocab);
      message.replyPort.send(_EmbedResponse(vector));
    } catch (e) {
      message.replyPort.send(_EmbedResponse(<double>[]));
    }
  }
}

List<double> _embed(String text, OrtSession session, Map<String, int> vocab) {
  final List<int> tokenIds = _tokenize(text.toLowerCase(), vocab);
  final Int64List inputIds = _buildInputIds(tokenIds);
  final Int64List attentionMask = _buildAttentionMask(inputIds);
  final Int64List tokenTypeIds = Int64List(_maxTokens);

  final OrtValueTensor inputIdsTensor = OrtValueTensor.createTensorWithDataList(inputIds, <int>[1, _maxTokens]);
  final OrtValueTensor attentionMaskTensor =
      OrtValueTensor.createTensorWithDataList(attentionMask, <int>[1, _maxTokens]);
  final OrtValueTensor tokenTypeIdsTensor =
      OrtValueTensor.createTensorWithDataList(tokenTypeIds, <int>[1, _maxTokens]);

  final OrtRunOptions runOptions = OrtRunOptions();
  final List<OrtValue?> outputs = session.run(
    runOptions,
    <String, OrtValue>{
      'input_ids': inputIdsTensor,
      'attention_mask': attentionMaskTensor,
      'token_type_ids': tokenTypeIdsTensor,
    },
    <String>['last_hidden_state'],
  );

  inputIdsTensor.release();
  attentionMaskTensor.release();
  tokenTypeIdsTensor.release();
  runOptions.release();

  // Shape [1, maxTokens, hiddenSize].
  final List<dynamic> sequence = (outputs.first!.value as List<dynamic>).first as List<dynamic>;
  outputs.first!.release();

  return _meanPool(sequence, attentionMask);
}

List<int> _tokenize(String text, Map<String, int> vocab) {
  final List<int> tokens = <int>[];
  for (final String word in text.split(' ').where((String w) => w.isNotEmpty)) {
    final int? direct = vocab[word];
    if (direct != null) {
      tokens.add(direct);
      continue;
    }

    String remaining = word;
    bool isFirst = true;
    while (remaining.isNotEmpty) {
      bool found = false;
      for (int len = remaining.length; len > 0; len--) {
        final String candidate = isFirst ? remaining.substring(0, len) : '##${remaining.substring(0, len)}';
        final int? subId = vocab[candidate];
        if (subId != null) {
          tokens.add(subId);
          remaining = remaining.substring(len);
          isFirst = false;
          found = true;
          break;
        }
      }
      if (!found) {
        tokens.add(_unkTokenId);
        break;
      }
    }
  }
  return tokens;
}

Int64List _buildInputIds(List<int> tokenIds) {
  final Int64List ids = Int64List(_maxTokens);
  ids[0] = _clsTokenId;
  final int contentLen = tokenIds.length < _maxTokens - 2 ? tokenIds.length : _maxTokens - 2;
  for (int i = 0; i < contentLen; i++) {
    ids[i + 1] = tokenIds[i];
  }
  ids[contentLen + 1] = _sepTokenId;
  return ids;
}

Int64List _buildAttentionMask(Int64List inputIds) {
  final Int64List mask = Int64List(_maxTokens);
  for (int i = 0; i < _maxTokens; i++) {
    mask[i] = inputIds[i] != _padTokenId ? 1 : 0;
  }
  return mask;
}

List<double> _meanPool(List<dynamic> tokenEmbeddings, Int64List attentionMask) {
  final List<double> pooled = List<double>.filled(_hiddenSize, 0);
  int count = 0;
  for (int t = 0; t < _maxTokens; t++) {
    if (attentionMask[t] == 0) {
      continue;
    }
    count++;
    final List<dynamic> row = tokenEmbeddings[t] as List<dynamic>;
    for (int h = 0; h < _hiddenSize; h++) {
      pooled[h] += (row[h] as num).toDouble();
    }
  }
  if (count > 0) {
    for (int h = 0; h < _hiddenSize; h++) {
      pooled[h] /= count;
    }
  }
  return pooled;
}
