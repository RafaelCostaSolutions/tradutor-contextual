import 'dart:math' as math;

import 'models.dart';

/// Alinhamento palavra/trecho por programação dinâmica.
///
/// Recebe uma matriz de similaridade `sim[i][j]` (origem i × destino j,
/// valores em torno de -1..1) e encontra o caminho monotônico de maior
/// pontuação ligando trechos dos dois lados. Transições permitidas:
///
/// - 1×1, 1×2, 2×1, 2×2 (uma palavra pode virar duas e vice-versa);
/// - pular token da origem ou do destino (artigos, partículas etc.),
///   com penalidade.
///
/// Ao final, toda palavra da origem recebe um trecho de destino (mesmo
/// que estimado e com confiança baixa), para nenhum clique ficar vazio.
/// Isto é uma estimativa: a confiança de cada link vai junto e a
/// interface a mostra. Não existe alinhamento "sem erro".
List<AlignmentLink> alignTokens({
  required List<Token> sourceTokens,
  required List<Token> targetTokens,
  required List<List<double>> similarity,

  /// Multiplica a confiança final. A estimativa posicional usa ~0.65
  /// para não exibir "confiança alta" num alinhamento fraco.
  double confidenceScale = 1.0,
}) {
  final n = sourceTokens.length;
  final m = targetTokens.length;
  if (n == 0 || m == 0) return const [];

  double sim(int i, int j) {
    if (i < 0 || j < 0 || i >= similarity.length) return 0;
    final row = similarity[i];
    if (j >= row.length) return 0;
    return row[j].clamp(-1.0, 1.0);
  }

  // Pontuação de ligar o bloco origem[i..i+di) com destino[j..j+dj).
  double blockScore(int i, int j, int di, int dj) {
    var best = -1.0;
    var sum = 0.0;
    var count = 0;
    for (var a = i; a < i + di; a++) {
      for (var b = j; b < j + dj; b++) {
        final s = sim(a, b);
        sum += s;
        count++;
        if (s > best) best = s;
      }
    }
    final average = count == 0 ? 0.0 : sum / count;
    // Mistura média e máximo: bloco bom tem pelo menos um par forte
    // e não arrasta pares muito ruins.
    final quality = 0.55 * average + 0.45 * best;
    // Recompensa acima do limiar, penaliza bloco grande sem necessidade.
    return (quality - 0.18) * 2.0 - 0.12 * (di + dj - 2);
  }

  const skipPenalty = -0.55;
  const transitions = <(int, int)>[
    (1, 1),
    (1, 2),
    (2, 1),
    (2, 2),
    (1, 0), // pula origem
    (0, 1), // pula destino
  ];

  // dp[i][j] = melhor pontuação alinhando origem[i..] com destino[j..].
  final dp = List.generate(n + 1, (_) => List.filled(m + 1, 0.0));
  final choice = List.generate(
    n + 1,
    (_) => List<(int, int)?>.filled(m + 1, null),
  );
  for (var i = n; i >= 0; i--) {
    for (var j = m; j >= 0; j--) {
      if (i == n && j == m) continue;
      var bestScore = double.negativeInfinity;
      (int, int)? bestMove;
      for (final (di, dj) in transitions) {
        final ni = i + di;
        final nj = j + dj;
        if (ni > n || nj > m) continue;
        if (di == 0 && dj == 0) continue;
        final step = (di == 0 || dj == 0)
            ? skipPenalty
            : blockScore(i, j, di, dj);
        final total = step + dp[ni][nj];
        if (total > bestScore) {
          bestScore = total;
          bestMove = (di, dj);
        }
      }
      dp[i][j] = bestScore == double.negativeInfinity ? 0 : bestScore;
      choice[i][j] = bestMove;
    }
  }

  final links = <AlignmentLink>[];
  final coveredSource = <int>{};
  var i = 0;
  var j = 0;
  while (i < n || j < m) {
    final move = choice[i][j];
    if (move == null) break;
    final (di, dj) = move;
    if (di > 0 && dj > 0) {
      links.add(
        AlignmentLink(
          source: SelectionRange(i, i + di - 1),
          target: SelectionRange(j, j + dj - 1),
          confidence: (_blockConfidence(sim, i, j, di, dj) * confidenceScale)
              .clamp(0.05, 0.97),
        ),
      );
      for (var a = i; a < i + di; a++) {
        coveredSource.add(a);
      }
    }
    i += di;
    j += dj;
  }

  // Palavras da origem sem link (puladas): liga ao destino posicional
  // mais próximo, com confiança baixa e aviso. Clique nunca fica vazio,
  // mas também nunca finge certeza.
  for (var s = 0; s < n; s++) {
    if (coveredSource.contains(s) || !sourceTokens[s].isWord) continue;
    final t = _positionalTarget(s, n, m);
    links.add(
      AlignmentLink(
        source: SelectionRange(s, s),
        target: SelectionRange(t, t),
        confidence: 0.2,
        notePt:
            'Sem correspondente direto estimado nesta frase; '
            'mostrando o trecho mais próximo. Pode ser só função gramatical.',
      ),
    );
  }

  links.sort((a, b) => a.source.start.compareTo(b.source.start));
  return links;
}

double _blockConfidence(
  double Function(int, int) sim,
  int i,
  int j,
  int di,
  int dj,
) {
  var best = -1.0;
  var sum = 0.0;
  var count = 0;
  for (var a = i; a < i + di; a++) {
    for (var b = j; b < j + dj; b++) {
      final s = sim(a, b);
      sum += s;
      count++;
      if (s > best) best = s;
    }
  }
  final average = count == 0 ? 0.0 : sum / count;
  final quality = 0.55 * average + 0.45 * best;
  // Mapeia qualidade (-1..1) para confiança (0.05..0.97).
  return (0.5 + 0.47 * quality).clamp(0.05, 0.97);
}

int _positionalTarget(int sourceIndex, int sourceCount, int targetCount) {
  if (targetCount <= 1 || sourceCount <= 1) return 0;
  final ratio = sourceIndex / (sourceCount - 1);
  return (ratio * (targetCount - 1)).round().clamp(0, targetCount - 1);
}

/// Similaridade do cosseno entre dois vetores (0 se algum for nulo).
double cosineSimilarity(List<double> a, List<double> b) {
  final length = math.min(a.length, b.length);
  if (length == 0) return 0;
  var dot = 0.0;
  var normA = 0.0;
  var normB = 0.0;
  for (var i = 0; i < length; i++) {
    dot += a[i] * b[i];
    normA += a[i] * a[i];
    normB += b[i] * b[i];
  }
  if (normA == 0 || normB == 0) return 0;
  return dot / (math.sqrt(normA) * math.sqrt(normB));
}

/// Matriz de similaridade a partir de embeddings por token.
/// Vetores ausentes (null) viram similaridade 0.
List<List<double>> similarityFromEmbeddings(
  List<List<double>?> sourceVectors,
  List<List<double>?> targetVectors,
) {
  return [
    for (final source in sourceVectors)
      [
        for (final target in targetVectors)
          if (source == null || target == null)
            0.0
          else
            cosineSimilarity(source, target),
      ],
  ];
}
