using System.Text;
using System.Text.Encodings.Web;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace BergamotHelper;

/// <summary>
/// Helper local do Windows: fala JSON por linha no stdin/stdout
/// (ver ../protocol.md). Um pedido por linha, uma resposta por linha.
///
/// Métodos: ping, status, ensureModels, translate, ensureEmbeddings,
/// embeddings. Tradução Bergamot offline (en↔cada idioma, pivô pelo
/// inglês rotulado) + embeddings ONNX multilíngues para alinhamento.
/// Modelos são baixados uma vez (com internet) e ficam em cache local;
/// depois disso tudo funciona offline e sem custo.
/// </summary>
internal static class Program
{
    internal const string HelperVersion = "1.0.0";

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        Encoder = JavaScriptEncoder.UnsafeRelaxedJsonEscaping,
        // Necessário para serializar os doubles dos vetores de embedding
        // dentro de JsonArray/JsonObject com opções customizadas.
        TypeInfoResolver = new System.Text.Json.Serialization.Metadata
            .DefaultJsonTypeInfoResolver(),
    };

    private static async Task<int> Main(string[] args)
    {
        Console.InputEncoding = new UTF8Encoding(encoderShouldEmitUTF8Identifier: false);
        Console.OutputEncoding = new UTF8Encoding(encoderShouldEmitUTF8Identifier: false);

        var modelsDir = OptionValue(args, "--models-dir")
            ?? Environment.GetEnvironmentVariable("TRADUTOR_MODELS_DIR")
            ?? DefaultDataDir("bergamot");
        var embeddingsDir = OptionValue(args, "--embeddings-dir")
            ?? Environment.GetEnvironmentVariable("TRADUTOR_EMBEDDINGS_DIR")
            ?? DefaultDataDir("embeddings");

        using var helper = new Helper(modelsDir, embeddingsDir);
        string? line;
        while ((line = await Console.In.ReadLineAsync()) is not null)
        {
            if (string.IsNullOrWhiteSpace(line)) continue;
            JsonObject response;
            try
            {
                var request = JsonNode.Parse(line) as JsonObject
                    ?? throw new HelperException("BAD_REQUEST", "Pedido inválido para o helper.");
                response = await helper.HandleAsync(request);
            }
            catch (HelperException error)
            {
                response = Error(null, error.Code, error.MessagePt);
            }
            catch (Exception error)
            {
                response = Error(null, "HELPER_ERROR",
                    $"Erro no helper do Windows: {HelperException.Describe(error)}");
            }
            await Console.Out.WriteLineAsync(response.ToJsonString(JsonOptions));
            await Console.Out.FlushAsync();
        }
        return 0;
    }

    internal static JsonObject Error(JsonNode? id, string code, string messagePt) =>
        new()
        {
            ["id"] = id?.DeepClone(),
            ["ok"] = false,
            ["error"] = new JsonObject
            {
                ["code"] = code,
                ["messagePt"] = messagePt,
            },
        };

    private static string? OptionValue(string[] args, string name)
    {
        for (var i = 0; i + 1 < args.Length; i++)
            if (args[i] == name) return args[i + 1];
        return null;
    }

    private static string DefaultDataDir(string kind)
    {
        var localAppData = Environment.GetEnvironmentVariable("LOCALAPPDATA");
        if (!string.IsNullOrEmpty(localAppData))
            return Path.Combine(localAppData, "TradutorContextual", "models", kind);
        var home = Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);
        return Path.Combine(home, ".tradutor_contextual", "models", kind);
    }
}

/// <summary>Erro com código estável e mensagem em português para a tela.</summary>
internal sealed class HelperException(string code, string messagePt) : Exception(messagePt)
{
    public string Code { get; } = code;
    public string MessagePt { get; } = messagePt;

    /// <summary>Mensagem da causa raiz (a externa costuma ser genérica).</summary>
    internal static string Describe(Exception error)
    {
        var current = error;
        while (current.InnerException is not null)
            current = current.InnerException;
        return current.Message;
    }
}
