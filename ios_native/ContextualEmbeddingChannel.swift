import Flutter
import Foundation
import NaturalLanguage

/// Canal nativo de embeddings contextuais (NLContextualEmbedding).
///
/// O modelo latino da Apple cobre os 11 idiomas do app (es, it, fr, pt,
/// en, nl, de, da, sv, fi, nb). O asset do sistema (<100 MB) é baixado
/// uma vez via requestAssets e depois funciona offline no iPhone XR.
///
/// Protocolo com o Dart (lib/alignment/ios_embedding_provider.dart):
/// - "requestAssets" {language: "fr"} -> Bool
/// - "hasAssets"     {language: "fr"} -> Bool
/// - "embed"         {text: "...", language: "fr"}
///     -> {dimension: Int, tokens: [{start, end, vector: [Double]}]}
///        start/end são offsets UTF-16, iguais aos índices do Dart.
///
/// Integração: scripts/apply_ios_integration.py anexa este arquivo ao
/// AppDelegate.swift gerado pelo `flutter create` e registra o canal.
/// Assim não é preciso editar o project.pbxproj na mão.
enum ContextualEmbeddingChannel {
    private static var cachedModel: NLContextualEmbedding?
    private static let queue = DispatchQueue(
        label: "tradutor_contextual.contextual_embedding",
        qos: .userInitiated
    )

    static func register(messenger: FlutterBinaryMessenger) {
        let channel = FlutterMethodChannel(
            name: "tradutor_contextual/contextual_embedding",
            binaryMessenger: messenger
        )
        channel.setMethodCallHandler { call, result in
            let args = call.arguments as? [String: Any] ?? [:]
            let languageCode = args["language"] as? String ?? "en"
            switch call.method {
            case "hasAssets":
                result(model(for: languageCode)?.hasAvailableAssets ?? false)
            case "requestAssets":
                requestAssets(languageCode: languageCode, result: result)
            case "embed":
                let text = args["text"] as? String ?? ""
                embed(text: text, languageCode: languageCode, result: result)
            default:
                result(FlutterMethodNotImplemented)
            }
        }
    }

    private static func model(for languageCode: String) -> NLContextualEmbedding? {
        if let cachedModel {
            return cachedModel
        }
        // NLLanguage aceita o código cru ("nb", "pt", "da"...).
        let language = NLLanguage(rawValue: languageCode)
        let embedding = NLContextualEmbedding(language: language)
        cachedModel = embedding
        return embedding
    }

    private static func requestAssets(
        languageCode: String,
        result: @escaping FlutterResult
    ) {
        guard let embedding = model(for: languageCode) else {
            result(false)
            return
        }
        if embedding.hasAvailableAssets {
            result(true)
            return
        }
        embedding.requestAssets { assetsResult, _ in
            DispatchQueue.main.async {
                result(assetsResult == .available)
            }
        }
    }

    private static func embed(
        text: String,
        languageCode: String,
        result: @escaping FlutterResult
    ) {
        guard let embedding = model(for: languageCode) else {
            result(FlutterError(
                code: "MODEL_UNAVAILABLE",
                message: "NLContextualEmbedding indisponível para \(languageCode).",
                details: nil
            ))
            return
        }
        guard embedding.hasAvailableAssets else {
            result(FlutterError(
                code: "ASSETS_UNAVAILABLE",
                message: "Assets do modelo ainda não baixados. "
                    + "Chame requestAssets com internet uma vez.",
                details: nil
            ))
            return
        }
        queue.async {
            do {
                try embedding.load()
                let language = NLLanguage(rawValue: languageCode)
                let embeddingResult = try embedding.embeddingResult(
                    for: text,
                    language: language
                )
                var tokens: [[String: Any]] = []
                let fullRange = text.startIndex..<text.endIndex
                embeddingResult.enumerateTokenVectors(in: fullRange) { vector, range in
                    tokens.append([
                        "start": range.lowerBound.utf16Offset(in: text),
                        "end": range.upperBound.utf16Offset(in: text),
                        "vector": vector,
                    ])
                    return true
                }
                let payload: [String: Any] = [
                    "dimension": embedding.dimension,
                    "tokens": tokens,
                ]
                DispatchQueue.main.async { result(payload) }
            } catch {
                DispatchQueue.main.async {
                    result(FlutterError(
                        code: "EMBED_FAILED",
                        message: "Falha ao gerar embeddings: \(error)",
                        details: nil
                    ))
                }
            }
        }
    }
}
