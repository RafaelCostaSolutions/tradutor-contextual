/// Os 11 idiomas do app, selecionáveis como origem e destino.
///
/// Variantes assumidas (confirmar com o Rafael): português do Brasil,
/// inglês americano, espanhol da Espanha e norueguês bokmål.
enum AppLanguage {
  spanish(
    code: 'es',
    bcp47: 'es-ES',
    mlKitCode: 'es',
    labelPt: 'Espanhol',
    nativeLabel: 'Español',
  ),
  italian(
    code: 'it',
    bcp47: 'it-IT',
    mlKitCode: 'it',
    labelPt: 'Italiano',
    nativeLabel: 'Italiano',
  ),
  french(
    code: 'fr',
    bcp47: 'fr-FR',
    mlKitCode: 'fr',
    labelPt: 'Francês',
    nativeLabel: 'Français',
  ),
  portuguese(
    code: 'pt',
    bcp47: 'pt-BR',
    mlKitCode: 'pt',
    labelPt: 'Português (Brasil)',
    nativeLabel: 'Português',
  ),
  english(
    code: 'en',
    bcp47: 'en-US',
    mlKitCode: 'en',
    labelPt: 'Inglês (EUA)',
    nativeLabel: 'English',
  ),
  dutch(
    code: 'nl',
    bcp47: 'nl-NL',
    mlKitCode: 'nl',
    labelPt: 'Neerlandês',
    nativeLabel: 'Nederlands',
  ),
  german(
    code: 'de',
    bcp47: 'de-DE',
    mlKitCode: 'de',
    labelPt: 'Alemão',
    nativeLabel: 'Deutsch',
  ),
  danish(
    code: 'da',
    bcp47: 'da-DK',
    mlKitCode: 'da',
    labelPt: 'Dinamarquês',
    nativeLabel: 'Dansk',
  ),
  swedish(
    code: 'sv',
    bcp47: 'sv-SE',
    mlKitCode: 'sv',
    labelPt: 'Sueco',
    nativeLabel: 'Svenska',
  ),
  finnish(
    code: 'fi',
    bcp47: 'fi-FI',
    mlKitCode: 'fi',
    labelPt: 'Finlandês',
    nativeLabel: 'Suomi',
  ),
  norwegian(
    // Bergamot/Firefox usa "nb" (bokmål); o ML Kit usa "no".
    code: 'nb',
    bcp47: 'nb-NO',
    mlKitCode: 'no',
    labelPt: 'Norueguês (bokmål)',
    nativeLabel: 'Norsk bokmål',
  );

  const AppLanguage({
    required this.code,
    required this.bcp47,
    required this.mlKitCode,
    required this.labelPt,
    required this.nativeLabel,
  });

  /// Código curto usado no Bergamot e no armazenamento local (ex.: `nb`).
  final String code;

  /// Código BCP-47 completo (ex.: `pt-BR`), usado em embeddings/TTS futuro.
  final String bcp47;

  /// Código esperado pelo ML Kit (ex.: norueguês é `no`, não `nb`).
  final String mlKitCode;

  /// Nome em português para a interface.
  final String labelPt;

  /// Nome no próprio idioma.
  final String nativeLabel;

  static AppLanguage fromCode(String code) {
    final normalized = code.toLowerCase();
    for (final language in AppLanguage.values) {
      if (language.code == normalized ||
          language.mlKitCode == normalized ||
          language.bcp47.toLowerCase() == normalized) {
        return language;
      }
    }
    throw ArgumentError.value(code, 'code', 'Idioma não suportado');
  }
}
