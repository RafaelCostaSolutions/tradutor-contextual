import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'translation_engine.dart';

/// Cliente do helper local do Windows (processo separado).
///
/// Protocolo: JSON por linha no stdin/stdout do helper.
/// Pedido:  {"id":1,"method":"translate","params":{...}}
/// Resposta:{"id":1,"ok":true,"result":{...}}
///      ou  {"id":1,"ok":false,"error":{"code":"...","messagePt":"..."}}
///
/// Ver windows_helper/protocol.md. O helper real é o
/// bergamot_helper.exe (.NET, Bergamot + embeddings ONNX), compilado
/// pelo GitHub Actions e empacotado em windows_helper/ ao lado do app.
/// O bergamot_helper.py é só referência para desenvolvimento.
class WindowsHelperClient {
  Process? _process;
  StreamSubscription<String>? _stdoutSub;
  int _nextId = 1;
  final Map<int, Completer<Map<String, Object?>>> _pending = {};

  /// Procura o executável do helper nesta ordem:
  /// 1. variável de ambiente TRADUTOR_HELPER;
  /// 2. windows_helper/bergamot_helper.exe ao lado do app;
  /// 3. windows_helper/bergamot_helper.py via python (só p/ testes).
  static ({String executable, List<String> args})? locateHelper() {
    final fromEnv = Platform.environment['TRADUTOR_HELPER'];
    if (fromEnv != null && fromEnv.isNotEmpty && File(fromEnv).existsSync()) {
      return (executable: fromEnv, args: const <String>[]);
    }
    final appDir = File(Platform.resolvedExecutable).parent.path;
    final candidates = [
      '$appDir\\windows_helper\\bergamot_helper.exe',
      '$appDir\\bergamot_helper.exe',
      'windows_helper\\bergamot_helper.exe',
    ];
    for (final candidate in candidates) {
      if (File(candidate).existsSync()) {
        return (executable: candidate, args: const <String>[]);
      }
    }
    final scriptCandidates = [
      '$appDir\\windows_helper\\bergamot_helper.py',
      'windows_helper\\bergamot_helper.py',
    ];
    for (final script in scriptCandidates) {
      if (File(script).existsSync()) {
        return (executable: 'python', args: [script]);
      }
    }
    return null;
  }

  bool get helperInstalled => locateHelper() != null;

  Future<void> _ensureStarted() async {
    if (_process != null) return;
    final located = locateHelper();
    if (located == null) {
      throw const TranslationException(
        'Helper de tradução do Windows não encontrado. Baixe o zip '
        'completo do app e mantenha a pasta windows_helper/ ao lado '
        'do executável.',
      );
    }
    final process = await Process.start(located.executable, located.args);
    _process = process;
    _stdoutSub = process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(_onLine, onError: _failAll, onDone: () => _failAll(null));
    // stderr do helper vai para o console do app (diagnóstico).
    process.stderr.transform(utf8.decoder).listen((_) {});
  }

  void _onLine(String line) {
    if (line.trim().isEmpty) return;
    final decoded = jsonDecode(line);
    if (decoded is! Map) return;
    final id = decoded['id'];
    if (id is! int) return;
    final completer = _pending.remove(id);
    if (completer == null || completer.isCompleted) return;
    if (decoded['ok'] == true) {
      final result = decoded['result'];
      completer.complete(
        result is Map ? result.cast<String, Object?>() : <String, Object?>{},
      );
    } else {
      final error = decoded['error'];
      final message = error is Map
          ? (error['messagePt'] as String? ?? 'Erro no helper do Windows.')
          : 'Erro no helper do Windows.';
      completer.completeError(TranslationException(message));
    }
  }

  void _failAll(Object? _) {
    final pending = Map.of(_pending);
    _pending.clear();
    _process = null;
    for (final completer in pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          const TranslationException(
            'O helper de tradução do Windows fechou inesperadamente.',
          ),
        );
      }
    }
  }

  Future<Map<String, Object?>> call(
    String method,
    Map<String, Object?> params, {
    Duration timeout = const Duration(minutes: 5),
  }) async {
    await _ensureStarted();
    final id = _nextId++;
    final completer = Completer<Map<String, Object?>>();
    _pending[id] = completer;
    _process!.stdin.writeln(
      jsonEncode({'id': id, 'method': method, 'params': params}),
    );
    await _process!.stdin.flush();
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw const TranslationException(
          'O helper do Windows demorou demais para responder.',
        );
      },
    );
  }

  Future<void> dispose() async {
    await _stdoutSub?.cancel();
    _process?.kill();
    _process = null;
    _pending.clear();
  }
}
