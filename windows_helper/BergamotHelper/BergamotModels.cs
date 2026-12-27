using System.IO.Compression;
using System.Security.Cryptography;
using System.Text.Json.Nodes;

namespace BergamotHelper;

/// <summary>
/// Modelos Bergamot (Firefox Translations, MPL-2.0) do registro
/// oficial da Mozilla. Direções en↔cada idioma, ~17–36 MB cada.
/// Download uma vez, com verificação de SHA-256 do arquivo
/// descompactado quando o registro informa (campo uncompressedHash,
/// hoje presente no arquivo do modelo). Depois é offline.
///
/// Pasta: %LOCALAPPDATA%\TradutorContextual\models\bergamot\&lt;direção&gt;\
/// com model*.bin, vocab*.spm, lex*.bin e o config.txt gerado aqui.
/// </summary>
internal sealed class BergamotModels(string modelsDir)
{
    private const string RegistryUrl =
        "https://storage.googleapis.com/" +
        "moz-fx-translations-data--303e-prod-translations-data/db/models.json";

    private static readonly HttpClient Http = CreateHttpClient();

    private static HttpClient CreateHttpClient()
    {
        var client = new HttpClient { Timeout = TimeSpan.FromMinutes(30) };
        client.DefaultRequestHeaders.UserAgent.ParseAdd(
            $"TradutorContextual/{Program.HelperVersion}");
        return client;
    }

    internal string DirectionDir(string direction) =>
        Path.Combine(modelsDir, direction);

    internal string ConfigPath(string direction) =>
        Path.Combine(DirectionDir(direction), "config.txt");

    /// <summary>Modelo baixado = arquivo do modelo + vocabulário presentes.</summary>
    internal bool DirectionReady(string direction)
    {
        var folder = DirectionDir(direction);
        if (!Directory.Exists(folder)) return false;
        var names = Directory.GetFiles(folder).Select(Path.GetFileName).ToList();
        return names.Any(n => n!.StartsWith("model", StringComparison.Ordinal)
                              && n.EndsWith(".bin", StringComparison.Ordinal))
               && names.Any(n => n!.Contains("vocab", StringComparison.Ordinal));
    }

    /// <summary>
    /// Gera o config.txt do Bergamot a partir dos arquivos presentes
    /// (formato do README do BergamotTranslatorSharp). Idempotente:
    /// também cobre modelos baixados antes por outro caminho.
    /// </summary>
    internal void EnsureConfig(string direction)
    {
        var folder = DirectionDir(direction);
        var names = Directory.GetFiles(folder)
            .Select(p => Path.GetFileName(p)!)
            .ToList();
        var model = names.FirstOrDefault(n =>
            n.StartsWith("model", StringComparison.Ordinal)
            && n.EndsWith(".bin", StringComparison.Ordinal))
            ?? throw new HelperException(
                "MODEL_NOT_FOUND",
                $"Modelo {direction} incompleto na pasta local. " +
                "Baixe os pacotes de novo com internet.");
        var srcVocab = names.FirstOrDefault(n =>
            n.StartsWith("srcvocab", StringComparison.Ordinal));
        var trgVocab = names.FirstOrDefault(n =>
            n.StartsWith("trgvocab", StringComparison.Ordinal));
        var vocab = names.FirstOrDefault(n =>
            n.StartsWith("vocab", StringComparison.Ordinal));
        var lex = names.FirstOrDefault(n =>
            n.StartsWith("lex", StringComparison.Ordinal)
            && n.EndsWith(".bin", StringComparison.Ordinal));

        var lines = new List<string>
        {
            "relative-paths: true",
            "models:",
            $"- {model}",
            "vocabs:",
        };
        if (srcVocab is not null && trgVocab is not null)
        {
            lines.Add($"- {srcVocab}");
            lines.Add($"- {trgVocab}");
        }
        else if (vocab is not null)
        {
            // Vocabulário compartilhado: o Bergamot espera origem e
            // destino, então o mesmo arquivo entra duas vezes.
            lines.Add($"- {vocab}");
            lines.Add($"- {vocab}");
        }
        else
        {
            throw new HelperException(
                "MODEL_NOT_FOUND",
                $"Vocabulário do modelo {direction} não encontrado. " +
                "Baixe os pacotes de novo com internet.");
        }
        if (lex is not null)
        {
            lines.Add("shortlist:");
            lines.Add($"- {lex}");
            lines.Add("- false");
        }
        lines.AddRange(
        [
            "beam-size: 1",
            "normalize: 1.0",
            "word-penalty: 0",
            "max-length-break: 128",
            "mini-batch-words: 1024",
            "workspace: 128",
            "max-length-factor: 2.0",
            "skip-cost: true",
            // 0 usaria todos os núcleos; 2 basta frase por frase e
            // respeita PC fraco com pouca RAM.
            "cpu-threads: 2",
            "quiet: true",
            "quiet-translation: true",
            // Modelos "alphas" usam int8shiftAlphaAll; os demais,
            // int8shiftAll (regra do README do BergamotTranslatorSharp).
            model.Contains("alphas", StringComparison.Ordinal)
                ? "gemm-precision: int8shiftAlphaAll"
                : "gemm-precision: int8shiftAll",
        ]);
        File.WriteAllLines(ConfigPath(direction), lines);
    }

