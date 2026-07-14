import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:onnxruntime/onnxruntime.dart';

/// Embeds text into a 384-dim vector using the bundled MiniLM ONNX model.
/// Dart port of `OnnxEmbedder` from the original app: WordPiece tokenizer,
/// mean-pooling of `last_hidden_state` over the attention mask.
class Embedder {
  static const int _maxTokens = 128;
  static const int _hiddenSize = 384;
  static const int _padTokenId = 0;
  static const int _clsTokenId = 101;
  static const int _sepTokenId = 102;
  static const int _unkTokenId = 100;

  OrtSession? _session;
  Map<String, int>? _vocab;
  bool _loaded = false;
  bool _failed = false;

  Future<List<double>> embed(String text) async {
    debugPrint('DragDebug embed() called for "$text"');
    await _ensureLoaded();
    if (_failed) {
      debugPrint('DragDebug embed() aborting, embedder previously failed to load');
      return <double>[];
    }

    final List<int> tokenIds = _tokenize(text.toLowerCase());
    final Int64List inputIds = _buildInputIds(tokenIds);
    final Int64List attentionMask = _buildAttentionMask(inputIds);
    final Int64List tokenTypeIds = Int64List(_maxTokens);

    final OrtValueTensor inputIdsTensor = OrtValueTensor.createTensorWithDataList(inputIds, <int>[1, _maxTokens]);
    final OrtValueTensor attentionMaskTensor =
        OrtValueTensor.createTensorWithDataList(attentionMask, <int>[1, _maxTokens]);
    final OrtValueTensor tokenTypeIdsTensor =
        OrtValueTensor.createTensorWithDataList(tokenTypeIds, <int>[1, _maxTokens]);

    final OrtRunOptions runOptions = OrtRunOptions();
    final List<OrtValue?> outputs = _session!.run(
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

  Future<void> _ensureLoaded() async {
    if (_loaded || _failed) {
      return;
    }
    try {
      OrtEnv.instance.init();
      final OrtSessionOptions options = OrtSessionOptions();
      final ByteData modelBytes = await rootBundle.load('assets/model/model.onnx');
      _session = OrtSession.fromBuffer(modelBytes.buffer.asUint8List(), options);
      options.release();

      final String vocabText = await rootBundle.loadString('assets/model/vocab.txt');
      final List<String> vocabLines = vocabText.split('\n').map((String w) => w.trim()).toList();
      final Map<String, int> vocab = <String, int>{};
      for (int i = 0; i < vocabLines.length; i++) {
        if (vocabLines[i].isNotEmpty) {
          vocab[vocabLines[i]] = i;
        }
      }
      _vocab = vocab;

      _loaded = true;
      debugPrint('DragDebug embedder model+vocab loaded OK');
    } catch (e, st) {
      _failed = true;
      debugPrint('DragDebug embedder load FAILED: $e\n$st');
    }
  }

  List<int> _tokenize(String text) {
    final List<int> tokens = <int>[];
    for (final String word in text.split(' ').where((String w) => w.isNotEmpty)) {
      final int? direct = _vocab![word];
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
          final int? subId = _vocab![candidate];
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

  static Int64List _buildInputIds(List<int> tokenIds) {
    final Int64List ids = Int64List(_maxTokens);
    ids[0] = _clsTokenId;
    final int contentLen = tokenIds.length < _maxTokens - 2 ? tokenIds.length : _maxTokens - 2;
    for (int i = 0; i < contentLen; i++) {
      ids[i + 1] = tokenIds[i];
    }
    ids[contentLen + 1] = _sepTokenId;
    return ids;
  }

  static Int64List _buildAttentionMask(Int64List inputIds) {
    final Int64List mask = Int64List(_maxTokens);
    for (int i = 0; i < _maxTokens; i++) {
      mask[i] = inputIds[i] != _padTokenId ? 1 : 0;
    }
    return mask;
  }

  static List<double> _meanPool(List<dynamic> tokenEmbeddings, Int64List attentionMask) {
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
}
