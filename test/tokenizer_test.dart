import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_contextual/core/tokenizer.dart';

void main() {
  group('tokenize', () {
    test('palavras, pontuação e offsets', () {
      const text = 'Je me suis rendu compte.';
      final tokens = tokenize(text);
      expect(tokens.map((t) => t.text), [
        'Je',
        'me',
        'suis',
        'rendu',
        'compte',
        '.',
      ]);
      expect(tokens.last.isWord, isFalse);
      for (final token in tokens) {
        expect(text.substring(token.start, token.end), token.text);
      }
    });

    test('apóstrofo e hífen internos ficam na palavra', () {
      final tokens = tokenize("l'école dar-se well-known");
      expect(tokens.map((t) => t.text), ["l'école", 'dar-se', 'well-known']);
      expect(tokens.every((t) => t.isWord), isTrue);
    });

    test('acentos nórdicos são letras', () {
      final tokens = tokenize('Æble øl ål');
      expect(tokens.map((t) => t.text), ['Æble', 'øl', 'ål']);
    });
  });

  group('splitSentences', () {
    test('divide frases simples', () {
      expect(splitSentences('Bonjour le monde. Comment ça va ? Très bien !'), [
        'Bonjour le monde.',
        'Comment ça va ?',
        'Très bien !',
      ]);
    });

    test('não corta decimal nem abreviatura', () {
      expect(splitSentences('O Dr. Silva pagou 3.5 mil. Depois saiu.'), [
        'O Dr. Silva pagou 3.5 mil.',
        'Depois saiu.',
      ]);
    });

    test('texto vazio e quebras de linha', () {
      expect(splitSentences('   '), isEmpty);
      expect(splitSentences('Primeira linha\n\nSegunda parte'), [
        'Primeira linha',
        'Segunda parte',
      ]);
    });
  });

  group('normalizeWord', () {
    test('remove acentos e baixa a caixa', () {
      expect(normalizeWord('Français'), 'francais');
      expect(normalizeWord('Æble'), 'aeble');
      expect(normalizeWord('straße'), 'strasse');
      expect(normalizeWord('coração'), 'coracao');
    });
  });
}
