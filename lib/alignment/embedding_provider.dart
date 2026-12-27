import '../core/languages.dart';
import '../core/models.dart';

/// Fonte de embeddings contextuais por token, para alinhar a frase
/// original com a tradução pelo sentido no contexto.
///
/// Implementações:
/// - iOS: NLContextualEmbedding via canal nativo Swift
///   (modelo latino da Apple cobre os 11 idiomas);
/// - Windows: helper local com modelo ONNX multilíngue
///   (paraphrase-multilingual-MiniLM-L12-v2 int8). Sem o modelo
///   baixado, cai para a estimativa posicional, rotulada na tela.
abstract class EmbeddingProvider {
  String get label;

  /// Garante os assets do modelo (download único, com internet).
  /// Retorna false se não der — o app segue com estimativa posicional.
  Future<bool> ensureAssets(AppLanguage language);

  /// Um vetor por token (null quando o token não tem vetor).
  /// Retorna null se embeddings não estiverem disponíveis.
  Future<List<List<double>?>?> embedTokens(
    String text,
    AppLanguage language,
    List<Token> tokens,
  );
}

/// Sem embeddings: força a estimativa posicional rotulada.
class NullEmbeddingProvider implements EmbeddingProvider {
  const NullEmbeddingProvider();

  @override
  String get label => 'Sem embeddings nesta plataforma';

  @override
  Future<bool> ensureAssets(AppLanguage language) async => false;

  @override
  Future<List<List<double>?>?> embedTokens(
    String text,
    AppLanguage language,
    List<Token> tokens,
  ) async => null;
}

/// Junta vetores de subpalavras (offsets de caracteres) num vetor por
/// token do app, por média. Usado pelo canal iOS e pelo helper Windows.
List<List<double>?> aggregateSubwordVectors({
  required List<Token> tokens,
  required List<({int start, int end, List<double> vector})> subwords,
}) {
  return [
    for (final token in tokens)
      _meanVector([
        for (final sub in subwords)
          if (sub.start < token.end && sub.end > token.start) sub.vector,
      ]),
  ];
}

List<double>? _meanVector(List<List<double>> vectors) {
  if (vectors.isEmpty) return null;
  final dimension = vectors.first.length;
  final sum = List<double>.filled(dimension, 0);
  for (final vector in vectors) {
    for (var i = 0; i < dimension && i < vector.length; i++) {
      sum[i] += vector[i];
    }
  }
  return [for (final value in sum) value / vectors.length];
}
