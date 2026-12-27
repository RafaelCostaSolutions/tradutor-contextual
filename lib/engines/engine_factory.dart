import 'dart:io' show Platform;

import '../alignment/embedding_provider.dart';
import '../alignment/ios_embedding_provider.dart';
import '../alignment/windows_embedding_provider.dart';
import 'mlkit_engine.dart';
import 'translation_engine.dart';
import 'windows_helper_client.dart';
import 'windows_helper_engine.dart';

/// Monta motor de tradução + provedor de embeddings da plataforma.
///
/// - iPhone/iPad: ML Kit + NLContextualEmbedding.
/// - Windows: helper Bergamot + embeddings ONNX multilíngues.
/// - Outras plataformas (dev): motor indisponível com explicação.
class PlatformEngines {
  PlatformEngines({required this.translation, required this.embeddings});

  final TranslationEngine translation;
  final EmbeddingProvider embeddings;

  Future<void> dispose() => translation.dispose();
}

PlatformEngines createPlatformEngines() {
  if (Platform.isIOS || Platform.isAndroid) {
    return PlatformEngines(
      translation: MlKitEngine(),
      embeddings: Platform.isIOS
          ? IosEmbeddingProvider()
          : const NullEmbeddingProvider(),
    );
  }
  if (Platform.isWindows) {
    final client = WindowsHelperClient();
    return PlatformEngines(
      translation: WindowsHelperEngine(client),
      embeddings: WindowsEmbeddingProvider(client),
    );
  }
  return PlatformEngines(
    translation: _UnavailableEngine(),
    embeddings: const NullEmbeddingProvider(),
  );
}

class _UnavailableEngine implements TranslationEngine {
  @override
  String get label => 'Sem motor nesta plataforma';

  @override
  Future<EngineStatus> status(source, target) async => const EngineStatus(
    available: false,
    modelsReady: false,
    messagePt:
        'Este app foi feito para iPhone (iOS 18) e Windows 11. '
        'Nesta plataforma não há motor de tradução local.',
  );

  @override
  Future<void> ensureModels(source, target, {onProgress}) async {
    throw const TranslationException('Sem motor de tradução nesta plataforma.');
  }

  @override
  Future<never> translateSentence(sentence, source, target) async {
    throw const TranslationException('Sem motor de tradução nesta plataforma.');
  }

  @override
  Future<void> dispose() async {}
}
