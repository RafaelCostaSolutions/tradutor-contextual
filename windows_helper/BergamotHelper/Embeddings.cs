using System.Text.Json.Nodes;
using Microsoft.ML.OnnxRuntime;
using Microsoft.ML.OnnxRuntime.Tensors;
using Microsoft.ML.Tokenizers;

namespace BergamotHelper;

/// <summary>
/// Embeddings contextuais multilíngues para o alinhamento palavra a
/// palavra: paraphrase-multilingual-MiniLM-L12-v2 (Apache-2.0, cobre
/// os 11 idiomas) em ONNX int8 (~118 MB) + tokenizer SentencePiece.
///
/// Download único, de revisões fixadas do Hugging Face, com SHA-256
/// conferido. Depois roda 100% local/offline no onnxruntime.
/// Pasta: %LOCALAPPDATA%\TradutorContextual\models\embeddings\
///        paraphrase-multilingual-MiniLM-L12-v2\
/// </summary>
internal sealed class Embeddings(string embeddingsDir) : IDisposable
{
    private const int Dimension = 384;
    private const int MaxTokens = 512; // max_position_embeddings do modelo

    private sealed record Asset(string FileName, string Url, string Sha256, long Size);

    private static readonly Asset[] Assets =
    [
        new("model_int8.onnx",
            "https://huggingface.co/Xenova/paraphrase-multilingual-MiniLM-L12-v2" +
            "/resolve/2c4055b12046f11709e9df2c122e59ffbdc2f900/onnx/model_int8.onnx",
            "d6ea442ff6a891daefed7c83b2f596fc5dc66bf697e4d006236f64f34bbcf4c8",
            118_054_609),
        new("sentencepiece.bpe.model",
            "https://huggingface.co/sentence-transformers/paraphrase-multilingual-MiniLM-L12-v2" +
            "/resolve/e8f8c211226b894fcb81acc59f3b34ba3efd5f42/sentencepiece.bpe.model",
            "cfc8146abe2a0488e9e2a0c56de7952f7c11ab059eca145a0a727afce0db2865",
            5_069_051),
    ];

    private static readonly HttpClient Http = CreateHttpClient();

    private SentencePieceTokenizer? _tokenizer;
    private InferenceSession? _session;

    private static HttpClient CreateHttpClient()
    {
        var client = new HttpClient { Timeout = TimeSpan.FromMinutes(30) };
        client.DefaultRequestHeaders.UserAgent.ParseAdd(
            $"TradutorContextual/{Program.HelperVersion}");
        return client;
    }

    private string ModelDir =>
        Path.Combine(embeddingsDir, "paraphrase-multilingual-MiniLM-L12-v2");

    internal bool Ready => Assets.All(asset =>
    {
        var path = Path.Combine(ModelDir, asset.FileName);
        return File.Exists(path) && new FileInfo(path).Length == asset.Size;
    });

    internal async Task EnsureDownloadedAsync()
    {
        Directory.CreateDirectory(ModelDir);
        foreach (var asset in Assets)
        {
            var destination = Path.Combine(ModelDir, asset.FileName);
            if (File.Exists(destination)
                && new FileInfo(destination).Length == asset.Size
                && await BergamotModels.Sha256HexAsync(destination) == asset.Sha256)
                continue;
            await DownloadAssetAsync(asset, destination);
        }
    }

    private static async Task DownloadAssetAsync(Asset asset, string destination)
    {
        var temp = destination + ".tmp";
        try
        {
            using var response = await Http.GetAsync(
                asset.Url, HttpCompletionOption.ResponseHeadersRead);
            response.EnsureSuccessStatusCode();
            await using var network = await response.Content.ReadAsStreamAsync();
            await using var file = File.Create(temp);
            await network.CopyToAsync(file);
        }
        catch (Exception error)
        {
            TryDelete(temp);
            throw new HelperException(
                "DOWNLOAD_FAILED",
                "Falha ao baixar o modelo de embeddings " +
                $"(precisa de internet na primeira vez): {HelperException.Describe(error)}");
        }
        var actual = await BergamotModels.Sha256HexAsync(temp);
        if (actual != asset.Sha256)
        {
            TryDelete(temp);
            throw new HelperException(
                "HASH_MISMATCH",
                $"Hash não confere em {asset.FileName}; download " +
                "descartado. Tente de novo.");
        }
        File.Move(temp, destination, overwrite: true);
    }

