import '../core/languages.dart';
import '../core/models.dart';
import 'translation_engine.dart';
import 'windows_helper_client.dart';

/// Motor do Windows: helper local com Bergamot (Firefox Translations).
///
/// Modelos Bergamot são en↔cada idioma (~35 MB por direção). Pares sem
/// inglês passam pelo inglês como pivô (ex.: francês→inglês→português)
/// e a interface mostra esse aviso — pivô pode perder nuance.
///
/// O helper (bergamot_helper.exe) é compilado no GitHub Actions e
/// vem no zip do app, em windows_helper/. Modelos são baixados uma
/// vez e ficam em %LOCALAPPDATA%\TradutorContextual\models.
class WindowsHelperEngine implements TranslationEngine {
  WindowsHelperEngine(this._client);

  final WindowsHelperClient _client;

  @override
  String get label => 'Bergamot no Windows (offline após baixar modelos)';

  @override
  Future<EngineStatus> status(AppLanguage source, AppLanguage target) async {
    if (!_client.helperInstalled) {
      return const EngineStatus(
        available: false,
        modelsReady: false,
        messagePt:
            'Helper Bergamot do Windows não encontrado. Baixe o zip '
            'completo do app e mantenha a pasta windows_helper/ ao '
            'lado do executável.',
      );
    }
    try {
      final result = await _client.call('status', {
        'source': source.code,
        'target': target.code,
      });
      return EngineStatus(
        available: result['available'] as bool? ?? false,
        modelsReady: result['modelsReady'] as bool? ?? false,
        messagePt: result['messagePt'] as String? ?? 'Sem detalhes.',
      );
    } on TranslationException catch (error) {
      return EngineStatus(
        available: false,
        modelsReady: false,
        messagePt: error.messagePt,
      );
    }
  }

  @override
  Future<void> ensureModels(
    AppLanguage source,
    AppLanguage target, {
    void Function(String messagePt)? onProgress,
  }) async {
    onProgress?.call(
      'Etapa 1 de 2: baixando modelos Bergamot de ${source.labelPt} '
      'e ${target.labelPt} (uma vez só, com internet). Pode demorar '
      'alguns minutos; aguarde sem fechar o app…',
    );
    await _client.call('ensureModels', {
      'source': source.code,
      'target': target.code,
    }, timeout: const Duration(minutes: 30));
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
    final result = await _client.call('translate', {
      'text': sentence,
      'source': source.code,
      'target': target.code,
    });
    final usedPivot = result['usedPivot'] as bool? ?? false;
    return TranslationResult(
      text: result['text'] as String? ?? '',
      engineLabel: label,
      mode: EngineMode.offlineLocal,
      usedPivot: usedPivot,
      pivotNotePt: usedPivot
          ? 'Passou pelo inglês (pivô), porque o Bergamot só tem '
                'modelos de/para inglês. Pode perder nuance.'
          : null,
    );
  }

  @override
  Future<void> dispose() => _client.dispose();
}
