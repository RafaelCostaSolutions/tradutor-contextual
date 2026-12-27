import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'translation_engine.dart';

/// Como iniciar o processo do helper (injetável para teste).
typedef HelperProcessStarter = Future<Process> Function(
  String executable,
  List<String> args,
);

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
///
/// Robustez (relato real de 27/12/2026: app "parava e não dizia
/// nada"): chamadas são serializadas numa fila (o helper processa um
/// pedido por vez), a inicialização do processo é única mesmo com
/// chamadas concorrentes, as últimas linhas do stderr são guardadas
/// e entram na mensagem de erro, e a morte do processo falha rápido
/// com mensagem em português em vez de deixar a tela esperando.
class WindowsHelperClient {
  WindowsHelperClient({HelperProcessStarter? starter, bool? helperPresent})
    : _starter = starter ?? Process.start,
      _helperPresentOverride = helperPresent;

  final HelperProcessStarter _starter;
  final bool? _helperPresentOverride;

  Process? _process;
  Future<Process>? _starting;
  StreamSubscription<String>? _stdoutSub;
  StreamSubscription<String>? _stderrSub;
  int _nextId = 1;
  final Map<int, Completer<Map<String, Object?>>> _pending = {};
  final List<String> _stderrTail = [];

  /// Fila serializada: cada chamada espera a anterior terminar.
  Future<void> _queue = Future<void>.value();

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

  bool get helperInstalled => _helperPresentOverride ?? locateHelper() != null;

  static const _notFoundMessage =
      'Helper de tradução do Windows não encontrado. Extraia o zip '
      'inteiro do app para uma pasta e abra o executável de dentro '
      'dela, mantendo a pasta windows_helper/ ao lado dele. Não abra '
      'o app de dentro do zip.';

  Future<Process> _ensureStarted() {
    final running = _process;
    if (running != null) return Future.value(running);
    // Chamadas concorrentes compartilham a mesma inicialização:
    // nunca dois processos do helper ao mesmo tempo.
    return _starting ??= _start();
  }

  Future<Process> _start() async {
    try {
      final located = _helperPresentOverride == false ? null : locateHelper();
      if (located == null && _helperPresentOverride != true) {
        throw const TranslationException(_notFoundMessage);
      }
      final process = await _starter(
        located?.executable ?? 'bergamot_helper.exe',
        located?.args ?? const <String>[],
      );
      _process = process;
      _stderrTail.clear();
      _stdoutSub = process.stdout
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen(
            _onLine,
            onError: (Object _) => _failAll('a saída do helper falhou'),
            onDone: () => _failAll('o helper fechou'),
          );
      _stderrSub = process.stderr
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
            if (line.trim().isEmpty) return;
            _stderrTail.add(line.trim());
            if (_stderrTail.length > 5) _stderrTail.removeAt(0);
          }, onError: (_) {});
      unawaited(
        process.exitCode.then((code) {
          if (identical(_process, process)) {
            _failAll('o helper fechou (código $code)');
          }
        }),
      );
      return process;
    } finally {
      _starting = null;
    }
  }

  void _onLine(String line) {
    if (line.trim().isEmpty) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(line);
    } on FormatException {
      return;
    }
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
      final code = error is Map ? error['code'] as String? : null;
      completer.completeError(TranslationException(message, code: code));
    }
  }

  void _failAll(String reason) {
    if (_process == null && _pending.isEmpty) return;
    final pending = Map.of(_pending);
    _pending.clear();
    _process = null;
    final detail = _stderrTail.isEmpty
        ? ''
        : ' Detalhe técnico: ${_stderrTail.last}';
    for (final completer in pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(
          TranslationException(
            'O helper de tradução do Windows parou: $reason. '
            'Feche e abra o app e tente de novo.$detail',
          ),
        );
      }
    }
  }

  Future<Map<String, Object?>> call(
    String method,
    Map<String, Object?> params, {
    Duration timeout = const Duration(minutes: 5),
  }) {
    // Serializa: status/download/tradução nunca competem no helper.
    final result = _queue.then((_) => _callNow(method, params, timeout));
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<Map<String, Object?>> _callNow(
    String method,
    Map<String, Object?> params,
    Duration timeout,
  ) async {
    final process = await _ensureStarted();
    final id = _nextId++;
    final completer = Completer<Map<String, Object?>>();
    _pending[id] = completer;
    try {
      process.stdin.writeln(
        jsonEncode({'id': id, 'method': method, 'params': params}),
      );
      await process.stdin.flush();
    } catch (_) {
      _pending.remove(id);
      _failAll('não foi possível falar com o helper');
      throw TranslationException(
        'Não foi possível falar com o helper de tradução do Windows. '
        'Feche e abra o app e tente de novo.'
        '${_stderrTail.isEmpty ? '' : ' Detalhe técnico: ${_stderrTail.last}'}',
      );
    }
    return completer.future.timeout(
      timeout,
      onTimeout: () {
        _pending.remove(id);
        throw const TranslationException(
          'O helper do Windows demorou demais para responder. '
          'Confira a internet (na primeira vez ele baixa os pacotes) '
          'e tente de novo.',
        );
      },
    );
  }

  Future<void> dispose() async {
    await _stdoutSub?.cancel();
    await _stderrSub?.cancel();
    _process?.kill();
    _process = null;
    _pending.clear();
  }
}
