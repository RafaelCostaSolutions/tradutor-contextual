import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_contextual/engines/translation_engine.dart';
import 'package:tradutor_contextual/engines/windows_helper_client.dart';

/// Processo falso do helper: responde JSON por linha, com atraso
/// configurável, e pode "morrer" escrevendo no stderr.
class FakeHelperProcess implements Process {
  FakeHelperProcess({this.delay = Duration.zero, this.dieOnMethod});

  final Duration delay;
  final String? dieOnMethod;

  final _stdout = StreamController<List<int>>();
  final _stderr = StreamController<List<int>>();
  final _exit = Completer<int>();
  late final IOSink _stdin = IOSink(_StdinSink(_onStdinLine));

  final List<String> receivedMethods = [];
  String _buffer = '';

  void _onStdinLine(String chunk) {
    _buffer += chunk;
    while (_buffer.contains('\n')) {
      final index = _buffer.indexOf('\n');
      final line = _buffer.substring(0, index);
      _buffer = _buffer.substring(index + 1);
      if (line.trim().isEmpty) continue;
      final request = jsonDecode(line) as Map;
      final method = request['method'] as String;
      receivedMethods.add(method);
      if (method == dieOnMethod) {
        _stderr.add(utf8.encode('falha simulada do helper\n'));
        scheduleMicrotask(() {
          _stdout.close();
          if (!_exit.isCompleted) _exit.complete(1);
        });
        continue;
      }
      Future<void>.delayed(delay, () {
        if (_stdout.isClosed) return;
        _stdout.add(
          utf8.encode(
            '${jsonEncode({
              'id': request['id'],
              'ok': true,
              'result': {'method': method},
            })}\n',
          ),
        );
      });
    }
  }

  @override
  int get pid => 4242;

  @override
  Future<int> get exitCode => _exit.future;

  @override
  Stream<List<int>> get stdout => _stdout.stream;

  @override
  Stream<List<int>> get stderr => _stderr.stream;

  @override
  IOSink get stdin => _stdin;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    if (!_exit.isCompleted) _exit.complete(0);
    return true;
  }
}

class _StdinSink implements StreamSink<List<int>> {
  _StdinSink(this._onText);

  final void Function(String) _onText;
  final _done = Completer<void>();

  @override
  void add(List<int> event) => _onText(utf8.decode(event));

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final event in stream) {
      add(event);
    }
  }

  @override
  Future<void> close() async {
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;
}

void main() {
  group('WindowsHelperClient', () {
    test('chamadas concorrentes iniciam um único processo', () async {
      var starts = 0;
      final fake = FakeHelperProcess(delay: const Duration(milliseconds: 30));
      final client = WindowsHelperClient(
        helperPresent: true,
        starter: (executable, args) async {
          starts++;
          await Future<void>.delayed(const Duration(milliseconds: 20));
          return fake;
        },
      );

      final results = await Future.wait([
        client.call('status', <String, Object?>{}),
        client.call('translate', <String, Object?>{}),
        client.call('embeddings', <String, Object?>{}),
      ]);

      expect(starts, 1);
      expect(results.map((r) => r['method']), [
        'status',
        'translate',
        'embeddings',
      ]);
      await client.dispose();
    });

    test('fila serializa: segunda chamada espera a primeira', () async {
      final fake = FakeHelperProcess(delay: const Duration(milliseconds: 50));
      final client = WindowsHelperClient(
        helperPresent: true,
        starter: (executable, args) async => fake,
      );

      final first = client.call('ensureModels', <String, Object?>{});
      final second = client.call('status', <String, Object?>{});
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // A segunda ainda não chegou ao helper.
      expect(fake.receivedMethods, ['ensureModels']);
      await Future.wait([first, second]);
      expect(fake.receivedMethods, ['ensureModels', 'status']);
      await client.dispose();
    });

    test('helper que morre falha rápido com stderr na mensagem', () async {
      final fake = FakeHelperProcess(dieOnMethod: 'translate');
      final client = WindowsHelperClient(
        helperPresent: true,
        starter: (executable, args) async => fake,
      );

      await expectLater(
        client.call('translate', <String, Object?>{}),
        throwsA(
          isA<TranslationException>().having(
            (TranslationException e) => e.messagePt,
            'messagePt',
            contains('falha simulada do helper'),
          ),
        ),
      );
      await client.dispose();
    });

    test('helper ausente explica extrair o zip inteiro', () async {
      final client = WindowsHelperClient(
        helperPresent: false,
        starter: (executable, args) async =>
            throw StateError('não devia iniciar'),
      );

      await expectLater(
        client.call('status', <String, Object?>{}),
        throwsA(
          isA<TranslationException>().having(
            (TranslationException e) => e.messagePt,
            'messagePt',
            contains('windows_helper/'),
          ),
        ),
      );
      await client.dispose();
    });
  });
}
