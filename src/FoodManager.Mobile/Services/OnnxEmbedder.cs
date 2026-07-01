using FoodManager.Shared.Services;
using Microsoft.ML.OnnxRuntime;
using Microsoft.ML.OnnxRuntime.Tensors;

namespace FoodManager.Mobile.Services;

public sealed class OnnxEmbedder : IEmbedder, IDisposable
{
    private const int MaxTokens = 128;
    private const long PadTokenId = 0;
    private const long ClsTokenId = 101;
    private const long SepTokenId = 102;
    private const long UnkTokenId = 100;

    private InferenceSession? _session;
    private Dictionary<string, long>? _vocab;
    private bool _loaded;
    private bool _failed;

    public async Task<float[]> EmbedAsync(string text)
    {
        await EnsureLoadedAsync();
        if (_failed) return [];

        var tokenIds = Tokenize(text.ToLowerInvariant());
        var inputIds = BuildInputIds(tokenIds);
        var attentionMask = BuildAttentionMask(inputIds);
        var tokenTypeIds = new long[MaxTokens];

        var inputIdsTensor = new DenseTensor<long>(inputIds, [1, MaxTokens]);
        var attentionMaskTensor = new DenseTensor<long>(attentionMask, [1, MaxTokens]);
        var tokenTypeIdsTensor = new DenseTensor<long>(tokenTypeIds, [1, MaxTokens]);

        var inputs = new List<NamedOnnxValue>
        {
            NamedOnnxValue.CreateFromTensor("input_ids", inputIdsTensor),
            NamedOnnxValue.CreateFromTensor("attention_mask", attentionMaskTensor),
            NamedOnnxValue.CreateFromTensor("token_type_ids", tokenTypeIdsTensor),
        };

        using var results = _session!.Run(inputs);

        // last_hidden_state shape: [1, seq_len, 384] — mean pool over seq_len
        var output = results.FirstOrDefault(r => r.Name == "last_hidden_state")
            ?? results.FirstOrDefault(r => r.Name == "token_embeddings")
            ?? results.First();
        var tokenEmbeddings = output.AsEnumerable<float>().ToArray();

        return MeanPool(tokenEmbeddings, attentionMask, sequenceLength: MaxTokens, hiddenSize: 384);
    }

    private async Task EnsureLoadedAsync()
    {
        if (_loaded || _failed) return;

        try
        {
            var modelPath = Path.Combine(FileSystem.CacheDirectory, "minilm_model.onnx");
            if (!File.Exists(modelPath) || new FileInfo(modelPath).Length == 0)
            {
                await using var modelStream = await FileSystem.OpenAppPackageFileAsync("model/model.onnx");
                await using var fileStream = File.Create(modelPath);
                await modelStream.CopyToAsync(fileStream);
            }

            _session = new InferenceSession(modelPath, new SessionOptions());

            await using var vocabStream = await FileSystem.OpenAppPackageFileAsync("model/vocab.txt");
            using var reader = new StreamReader(vocabStream);
            var vocabText = await reader.ReadToEndAsync();
            _vocab = vocabText
                .Split('\n', StringSplitOptions.RemoveEmptyEntries)
                .Select((word, idx) => (word: word.Trim(), idx))
                .Where(t => !string.IsNullOrEmpty(t.word))
                .ToDictionary(t => t.word, t => (long)t.idx);

            _loaded = true;
        }
        catch (Exception ex)
        {
            System.Diagnostics.Debug.WriteLine($"[OnnxEmbedder] Failed to load model: {ex.Message}");
            _failed = true;
        }
    }

    private long[] Tokenize(string text)
    {
        var tokens = new List<long>();
        foreach (var word in text.Split(' ', StringSplitOptions.RemoveEmptyEntries))
        {
            if (_vocab!.TryGetValue(word, out var id))
            {
                tokens.Add(id);
                continue;
            }

            var remaining = word;
            var wordTokens = new List<long>();
            var isFirst = true;
            while (remaining.Length > 0)
            {
                var found = false;
                for (var len = remaining.Length; len > 0; len--)
                {
                    var candidate = isFirst ? remaining[..len] : "##" + remaining[..len];
                    if (_vocab!.TryGetValue(candidate, out var subId))
                    {
                        wordTokens.Add(subId);
                        remaining = remaining[len..];
                        isFirst = false;
                        found = true;
                        break;
                    }
                }
                if (!found) { wordTokens.Add(UnkTokenId); break; }
            }
            tokens.AddRange(wordTokens);
        }
        return [.. tokens];
    }

    private static long[] BuildInputIds(long[] tokenIds)
    {
        var ids = new long[MaxTokens];
        ids[0] = ClsTokenId;
        var contentLen = Math.Min(tokenIds.Length, MaxTokens - 2);
        for (var i = 0; i < contentLen; i++) ids[i + 1] = tokenIds[i];
        ids[contentLen + 1] = SepTokenId;
        return ids;
    }

    private static long[] BuildAttentionMask(long[] inputIds)
    {
        var mask = new long[MaxTokens];
        for (var i = 0; i < MaxTokens; i++)
            mask[i] = inputIds[i] != PadTokenId ? 1L : 0L;
        return mask;
    }

    private static float[] MeanPool(float[] tokenEmbeddings, long[] attentionMask, int sequenceLength, int hiddenSize)
    {
        var pooled = new float[hiddenSize];
        var count = 0;
        for (var t = 0; t < sequenceLength; t++)
        {
            if (attentionMask[t] == 0) continue;
            count++;
            for (var h = 0; h < hiddenSize; h++)
                pooled[h] += tokenEmbeddings[t * hiddenSize + h];
        }
        if (count > 0)
            for (var h = 0; h < hiddenSize; h++) pooled[h] /= count;
        return pooled;
    }

    public void Dispose() => _session?.Dispose();
}
