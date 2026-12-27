import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_contextual/alignment/similarity.dart';
import 'package:tradutor_contextual/core/alignment.dart';
import 'package:tradutor_contextual/core/expressions.dart';
import 'package:tradutor_contextual/core/languages.dart';
import 'package:tradutor_contextual/core/models.dart';
import 'package:tradutor_contextual/core/tokenizer.dart';

void main() {
  group('alignTokens (programação dinâmica)', () {
    test('identidade: cada palavra liga na correspondente', () {
      final source = tokenize('o gato dorme');
      final target = tokenize('the cat sleeps');
      final similarity = [
        [0.9, 0.0, 0.0],
        [0.0, 0.9, 0.0],
        [0.0, 0.0, 0.9],
      ];
      final links = alignTokens(
        sourceTokens: source,
        targetTokens: target,
        similarity: similarity,
      );
      expect(links.length, 3);
      for (var i = 0; i < 3; i++) {
        expect(links[i].source, SelectionRange(i, i));
        expect(links[i].target, SelectionRange(i, i));
        expect(links[i].confidence, greaterThan(0.7));
      }
    });

    test('expressão: várias palavras viram uma no destino', () {
      // "je me suis rendu compte" -> "eu percebi"
      final source = tokenize('je me suis rendu compte');
      final target = tokenize('eu percebi');
      final similarity = [
        [0.9, 0.0],
        [0.0, 0.6],
        [0.0, 0.6],
        [0.0, 0.7],
        [0.0, 0.6],
      ];
      var links = alignTokens(
        sourceTokens: source,
        targetTokens: target,
        similarity: similarity,
      );
      links = mergeExpressionLinks(
        links,
        detectExpressions(source, AppLanguage.french),
      );
      // "me suis rendu compte" não é a expressão cadastrada
      // ("se rendre compte"); sem fusão forçada, os links do DP já
      // devem cobrir a origem inteira sem deixar clique vazio.
      final covered = <int>{};
      for (final link in links) {
        for (var i = link.source.start; i <= link.source.end; i++) {
          covered.add(i);
        }
      }
      expect(covered, {0, 1, 2, 3, 4});
    });

    test('detecta e funde "se rendre compte" como unidade', () {
      final source = tokenize('il faut se rendre compte de cela');
      final target = tokenize('é preciso perceber isso');
      final similarity = positionalSimilarity(source, target);
      var links = alignTokens(
        sourceTokens: source,
        targetTokens: target,
        similarity: similarity,
      );
      final detected = detectExpressions(source, AppLanguage.french);
      expect(detected, hasLength(1));
      expect(detected.single.entry.phrase, 'se rendre compte');
      links = mergeExpressionLinks(links, detected);
      final merged = links.where((l) => l.isExpression).toList();
      expect(merged, hasLength(1));
      expect(
        merged.single.source.textFrom(
          'il faut se rendre compte de cela',
          source,
        ),
        'se rendre compte',
      );
    });

    test('palavra sem correspondente ganha link estimado com aviso', () {
      final source = tokenize('o gato preto dorme');
      final target = tokenize('the cat sleeps');
      final similarity = [
        [0.9, 0.0, 0.0],
        [0.0, 0.9, 0.0],
        [-0.5, -0.5, -0.5], // "preto" sem correspondente
        [0.0, 0.0, 0.9],
      ];
      final links = alignTokens(
        sourceTokens: source,
        targetTokens: target,
        similarity: similarity,
      );
      final covered = <int>{};
      for (final link in links) {
        for (var i = link.source.start; i <= link.source.end; i++) {
          covered.add(i);
        }
      }
      expect(covered, containsAll([0, 1, 2, 3]));
    });

    test('frases vazias não quebram', () {
      expect(
        alignTokens(
          sourceTokens: const [],
          targetTokens: tokenize('olá'),
          similarity: const [],
        ),
        isEmpty,
      );
    });
  });

  group('cosineSimilarity', () {
    test('vetores iguais, ortogonais e nulos', () {
      expect(cosineSimilarity([1, 0], [1, 0]), closeTo(1, 1e-9));
      expect(cosineSimilarity([1, 0], [0, 1]), closeTo(0, 1e-9));
      expect(cosineSimilarity([0, 0], [1, 1]), 0);
      expect(cosineSimilarity([], [1]), 0);
    });
  });

  group('SentencePair.translationForSelection', () {
    test('clique em "rendu" mostra o conjunto, não a palavra isolada', () {
      const sourceText = 'je me suis rendu compte que ça marche';
      const targetText = 'eu percebi que isso funciona';
      final source = tokenize(sourceText);
      final target = tokenize(targetText);
      final pair = SentencePair(
        sourceText: sourceText,
        targetText: targetText,
        sourceTokens: source,
        targetTokens: target,
        links: const [
          AlignmentLink(
            source: SelectionRange(0, 4),
            target: SelectionRange(0, 1),
            confidence: 0.8,
            isExpression: true,
          ),
          AlignmentLink(
            source: SelectionRange(5, 5),
            target: SelectionRange(2, 2),
            confidence: 0.9,
          ),
        ],
        mode: EngineMode.offlineLocal,
        alignmentMethod: AlignmentMethod.contextualEmbeddings,
        engineLabel: 'teste',
      );
      // Token 3 = "rendu".
      final translation = pair.translationForSelection(
        const SelectionRange(3, 3),
      );
      expect(translation.text, 'eu percebi');
      expect(translation.isExpression, isTrue);
    });
  });
}