    internal async Task DownloadDirectionAsync(string direction)
    {
        JsonObject registry;
        try
        {
            var json = await Http.GetStringAsync(RegistryUrl);
            registry = JsonNode.Parse(json) as JsonObject
                ?? throw new HelperException(
                    "MODEL_NOT_FOUND", "Registro de modelos da Mozilla inválido.");
        }
        catch (HelperException) { throw; }
        catch (Exception error)
        {
            throw new HelperException(
                "DOWNLOAD_FAILED",
                "Não deu para baixar o registro de modelos da Mozilla " +
                $"(precisa de internet na primeira vez): {HelperException.Describe(error)}");
        }

        var baseUrl = (registry["baseUrl"]?.GetValue<string>() ?? "").TrimEnd('/');
        var candidates = registry["models"]?[direction] as JsonArray;
        if (candidates is null || candidates.Count == 0)
            throw new HelperException(
                "MODEL_NOT_FOUND",
                $"O registro da Mozilla não tem modelo para {direction}.");
        // Prefere candidato Release; senão o primeiro.
        var chosen = candidates
            .OfType<JsonObject>()
            .FirstOrDefault(c => string.Equals(
                c["releaseStatus"]?.GetValue<string>(),
                "Release", StringComparison.OrdinalIgnoreCase))
            ?? candidates[0] as JsonObject
            ?? throw new HelperException(
                "MODEL_NOT_FOUND",
                $"Registro sem candidato válido para {direction}.");
        var files = chosen["files"] as JsonObject
            ?? throw new HelperException(
                "MODEL_NOT_FOUND",
                $"Registro sem arquivos para {direction} (formato mudou?).");

        var folder = DirectionDir(direction);
        Directory.CreateDirectory(folder);
        foreach (var (_, node) in files)
        {
            if (node is JsonObject entry)
                await DownloadFileAsync(baseUrl, entry, folder);
        }
        EnsureConfig(direction);
    }

    private static async Task DownloadFileAsync(
        string baseUrl, JsonObject entry, string folder)
    {
        var path = entry["path"]?.GetValue<string>();
        var url = entry["url"]?.GetValue<string>()
            ?? (path is null ? null : $"{baseUrl}/{path.TrimStart('/')}");
        if (string.IsNullOrEmpty(url))
            throw new HelperException(
                "MODEL_NOT_FOUND",
                "Arquivo do modelo sem URL no registro da Mozilla.");
        if (!url.StartsWith("http", StringComparison.OrdinalIgnoreCase))
            url = $"{baseUrl}/{url.TrimStart('/')}";

        var fileName = Path.GetFileName(path ?? url);
        var gzipped = fileName.EndsWith(".gz", StringComparison.OrdinalIgnoreCase);
        var destinationName = gzipped ? fileName[..^3] : fileName;
        var destination = Path.Combine(folder, destinationName);
        var temp = destination + ".tmp";

        try
        {
            using var response = await Http.GetAsync(
                url, HttpCompletionOption.ResponseHeadersRead);
            response.EnsureSuccessStatusCode();
            await using var network = await response.Content.ReadAsStreamAsync();
            Stream source = gzipped
                ? new GZipStream(network, CompressionMode.Decompress)
                : network;
            await using (source)
            await using (var file = File.Create(temp))
            {
                await source.CopyToAsync(file);
            }
        }
        catch (Exception error)
        {
            TryDelete(temp);
            throw new HelperException(
                "DOWNLOAD_FAILED",
                $"Falha ao baixar {destinationName} (precisa de internet " +
                $"na primeira vez): {HelperException.Describe(error)}");
        }

        var expectedHash = entry["uncompressedHash"]?.GetValue<string>()
            ?? entry["hash"]?.GetValue<string>()
            ?? entry["sha256"]?.GetValue<string>();
        if (!string.IsNullOrEmpty(expectedHash))
        {
            var actual = await Sha256HexAsync(temp);
            if (!string.Equals(actual, expectedHash, StringComparison.OrdinalIgnoreCase))
            {
                TryDelete(temp);
                throw new HelperException(
                    "HASH_MISMATCH",
                    $"Hash não confere em {destinationName}; download " +
                    "descartado. Tente de novo.");
            }
        }
        var expectedSize = entry["uncompressedSize"]?.GetValue<long>();
        if (expectedSize is > 0 && new FileInfo(temp).Length != expectedSize)
        {
            TryDelete(temp);
            throw new HelperException(
                "HASH_MISMATCH",
                $"Tamanho não confere em {destinationName}; download " +
                "descartado. Tente de novo.");
        }
        File.Move(temp, destination, overwrite: true);
    }

    internal static async Task<string> Sha256HexAsync(string path)
    {
        await using var stream = File.OpenRead(path);
        var hash = await SHA256.HashDataAsync(stream);
        return Convert.ToHexString(hash).ToLowerInvariant();
    }

    private static void TryDelete(string path)
    {
        try { if (File.Exists(path)) File.Delete(path); }
        catch { /* limpeza best-effort */ }
    }
}
