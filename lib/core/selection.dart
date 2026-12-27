import 'models.dart';

/// Lógica de seleção por toque/clique, igual no celular e no desktop:
///
/// 1. Primeiro toque numa palavra: seleciona só ela.
/// 2. Segundo toque em outra palavra: seleciona o intervalo inteiro
///    entre a primeira e a última (a frase/trecho).
/// 3. Terceiro toque: começa uma seleção nova naquela palavra.
///
/// Tocar de novo na mesma palavra mantém a seleção de uma palavra.
/// O botão "Limpar seleção" zera tudo.
class SelectionController {
  SelectionRange? _range;
  bool _awaitingSecondTap = false;

  SelectionRange? get range => _range;
  bool get hasSelection => _range != null;

  void tap(int tokenIndex) {
    if (_range == null || !_awaitingSecondTap) {
      _range = SelectionRange(tokenIndex, tokenIndex);
      _awaitingSecondTap = true;
      return;
    }
    if (_range!.isSingle && _range!.start == tokenIndex) {
      // Mesmo toque de novo: mantém, continua esperando o segundo.
      return;
    }
    _range = SelectionRange.normalized(_range!.start, tokenIndex);
    _awaitingSecondTap = false;
  }

  void selectRange(int start, int end) {
    _range = SelectionRange.normalized(start, end);
    _awaitingSecondTap = false;
  }

  void clear() {
    _range = null;
    _awaitingSecondTap = false;
  }
}
