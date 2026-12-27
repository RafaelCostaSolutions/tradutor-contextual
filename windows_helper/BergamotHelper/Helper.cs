using System.Text.Json.Nodes;
using BergamotTranslatorSharp;

namespace BergamotHelper;

/// <summary>
/// Implementação dos métodos do protocolo (../protocol.md).
/// Processa um pedido por vez, na ordem recebida — o app já trabalha
/// frase por frase, então não há ganho em paralelizar aqui.
/// </summary>
internal sealed class Helper(string modelsDir, string embeddingsDir) : IDisposable
{
    internal static readonly string[] Languages =
        ["es", "it", "fr", "pt", "en", "nl", "de", "da", "sv", "fi", "nb"];

    private readonly BergamotModels _models = new(modelsDir);
    private readonly Embeddings _embeddings = new(embeddingsDir);

    // Cache de serviços Bergamot por cadeia de direções (1 direção
    // direta ou 2 no pivô pelo inglês). No máximo 2 cadeias carregadas
    // para não segurar memória à toa no desktop.
    private readonly Dictionary<string, BlockingService> _services = new();
    private readonly List<string> _serviceOrder = [];

    public async Task<JsonObject> HandleAsync(JsonObject request)
    {
        var id = request["id"];
        var method = request["method"]?.GetValue<string>() ?? "";
        var parameters = request["params"] as JsonObject ?? new JsonObject();
        try
        {
            var result = method switch
            {
                "ping" => Ping(),
                "status" => Status(parameters),
                "ensureModels" => await EnsureModelsAsync(parameters),
                "translate" => Translate(parameters),
                "ensureEmbeddings" => await EnsureEmbeddingsAsync(),
                "embeddings" => Embed(parameters),
                _ => throw new HelperException(
                    "UNKNOWN_METHOD", $"Método desconhecido: {method}"),
            };
            return new JsonObject
            {
                ["id"] = id?.DeepClone(),
                ["ok"] = true,
                ["result"] = result,
            };
        }
        catch (HelperException error)
        {
            return Program.Error(id, error.Code, error.MessagePt);
        }
        catch (Exception error)
        {
            return Program.Error(id, "HELPER_ERROR",
                $"Erro no helper do Windows: {HelperException.Describe(error)}");
        }
    }

    private static JsonObject Ping() => new()
    {
        ["pong"] = true,
        ["helperVersion"] = Program.HelperVersion,
    };

    private JsonObject Status(JsonObject parameters)
    {
        var (source, target) = LanguagePair(parameters);
        var directions = DirectionsFor(source, target);
        var ready = directions.All(_models.DirectionReady);
        return new JsonObject
        {
            ["available"] = true,
            ["modelsReady"] = ready,
            ["embeddingsReady"] = _embeddings.Ready,
            ["messagePt"] = ready
                ? "Modelos prontos. Traduz offline."
                : "Falta baixar modelo(s) deste par (uma vez, com internet).",
        };
    }

    private async Task<JsonObject> EnsureModelsAsync(JsonObject parameters)
    {
        var (source, target) = LanguagePair(parameters);
        var downloaded = new JsonArray();
        foreach (var direction in DirectionsFor(source, target))
        {
            if (_models.DirectionReady(direction))
            {
                _models.EnsureConfig(direction);
                continue;
            }
            await _models.DownloadDirectionAsync(direction);
            downloaded.Add(direction);
        }
        return new JsonObject
        {
            ["ready"] = true,
            ["downloaded"] = downloaded,
        };
    }

    private JsonObject Translate(JsonObject parameters)
    {
        var (source, target) = LanguagePair(parameters);
        var text = parameters["text"]?.GetValue<string>() ?? "";
        var directions = DirectionsFor(source, target);
        if (directions.Count == 0 || string.IsNullOrWhiteSpace(text))
            return new JsonObject { ["text"] = text, ["usedPivot"] = false };

        foreach (var direction in directions)
        {
            if (!_models.DirectionReady(direction))
                throw new HelperException(
                    "MODELS_NOT_DOWNLOADED",
                    "Modelo deste par ainda não baixado. Toque em " +
                    "“Baixar pacotes offline” com internet (uma vez só).");
            _models.EnsureConfig(direction);
        }

        var service = ServiceFor(directions);
        string translated;
        try
        {
            translated = service.Translate(text);
        }
        catch (Exception error)
        {
            throw new HelperException(
                "ENGINE_ERROR",
                $"O motor Bergamot falhou ao traduzir: {HelperException.Describe(error)}");
        }
        return new JsonObject
        {
            ["text"] = translated,
            ["usedPivot"] = directions.Count > 1,
        };
    }

    private async Task<JsonObject> EnsureEmbeddingsAsync()
    {
        await _embeddings.EnsureDownloadedAsync();
        return new JsonObject { ["ready"] = _embeddings.Ready };
    }

    private JsonObject Embed(JsonObject parameters)
    {
        var text = parameters["text"]?.GetValue<string>() ?? "";
        return _embeddings.Embed(text);
    }

    /// <summary>
    /// Direções Bergamot necessárias: direta se o par envolve inglês,
    /// senão pivô pelo inglês (ex.: fr→en→pt), que a tela rotula.
    /// </summary>
    internal static List<string> DirectionsFor(string source, string target)
    {
        if (source == target) return [];
        if (source == "en" || target == "en") return [$"{source}-{target}"];
        return [$"{source}-en", $"en-{target}"];
    }

    private BlockingService ServiceFor(List<string> directions)
    {
        var key = string.Join("+", directions);
        if (_services.TryGetValue(key, out var existing))
        {
            _serviceOrder.Remove(key);
            _serviceOrder.Add(key);
            return existing;
        }
        var configs = directions.Select(_models.ConfigPath).ToArray();
        BlockingService service;
        try
        {
            // Um config = tradução direta; dois = cadeia com pivô,
            // suportada nativamente pelo BergamotTranslatorSharp.
            service = configs.Length == 1
                ? new BlockingService(configs[0])
                : new BlockingService(configs[0], configs[1]);
        }
        catch (Exception error)
        {
            throw new HelperException(
                "ENGINE_ERROR",
                "Não deu para carregar o modelo Bergamot " +
                $"({string.Join(", ", directions)}): {HelperException.Describe(error)}");
        }
        _services[key] = service;
        _serviceOrder.Add(key);
        while (_serviceOrder.Count > 2)
        {
            var oldest = _serviceOrder[0];
            _serviceOrder.RemoveAt(0);
            if (_services.Remove(oldest, out var evicted)) evicted.Dispose();
        }
        return service;
    }

    private static (string Source, string Target) LanguagePair(JsonObject parameters)
    {
        var source = parameters["source"]?.GetValue<string>() ?? "";
        var target = parameters["target"]?.GetValue<string>() ?? "";
        foreach (var code in new[] { source, target })
        {
            if (!Languages.Contains(code))
                throw new HelperException(
                    "INVALID_LANGUAGE",
                    $"Idioma não suportado pelo helper: “{code}”.");
        }
        return (source, target);
    }

    public void Dispose()
    {
        foreach (var service in _services.Values) service.Dispose();
        _services.Clear();
        _embeddings.Dispose();
    }
}
