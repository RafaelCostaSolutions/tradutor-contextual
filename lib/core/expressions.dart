import 'languages.dart';
import 'models.dart';
import 'tokenizer.dart';

/// Expressões conhecidas tratadas como unidade no alinhamento.
///
/// Lista inicial pequena e extensível — NÃO é um dicionário completo.
/// A ideia: quando a frase contém uma destas sequências, o clique em
/// qualquer palavra dela mostra a tradução do conjunto (ex.: clicar em
/// "rendu" mostra o sentido de "se rendre compte", não "devolvido").
class ExpressionEntry {
  const ExpressionEntry(this.language, this.phrase, {this.notePt});

  final AppLanguage language;
  final String phrase;
  final String? notePt;

  List<String> get normalizedTokens =>
      tokenize(phrase)
          .where((t) => t.isWord)
          .map((t) => normalizeWord(t.text))
          .toList();
}

const List<ExpressionEntry> knownExpressions = [
  // Francês
  ExpressionEntry(
    AppLanguage.french,
    'se rendre compte',
    notePt: 'Expressão: perceber/dar-se conta.',
  ),
  ExpressionEntry(
    AppLanguage.french,
    'me suis rendu compte',
    notePt: 'Expressão: percebi/dar-me conta.',
  ),
  ExpressionEntry(
    AppLanguage.french,
    "s'est rendu compte",
    notePt: 'Expressão: percebeu/dar-se conta.',
  ),
  ExpressionEntry(AppLanguage.french, 'en train de'),
  ExpressionEntry(AppLanguage.french, 'avoir besoin de'),
  ExpressionEntry(AppLanguage.french, 'il y a'),
  ExpressionEntry(AppLanguage.french, 'à cause de'),
  ExpressionEntry(AppLanguage.french, 'grâce à'),
  // Inglês
  ExpressionEntry(AppLanguage.english, 'take a break'),
  ExpressionEntry(AppLanguage.english, 'in spite of'),
  ExpressionEntry(AppLanguage.english, 'because of'),
  ExpressionEntry(AppLanguage.english, 'a lot of'),
  ExpressionEntry(AppLanguage.english, 'as soon as'),
  // Espanhol
  ExpressionEntry(
    AppLanguage.spanish,
    'darse cuenta',
    notePt: 'Expressão: perceber/dar-se conta.',
  ),
  ExpressionEntry(AppLanguage.spanish, 'a pesar de'),
  ExpressionEntry(AppLanguage.spanish, 'tener que'),
  // Italiano
  ExpressionEntry(
    AppLanguage.italian,
    'rendersi conto',
    notePt: 'Expressão: perceber/dar-se conta.',
  ),
  ExpressionEntry(AppLanguage.italian, 'avere bisogno di'),
  ExpressionEntry(AppLanguage.italian, 'a causa di'),
  // Português
  ExpressionEntry(
    AppLanguage.portuguese,
    'dar-se conta',
    notePt: 'Expressão: perceber.',
  ),
  ExpressionEntry(AppLanguage.portuguese, 'apesar de'),
  ExpressionEntry(AppLanguage.portuguese, 'por causa de'),
  ExpressionEntry(AppLanguage.portuguese, 'a fim de'),
  // Alemão
  ExpressionEntry(AppLanguage.german, 'auf jeden Fall'),
  ExpressionEntry(AppLanguage.german, 'es gibt'),
  ExpressionEntry(AppLanguage.german, 'zum Beispiel'),
  // Neerlandês
  ExpressionEntry(AppLanguage.dutch, 'rekening houden met'),
  ExpressionEntry(AppLanguage.dutch, 'in plaats van'),
  // Dinamarquês / sueco / norueguês (formas parecidas)
  ExpressionEntry(AppLanguage.danish, 'tage hensyn til'),
  ExpressionEntry(AppLanguage.swedish, 'ta hänsyn till'),
  ExpressionEntry(AppLanguage.norwegian, 'ta hensyn til'),
  // Finlandês
  ExpressionEntry(AppLanguage.finnish, 'ottaa huomioon'),
];

class DetectedExpression {
  const DetectedExpression(this.entry, this.range);
  final ExpressionEntry entry;
  final SelectionRange range;
}

/// Procura expressões conhecidas do idioma nos tokens da frase.
/// Devolve intervalos de índices de token (incluindo pontuação interna,
/// se houver). Sobreposições: vence a expressão mais longa.
List<DetectedExpression> detectExpressions(
  List<Token> tokens,
  AppLanguage language,
) {
  final wordIndices = <int>[];
  final normalized = <String>[];
  for (final token in tokens) {
    if (token.isWord) {
      wordIndices.add(token.index);
      normalized.add(normalizeWord(token.text));
    }
  }

  final found = <DetectedExpression>[];
  for (final entry in knownExpressions.where((e) => e.language == language)) {
    final pattern = entry.normalizedTokens;
    if (pattern.length < 2 || pattern.length > normalized.length) continue;
    for (var i = 0; i + pattern.length <= normalized.length; i++) {
      var matches = true;
      for (var k = 0; k < pattern.length; k++) {
        if (normalized[i + k] != pattern[k]) {
          matches = false;
          break;
        }
      }
      if (matches) {
        found.add(
          DetectedExpression(
            entry,
            SelectionRange(wordIndices[i], wordIndices[i + pattern.length - 1]),
          ),
        );
      }
    }
  }

  // Remove sobrepostas mantendo as mais longas.
  found.sort((a, b) => b.range.length.compareTo(a.range.length));
  final kept = <DetectedExpression>[];
  for (final candidate in found) {
    if (kept.any((k) => k.range.overlaps(candidate.range))) continue;
    kept.add(candidate);
  }
  kept.sort((a, b) => a.range.start.compareTo(b.range.start));
  return kept;
}

/// Funde os links que tocam uma expressão detectada num link único,
/// para o clique em qualquer palavra dela mostrar o conjunto.
List<AlignmentLink> mergeExpressionLinks(
  List<AlignmentLink> links,
  List<DetectedExpression> expressions,
) {
  if (expressions.isEmpty) return links;
  var result = List<AlignmentLink>.of(links);
  for (final expression in expressions) {
    final touching = result
        .where((l) => l.source.overlaps(expression.range))
        .toList();
    if (touching.isEmpty) continue;
    var tStart = touching.first.target.start;
    var tEnd = touching.first.target.end;
    var confidence = touching.first.confidence;
    for (final link in touching) {
      if (link.target.start < tStart) tStart = link.target.start;
      if (link.target.end > tEnd) tEnd = link.target.end;
      if (link.confidence < confidence) confidence = link.confidence;
    }
    result = result.where((l) => !touching.contains(l)).toList()
      ..add(
        AlignmentLink(
          source: expression.range,
          target: SelectionRange(tStart, tEnd),
          confidence: confidence,
          isExpression: true,
          notePt:
              expression.entry.notePt ??
              'Expressão "${expression.entry.phrase}" tratada como unidade.',
        ),
      );
  }
  result.sort((a, b) => a.source.start.compareTo(b.source.start));
  return result;
}
