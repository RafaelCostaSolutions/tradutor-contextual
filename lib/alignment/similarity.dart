import 'dart:math' as math;

import '../core/models.dart';
import '../core/tokenizer.dart';

/// Similaridade de reserva, sem embeddings: posição relativa na frase,
/// palavras idênticas (números, nomes, cognatos óbvios) e semelhança
/// ortográfica. É uma estimativa fraca — a interface rotula como
/// "alinhamento estimado por posição" e a confiança fica mais baixa.
List<List<double>> positionalSimilarity(
  List<Token> sourceTokens,
  List<Token> targetTokens,
) {
  final n = sourceTokens.length;
  final m = targetTokens.length;
  return [
    for (var i = 0; i < n; i++)
      [
        for (var j = 0; j < m; j++)
          _pairSimilarity(sourceTokens[i], targetTokens[j], i, n, j, m),
      ],
  ];
}

double _pairSimilarity(Token source, Token target, int i, int n, int j, int m) {
  // Pontuação igual (., !, ?) alinha consigo mesma.
  if (!source.isWord || !target.isWord) {
    return source.text == target.text ? 0.9 : -0.6;
  }

  final sourcePos = n <= 1 ? 0.0 : i / (n - 1);
  final targetPos = m <= 1 ? 0.0 : j / (m - 1);
  final positionScore = 1.0 - (sourcePos - targetPos).abs(); // 0..1

  final a = normalizeWord(source.text);
  final b = normalizeWord(target.text);
  var lexical = 0.0;
  if (a == b) {
    lexical = 1.0;
  } else if (a.length >= 4 && b.length >= 4) {
    lexical = _levenshteinRatio(a, b);
    if (lexical < 0.55) lexical = 0;
  }

  // Posição manda, léxico ajuda. Teto abaixo do alinhamento contextual
  // para a confiança refletir que isto é estimativa.
  return (0.62 * positionScore + 0.38 * lexical - 0.12).clamp(-1.0, 0.85);
}

double _levenshteinRatio(String a, String b) {
  final distance = _levenshtein(a, b);
  final maxLength = math.max(a.length, b.length);
  if (maxLength == 0) return 1;
  return 1.0 - distance / maxLength;
}

int _levenshtein(String a, String b) {
  var previous = List<int>.generate(b.length + 1, (i) => i);
  var current = List<int>.filled(b.length + 1, 0);
  for (var i = 1; i <= a.length; i++) {
    current[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      current[j] = math.min(
        math.min(current[j - 1] + 1, previous[j] + 1),
        previous[j - 1] + cost,
      );
    }
    final swap = previous;
    previous = current;
    current = swap;
  }
  return previous[b.length];
}