    /// <summary>
    /// Vetores contextuais por subpalavra, com offsets UTF-16 no texto
    /// original (iguais aos índices de String no Dart). Tokens
    /// especiais &lt;s&gt;/&lt;/s&gt; entram no modelo, mas não na resposta.
    /// </summary>
    internal JsonObject Embed(string text)
    {
        if (!Ready)
            throw new HelperException(
                "EMBEDDINGS_NOT_INSTALLED",
                "Modelo de embeddings ainda não baixado. Toque em " +
                "“Baixar pacotes offline” com internet (uma vez só).");
        EnsureLoaded();

        var encoded = _tokenizer!.EncodeToTokens(text, out _);
        // Corta no limite do modelo mantendo o </s> final.
        var tokens = encoded.Count <= MaxTokens
            ? encoded
            : encoded.Take(MaxTokens - 1).Append(encoded[^1]).ToList();

        var ids = tokens.Select(t => MapId(t.Id)).ToArray();
        var mask = Enumerable.Repeat(1L, ids.Length).ToArray();
        var zeros = new long[ids.Length];
        var inputs = new List<NamedOnnxValue>
        {
            NamedOnnxValue.CreateFromTensor(
                "input_ids", new DenseTensor<long>(ids, [1, ids.Length])),
            NamedOnnxValue.CreateFromTensor(
                "attention_mask", new DenseTensor<long>(mask, [1, ids.Length])),
        };
        if (_session!.InputMetadata.ContainsKey("token_type_ids"))
        {
            inputs.Add(NamedOnnxValue.CreateFromTensor(
                "token_type_ids", new DenseTensor<long>(zeros, [1, ids.Length])));
        }

        using var results = _session.Run(inputs);
        var hidden = results[0].AsTensor<float>();

        var resultTokens = new JsonArray();
        for (var i = 0; i < tokens.Count; i++)
        {
            var token = tokens[i];
            if (token.Value is "<s>" or "</s>" or "<pad>") continue;
            var (start, end) = OriginalOffsets(token, text.Length);
            var vector = new JsonArray();
            for (var j = 0; j < Dimension; j++)
                vector.Add(Math.Round((double)hidden[0, i, j], 6));
            resultTokens.Add(new JsonObject
            {
                ["start"] = start,
                ["end"] = end,
                ["vector"] = vector,
            });
        }
        return new JsonObject
        {
            ["dimension"] = Dimension,
            ["tokens"] = resultTokens,
        };
    }

    private void EnsureLoaded()
    {
        if (_tokenizer is not null && _session is not null) return;
        try
        {
            using var stream = File.OpenRead(
                Path.Combine(ModelDir, "sentencepiece.bpe.model"));
            _tokenizer = SentencePieceTokenizer.Create(
                stream, addBeginningOfSentence: true, addEndOfSentence: true);
            using var options = new SessionOptions
            {
                // PC fraco/pouca RAM: poucas threads bastam por frase.
                IntraOpNumThreads = 2,
                InterOpNumThreads = 1,
            };
            _session = new InferenceSession(
                Path.Combine(ModelDir, "model_int8.onnx"), options);
        }
        catch (Exception error)
        {
            throw new HelperException(
                "EMBEDDINGS_ERROR",
                Program.NativeLoadMessage(
                    "o modelo de alinhamento (embeddings)", error));
        }
    }

    /// <summary>
    /// IDs do SentencePiece → IDs do modelo (vocabulário XLM-R):
    /// &lt;unk&gt; 0→3, &lt;s&gt; 1→0, &lt;/s&gt; 2→2, demais +1.
    /// Conferido contra o tokenizer.json oficial do modelo.
    /// </summary>
    private static long MapId(int sentencePieceId) => sentencePieceId switch
    {
        0 => 3,
        1 => 0,
        2 => 2,
        _ => sentencePieceId + 1L,
    };

    /// <summary>
    /// Offsets do ML.Tokenizers são na string normalizada, que troca
    /// espaços por ▁ e ganha um ▁ inicial (comprimento = original+1).
    /// Peça começando com ▁: o ▁ é o espaço anterior, a palavra começa
    /// no próprio índice normalizado. Demais peças: índice-1.
    /// Normalização pode mudar comprimento em casos raros (acentos
    /// decompostos); por isso o clamp no tamanho do texto.
    /// </summary>
    private static (int Start, int End) OriginalOffsets(
        EncodedToken token, int textLength)
    {
        var start = token.Value.StartsWith('▁')
            ? token.Offset.Start.Value
            : token.Offset.Start.Value - 1;
        var end = token.Offset.End.Value - 1;
        start = Math.Clamp(start, 0, textLength);
        end = Math.Clamp(end, start, textLength);
        if (end == start && end < textLength) end++;
        return (start, end);
    }

    private static void TryDelete(string path)
    {
        try { if (File.Exists(path)) File.Delete(path); }
        catch { /* limpeza best-effort */ }
    }

    public void Dispose() => _session?.Dispose();
}
