import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import '../core/languages.dart';
import '../core/models.dart';
import 'translation_engine.dart';

/// Motor do iPhone: Google ML Kit on-device.
///
/// - Cobre os 11 idiomas do app, incluindo os nórdicos que a tradução
///   da Apple não cobre no iOS 18.
/// - Cada pacote de idioma tem ~30 MB e é baixado uma vez (Wi-Fi).
/// - Depois do download, traduz 100% offline, sem custo e sem conta.
/// - Mantém só UM par carregado por vez (iPhone XR, 3 GB de RAM):
///   trocar de par fecha o tradutor anterior.
class MlKitEngine implements TranslationEngine {
  final OnDeviceTranslatorModelManager _modelManager =
      OnDeviceTranslatorModelManager();

  OnDeviceTranslator? _translator;
  AppLanguage? _loadedSource;
  AppLanguage? _loadedTarget;

  @override
  String get label => 'ML Kit no iPhone (offline após baixar pacotes)';

  TranslateLanguage _mlKitLanguage(AppLanguage language) {
    return switch (language) {
      AppLanguage.spanish => TranslateLanguage.spanish,
      AppLanguage.italian => TranslateLanguage.italian,
      AppLanguage.french => TranslateLanguage.french,
      AppLanguage.portuguese => TranslateLanguage.portuguese,
      AppLanguage.english => TranslateLanguage.english,
      AppLanguage.dutch => TranslateLanguage.dutch,
      AppLanguage.german => TranslateLanguage.german,
      AppLanguage.danish => TranslateLanguage.danish,
      AppLanguage.swedish => TranslateLanguage.swedish,
      AppLanguage.finnish => TranslateLanguage.finnish,
      AppLanguage.norwegian => TranslateLanguage.norwegian,
    };
  }

  @override
  Future<EngineStatus> status(AppLanguage source, AppLanguage target) async {
    try {
      final sourceReady = await _modelManager.isModelDownloaded(
        source.mlKitCode,
      );
      final targetReady = await _modelManager.isModelDownloaded(
        target.mlKitCode,
      );
      final ready = sourceReady && targetReady;
      return EngineStatus(
        available: true,
        modelsReady: ready,
        messagePt: ready
            ? 'Pacotes de ${source.labelPt} e ${target.labelPt} já estão '
                  'no iPhone. Traduz offline.'
            : 'Falta baixar pacote(s) deste par. Toque em '
                  '"Baixar pacotes offline" com Wi-Fi (uma vez só).',
      );
    } catch (error) {
      return EngineStatus(
        available: false,
        modelsReady: false,
        messagePt: 'Não consegui verificar os pacotes do ML Kit: $error',
      );
    }
  }

  @override
  Future<void> ensureModels(
    AppLanguage source,
    AppLanguage target, {
    void Function(String messagePt)? onProgress,
  }) async {
    for (final language in {source, target}) {
      final downloaded = await _modelManager.isModelDownloaded(
        language.mlKitCode,
      );
      if (downloaded) continue;
      onProgress?.call('Baixando pacote de ${language.labelPt} (~30 MB)…');
      final ok = await _modelManager.downloadModel(
        language.mlKitCode,
        isWifiRequired: true,
      );
      if (!ok) {
        throw TranslationException(
          'Não consegui baixar o pacote de ${language.labelPt}. '
          'Confira o Wi-Fi e tente de novo.',
        );
      }
    }
    onProgress?.call('Pacotes prontos. Agora traduz offline.');
  }

  Future<OnDeviceTranslator> _translatorFor(
    AppLanguage source,
    AppLanguage target,
  ) async {
    if (_translator != null &&
        _loadedSource == source &&
        _loadedTarget == target) {
      return _translator!;
    }
    await _translator?.close();
    _translator = OnDeviceTranslator(
      sourceLanguage: _mlKitLanguage(source),
      targetLanguage: _mlKitLanguage(target),
    );
    _loadedSource = source;
    _loadedTarget = target;
    return _translator!;
  }

  @override
  Future<TranslationResult> translateSentence(
    String sentence,
    AppLanguage source,
    AppLanguage target,
  ) async {
    if (source == target) {
      return TranslationResult(
        text: sentence,
        engineLabel: label,
        mode: EngineMode.offlineLocal,
      );
    }
    final currentStatus = await status(source, target);
    if (!currentStatus.modelsReady) {
      throw TranslationException(currentStatus.messagePt);
    }
    try {
      final translator = await _translatorFor(source, target);
      final translated = await translator.translateText(sentence);
      return TranslationResult(
        text: translated,
        engineLabel: label,
        mode: EngineMode.offlineLocal,
      );
    } on TranslationException {
      rethrow;
    } catch (error) {
      throw TranslationException(
        'O ML Kit não conseguiu traduzir esta frase: $error',
      );
    }
  }

  @override
  Future<void> dispose() async {
    await _translator?.close();
    _translator = null;
    _loadedSource = null;
    _loadedTarget = null;
  }
}
