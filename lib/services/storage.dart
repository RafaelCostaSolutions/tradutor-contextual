import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../core/models.dart';

/// Persistência local simples: um JSON na pasta de dados do app.
/// Sem conta, sem nuvem, sem custo. Histórico limitado para não crescer
/// sem fim; salvos ficam até o usuário apagar.
abstract class LocalStore {
  Future<List<SavedItem>> loadSaved();
  Future<void> saveSaved(List<SavedItem> items);
  Future<List<HistoryEntry>> loadHistory();
  Future<void> saveHistory(List<HistoryEntry> entries);
}

class JsonFileStore implements LocalStore {
  static const int maxHistoryEntries = 200;

  File? _file;

  Future<File> _dataFile() async {
    if (_file != null) return _file!;
    final dir = await getApplicationSupportDirectory();
    _file = File('${dir.path}/tradutor_contextual.json');
    return _file!;
  }

  Future<Map<String, Object?>> _readAll() async {
    final file = await _dataFile();
    if (!await file.exists()) return {'saved': [], 'history': []};
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) return decoded.cast<String, Object?>();
    } catch (_) {
      // Arquivo corrompido: guarda cópia .bak e recomeça vazio,
      // em vez de travar o app.
      try {
        await file.copy('${file.path}.bak');
      } catch (_) {}
    }
    return {'saved': [], 'history': []};
  }

  Future<void> _writeAll(Map<String, Object?> data) async {
    final file = await _dataFile();
    // Escrita atômica: grava em temporário e renomeia.
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(file.path);
  }

  @override
  Future<List<SavedItem>> loadSaved() async {
    final data = await _readAll();
    final raw = data['saved'];
    if (raw is! List) return [];
    return [
      for (final item in raw)
        if (item is Map) SavedItem.fromJson(item.cast<String, Object?>()),
    ];
  }

  @override
  Future<void> saveSaved(List<SavedItem> items) async {
    final data = await _readAll();
    data['saved'] = [for (final item in items) item.toJson()];
    await _writeAll(data);
  }

  @override
  Future<List<HistoryEntry>> loadHistory() async {
    final data = await _readAll();
    final raw = data['history'];
    if (raw is! List) return [];
    return [
      for (final item in raw)
        if (item is Map) HistoryEntry.fromJson(item.cast<String, Object?>()),
    ];
  }

  @override
  Future<void> saveHistory(List<HistoryEntry> entries) async {
    final data = await _readAll();
    data['history'] = [
      for (final entry in entries.take(maxHistoryEntries)) entry.toJson(),
    ];
    await _writeAll(data);
  }
}

/// Loja em memória, para testes e pré-visualização.
class InMemoryStore implements LocalStore {
  List<SavedItem> _saved = [];
  List<HistoryEntry> _history = [];

  @override
  Future<List<SavedItem>> loadSaved() async => List.of(_saved);

  @override
  Future<void> saveSaved(List<SavedItem> items) async =>
      _saved = List.of(items);

  @override
  Future<List<HistoryEntry>> loadHistory() async => List.of(_history);

  @override
  Future<void> saveHistory(List<HistoryEntry> entries) async =>
      _history = List.of(entries);
}
