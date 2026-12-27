import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_contextual/core/languages.dart';
import 'package:tradutor_contextual/core/models.dart';

void main() {
  group('AppLanguage', () {
    test('são 11 idiomas com códigos únicos', () {
      expect(AppLanguage.values, hasLength(11));
      expect(AppLanguage.values.map((l) => l.code).toSet(), hasLength(11));
    });

    test('norueguês: nb no Bergamot, no no ML Kit', () {
      expect(AppLanguage.norwegian.code, 'nb');
      expect(AppLanguage.norwegian.mlKitCode, 'no');
      expect(AppLanguage.fromCode('nb'), AppLanguage.norwegian);
      expect(AppLanguage.fromCode('no'), AppLanguage.norwegian);
    });

    test('variantes assumidas', () {
      expect(AppLanguage.portuguese.bcp47, 'pt-BR');
      expect(AppLanguage.english.bcp47, 'en-US');
      expect(AppLanguage.norwegian.bcp47, 'nb-NO');
    });
  });

  group('JSON local', () {
    test('SavedItem ida e volta', () {
      final item = SavedItem(
        id: '1',
        sourceText: 'rendu compte',
        targetText: 'percebi',
        sourceLanguage: AppLanguage.french,
        targetLanguage: AppLanguage.portuguese,
        contextSentence: 'Je me suis rendu compte.',
        createdAt: DateTime.utc(2026, 12, 27),
      );
      final restored = SavedItem.fromJson(item.toJson());
      expect(restored.sourceText, item.sourceText);
      expect(restored.targetLanguage, AppLanguage.portuguese);
      expect(restored.createdAt, item.createdAt);
    });

    test('HistoryEntry ida e volta', () {
      final entry = HistoryEntry(
        id: '2',
        sourceText: 'God morgen',
        targetText: 'Bom dia',
        sourceLanguage: AppLanguage.norwegian,
        targetLanguage: AppLanguage.portuguese,
        createdAt: DateTime.utc(2026, 12, 27),
      );
      final restored = HistoryEntry.fromJson(entry.toJson());
      expect(restored.sourceLanguage, AppLanguage.norwegian);
      expect(restored.targetText, 'Bom dia');
    });
  });
}
