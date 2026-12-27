import '../alignment/embedding_provider.dart';
import '../alignment/similarity.dart';
import '../core/alignment.dart';
import '../core/expressions.dart';
import '../core/languages.dart';
import '../core/models.dart';
import '../core/tokenizer.dart';
import '../engines/translation_engine.dart';

/// Orquestra o fluxo central do app:
///
/// 1. divide o texto em frases;
/// 2. traduz frase por frase no motor local (contexto da frase inteira,
///    nunca palavra isolada — esse era o problema da tentativa anterior);
/// 3. alinha origem×destino por embeddings contextuais quando houver,
///    senão por estimativa posicional rotulada;
/// 4. funde expressões conhecidas como unidade.
///
/// Frase por frase também é a estratégia de memória para o iPhone XR
/// (3 GB de RAM): um par de idiomas carregado, uma frase por vez.
class TranslatorService {
  TranslatorService({required this.engine, required this.embeddings});

  final TranslationEngine engine;
  final EmbeddingProvider embeddings;

  Future<EngineStatus> status(AppLanguage source, AppLanguage target) =>
      engine.status(source, target);

  Future<void> ensureModels(
    AppLanguage source,
    AppLanguage target, {
    void Function(String messagePt)? onProgress,
  }) async {
    await engine.ensureModels(source, target, onProgress: onProgress);
    // Assets de embedding são opcionais: sem eles, o alinhamento cai
    // para a estimativa posicional (rotulada). Não bloqueia o uso.
    await embeddings.ensureAssets(source);
    await embeddings.ensureAssets(target);
  }

  Future<List<SentencePair>> translateText(
    String text,
    AppLanguage source,
    AppLanguage target, {
    void Function(int done, int total)? onProgress,
  }) async {
    final sentences = splitSentences(text);
    final results = <SentencePair>[];
    for (var i = 0; i < sentences.length; i++) {
      results.add(await _translateSentence(sentences[i], source, target));
      onProgress?.call(i + 1, sentences.length);
    }
    return results;
  }

  Future<SentencePair> _translateSentence(
    String sentence,
    AppLanguage source,
    AppLanguage target,
  ) async {
    final result = await engine.translateSentence(sentence, source, target);
    final sourceTokens = tokenize(sentence);
    final targetTokens = tokenize(result.text);

    // Frase muito longa: embeddings + matriz de similaridade pesam no
    // XR (e o modelo da Apple tem limite de sequência). Acima do teto,
    // usa a estimativa posicional rotulada em vez de travar o aparelho.
    const maxTokensForEmbeddings = 160;
    final useEmbeddings =
        sourceTokens.length <= maxTokensForEmbeddings &&
        targetTokens.length <= maxTokensForEmbeddings;
    final sourceVectors = useEmbeddings
        ? await embeddings.embedTokens(sentence, source, sourceTokens)
        : null;
    final targetVectors = useEmbeddings
        ? await embeddings.embedTokens(result.text, target, targetTokens)
        : null;

    final bool hasEmbeddings =
        sourceVectors != null &&
        targetVectors != null &&
        sourceVectors.any((v) => v != null) &&
        targetVectors.any((v) => v != null);

    final similarity = hasEmbeddings
        ? similarityFromEmbeddings(sourceVectors, targetVectors)
        : positionalSimilarity(sourceTokens, targetTokens);

    var links = alignTokens(
      sourceTokens: sourceTokens,
      targetTokens: targetTokens,
      similarity: similarity,
      // Estimativa posicional nunca deve parecer "confiança alta".
      confidenceScale: hasEmbeddings ? 1.0 : 0.65,
    );
    links = mergeExpressionLinks(
      links,
      detectExpressions(sourceTokens, source),
    );

    return SentencePair(
      sourceText: sentence,
      targetText: result.text,
      sourceTokens: sourceTokens,
      targetTokens: targetTokens,
      links: links,
      mode: result.mode,
      alignmentMethod: hasEmbeddings
          ? AlignmentMethod.contextualEmbeddings
          : AlignmentMethod.positionalEstimate,
      engineLabel: result.engineLabel,
      pivotNotePt: result.pivotNotePt,
    );
  }
}
