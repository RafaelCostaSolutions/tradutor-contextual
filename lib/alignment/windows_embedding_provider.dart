import '../core/languages.dart';
import '../core/models.dart';
import '../engines/translation_engine.dart';
import '../engines/windows_helper_client.dart';
import 'embedding_provider.dart';

/// Embeddings contextuais no Windows, via helper local.
///
/// paraphrase-multilingual-MiniLM-L12-v2 em ONNX int8 (~118 MB,
/// licença Apache-2.0, cobre os 11 idiomas), rodando no helper com
/// onnxruntime. Download único junto dos pacotes offline; sem ele, o
/// app cai para a estimativa posicional rotulada.
class WindowsEmbeddingProvider implements EmbeddingProvider {
  WindowsEmbeddingProvider(this._client);

  final WindowsHelperClient _client;

  @override
  String get label => 'Embeddings ONNX multilíngues no helper do Windows';

  @override
  Future<bool> ensureAssets(AppLanguage language) async {
    if (!_client.helperInstalled) return false;
    try {
      // Download único de ~123 MB na primeira vez: timeout folgado.
      final result = await _client.call('ensureEmbeddings', {
        'language': language.code,
      }, timeout: const Duration(minutes: 30));
      return result['ready'] as bool? ?? false;
    } on TranslationException {
      return false;
    }
  }

  @override
  Future<List<List<double>?>?> embedTokens(
    String text,
    AppLanguage language,
    List<Token> tokens,
  ) async {
    if (!_client.helperInstalled) return null;
    try {
      final result = await _client.call('embeddings', {
        'text': text,
        'language': language.code,
      });
      final rawTokens = result['tokens'];
      if (rawTokens is! List) return null;
      final subwords = <({int start, int end, List<double> vector})>[];
      for (final raw in rawTokens) {
        if (raw is! Map) continue;
        final start = raw['start'];
        final end = raw['end'];
        final vector = raw['vector'];
        if (start is! int || end is! int || vector is! List) continue;
        subwords.add((
          start: start,
          end: end,
          vector: [for (final v in vector) (v as num).toDouble()],
        ));
      }
      if (subwords.isEmpty) return null;
      return aggregateSubwordVectors(tokens: tokens, subwords: subwords);
    } on TranslationException {
      return null;
    }
  }
}
