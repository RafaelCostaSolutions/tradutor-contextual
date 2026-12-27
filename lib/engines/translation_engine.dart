import '../core/languages.dart';
import '../core/models.dart';

/// Estado do motor para um par de idiomas.
class EngineStatus {
  const EngineStatus({
    required this.available,
    required this.modelsReady,
    required this.messagePt,
  });

  /// O motor existe nesta plataforma (ex.: helper do Windows instalado).
  final bool available;

  /// Pacotes dos dois idiomas já baixados: traduz offline agora.
  final bool modelsReady;

  /// Explicação simples para mostrar na tela.
  final String messagePt;
}

class TranslationException implements Exception {
  const TranslationException(this.messagePt, {this.code});
  final String messagePt;

  /// Código técnico opcional (ex.: MODELS_NOT_DOWNLOADED do helper).
  final String? code;
  @override
  String toString() => messagePt;
}

/// Motor de tradução frase a frase. Implementações:
/// - iOS: ML Kit on-device ([MlKitEngine]);
/// - Windows: helper local Bergamot ([WindowsHelperEngine]).
abstract class TranslationEngine {
  String get label;

  Future<EngineStatus> status(AppLanguage source, AppLanguage target);

  /// Baixa os pacotes dos dois idiomas (precisa de internet só aqui).
  /// Depois disso, traduzir não usa internet.
  Future<void> ensureModels(
    AppLanguage source,
    AppLanguage target, {
    void Function(String messagePt)? onProgress,
  });

  /// Traduz UMA frase (o serviço chama frase por frase, pensando nos
  /// 3 GB de RAM do iPhone XR).
  Future<TranslationResult> translateSentence(
    String sentence,
    AppLanguage source,
    AppLanguage target,
  );

  Future<void> dispose();
}
