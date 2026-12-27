import 'package:flutter_test/flutter_test.dart';
import 'package:tradutor_contextual/core/models.dart';
import 'package:tradutor_contextual/core/selection.dart';

void main() {
  group('SelectionController', () {
    test('primeiro toque seleciona uma palavra', () {
      final controller = SelectionController();
      controller.tap(3);
      expect(controller.range, const SelectionRange(3, 3));
    });

    test('segundo toque seleciona o intervalo inteiro', () {
      final controller = SelectionController();
      controller.tap(1);
      controller.tap(4);
      expect(controller.range, const SelectionRange(1, 4));
    });

    test('segundo toque para trás normaliza o intervalo', () {
      final controller = SelectionController();
      controller.tap(4);
      controller.tap(1);
      expect(controller.range, const SelectionRange(1, 4));
    });

    test('terceiro toque começa seleção nova', () {
      final controller = SelectionController();
      controller.tap(1);
      controller.tap(4);
      controller.tap(2);
      expect(controller.range, const SelectionRange(2, 2));
    });

    test('toque repetido na mesma palavra mantém a seleção', () {
      final controller = SelectionController();
      controller.tap(2);
      controller.tap(2);
      expect(controller.range, const SelectionRange(2, 2));
      controller.tap(5);
      expect(controller.range, const SelectionRange(2, 5));
    });

    test('clear zera', () {
      final controller = SelectionController();
      controller.tap(1);
      controller.clear();
      expect(controller.hasSelection, isFalse);
      expect(controller.range, isNull);
    });
  });
}
