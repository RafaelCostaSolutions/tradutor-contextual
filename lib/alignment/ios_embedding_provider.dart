import 'package:flutter/services.dart';

import '../core/languages.dart';
import '../core/models.dart';
import 'embedding_provider.dart';

/// Embeddings contextuais no iPhone via NLContextualEmbedding.
///
/// O código Swift fica em ios_native/ContextualEmbeddingChannel.swift e
/// é integrado ao Runner pelo script scripts/apply_ios_integration.py.
/// O modelo latino da Apple cobre os 11 idiomas do app; o asset
/// (<100 MB, do sistema) é baixado uma vez e depois funciona offline.
class IosEmbeddingProvider implements EmbeddingProvider {
  static const MethodChannel _channel = MethodChannel(
    'tradutor_contextual/contextual_embedding',
  );

  @override
  String get label => 'NLContextualEmbedding (Apple, no iPhone)';

  @override
  Future<bool> ensureAssets(AppLanguage language) async {
    try {
      final ok = await _channel.invokeMethod<bool>('requestAssets', {
        'language': language.code,
      });
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<List<List<double>?>?> embedTokens(
    String text,
    AppLanguage language,
    List<Token> tokens,
  ) async {
    try {
      final result = await _channel.invokeMapMethod<String, Object?>('embed', {
        'text': text,
        'language': language.code,
      });
      if (result == null) return null;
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
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }
}
