/// Testes do núcleo em Dart puro, sem Flutter:
///   dart run tool/run_core_tests.dart
///
/// Útil para validar tokenização/seleção/alinhamento em qualquer
/// máquina com Dart, sem baixar o Flutter inteiro. Os testes
/// completos (flutter test) ficam em test/.
import 'dart:io';

import '../lib/alignment/similarity.dart';
import '../lib/core/alignment.dart';
import '../lib/core/expressions.dart';
import '../lib/core/languages.dart';
import '../lib/core/models.dart';
import '../lib/core/selection.dart';
import '../lib/core/tokenizer.dart';

int _passed = 0;
int _failed = 0;

void check(String name, bool condition) {
  if (condition) {
    _passed++;
    stdout.writeln('ok - $name');
  } else {
    _failed++;
    stdout.writeln('FALHOU - $name');
  }
}

bool listEquals<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

void main() {
  // Tokenização
  final tokens = tokenize('Je me suis rendu compte.');
  check(
    'tokenize francês',
    listEquals(tokens.map((t) => t.text).toList(), [
      'Je',
      'me',
      'suis',
      'rendu',
      'compte',
      '.',
    ]),
  );
  check(
    'apóstrofo interno',
    listEquals(tokenize("l'école dar-se").map((t) => t.text).toList(), [
      "l'école",
      'dar-se',
    ]),
  );
  check(
    'splitSentences com abreviatura e decimal',
    listEquals(splitSentences('O Dr. Silva pagou 3.5 mil. Depois saiu.'), [
      'O Dr. Silva pagou 3.5 mil.',
      'Depois saiu.',
    ]),
  );
  check('normalizeWord', normalizeWord('Français') == 'francais');

  // Seleção
  final selection = SelectionController();
  selection.tap(1);
  check(
    'seleção de uma palavra',
    selection.range == const SelectionRange(1, 1),
  );
  selection.tap(4);
  check('seleção de intervalo', selection.range == const SelectionRange(1, 4));
  selection.tap(2);
  check(
    'terceiro toque recomeça',
    selection.range == const SelectionRange(2, 2),
  );

  // Alinhamento identidade
  final source = tokenize('o gato dorme');
  final target = tokenize('the cat sleeps');
  final links = alignTokens(
    sourceTokens: source,
    targetTokens: target,
    similarity: const [
      [0.9, 0.0, 0.0],
      [0.0, 0.9, 0.0],
      [0.0, 0.0, 0.9],
    ],
  );
  check(
    'alinhamento identidade',
    links.length == 3 &&
        links[1].source == const SelectionRange(1, 1) &&
        links[1].target == const SelectionRange(1, 1),
  );

  // Expressão como unidade
  const sentence = 'il faut se rendre compte de cela';
  final sourceTokens = tokenize(sentence);
  final targetTokens = tokenize('é preciso perceber isso');
  var merged = alignTokens(
    sourceTokens: sourceTokens,
    targetTokens: targetTokens,
    similarity: positionalSimilarity(sourceTokens, targetTokens),
  );
  final detected = detectExpressions(sourceTokens, AppLanguage.french);
  check('detecta se rendre compte', detected.length == 1);
  merged = mergeExpressionLinks(merged, detected);
  check(
    'funde expressão num link',
    merged.where((l) => l.isExpression).length == 1,
  );

  // Clique em "rendu" mostra o conjunto
  const pairSource = 'je me suis rendu compte que ça marche';
  const pairTarget = 'eu percebi que isso funciona';
  final pair = SentencePair(
    sourceText: pairSource,
    targetText: pairTarget,
    sourceTokens: tokenize(pairSource),
    targetTokens: tokenize(pairTarget),
    links: const [
      AlignmentLink(
        source: SelectionRange(0, 4),
        target: SelectionRange(0, 1),
        confidence: 0.8,
        isExpression: true,
      ),
    ],
    mode: EngineMode.offlineLocal,
    alignmentMethod: AlignmentMethod.contextualEmbeddings,
    engineLabel: 'teste',
  );
  check(
    'clique em rendu mostra "eu percebi"',
    pair.translationForSelection(const SelectionRange(3, 3)).text ==
        'eu percebi',
  );

  // Idiomas
  check('11 idiomas', AppLanguage.values.length == 11);
  check(
    'norueguês nb/no',
    AppLanguage.norwegian.code == 'nb' &&
        AppLanguage.norwegian.mlKitCode == 'no',
  );

  stdout.writeln('');
  stdout.writeln('$_passed passaram, $_failed falharam.');
  if (_failed > 0) exitCode = 1;
}
