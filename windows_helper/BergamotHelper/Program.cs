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
        // A bergamot.dll embute o Intel MKL. Num PC de usuário, o
        // despacho automático pode escolher caminho AVX512/AVX2 que o
        // processador não sustenta e a DLL falha ao inicializar
        // (0x8007045A). Forçar SSE4_2 antes de qualquer carga da DLL
        // nativa é o caminho conservador: traduz um pouco mais devagar,
        // mas carrega em praticamente qualquer x64. Em CPU não-Intel a
        // variável é ignorada pelo MKL. Respeita valor já definido.
        if (string.IsNullOrEmpty(
                Environment.GetEnvironmentVariable("MKL_ENABLE_INSTRUCTIONS")))
        {
            Environment.SetEnvironmentVariable(
                "MKL_ENABLE_INSTRUCTIONS", "SSE4_2");
        }
        // PC de usuário pode ter pouca RAM/núcleos (ex.: 4 GB, 2 núcleos):
        // limita threads do MKL/OpenMP para não disputar memória nem
        // travar a máquina durante a tradução frase por frase.
        foreach (var name in new[] { "MKL_NUM_THREADS", "OMP_NUM_THREADS" })
        {
            if (string.IsNullOrEmpty(Environment.GetEnvironmentVariable(name)))
                Environment.SetEnvironmentVariable(name, "2");
        }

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

    /// <summary>
    /// Mensagem em português simples quando uma DLL nativa não carrega
    /// no PC do usuário, com o passo concreto em vez do erro cru.
    /// O pacote já leva o runtime Visual C++ ao lado do app/helper;
    /// isto é só a rede de segurança se ainda assim falhar.
    /// </summary>
    internal static string NativeLoadMessage(string what, Exception error)
    {
        var detail = HelperException.Describe(error);
        var looksLikeLoadFailure =
            error is DllNotFoundException
            || detail.Contains("Unable to load DLL", StringComparison.OrdinalIgnoreCase)
            || detail.Contains("0x8007045A", StringComparison.OrdinalIgnoreCase);
        if (!looksLikeLoadFailure)
            return $"Não deu para carregar {what}: {detail}";
        return $"O motor de tradução não carregou neste computador ({what}). " +
            "Feche o app, extraia o zip inteiro de novo numa pasta e abra " +
            "o tradutor_contextual.exe de dentro dela. Se continuar, " +
            "instale o Microsoft Visual C++ Redistributable 2015-2022 x64 " +
            "(arquivo vc_redist.x64.exe, site oficial da Microsoft), " +
            "reinicie o PC e tente outra vez. " +
            $"Detalhe técnico: {detail}";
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
