import 'models.dart';

/// Tokenização e divisão em frases, sem dependências (Dart puro).
///
/// Palavras incluem apóstrofos e hífens internos ("l'école",
/// "dar-se", "well-known"). Pontuação vira token não-clicável, para a
/// frase ser exibida como foi escrita e os offsets baterem com o texto.
final RegExp _tokenPattern = RegExp(
  r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*|[^\s\p{L}\p{N}]",
  unicode: true,
);

final RegExp _wordPattern = RegExp(r"^[\p{L}\p{N}]", unicode: true);

List<Token> tokenize(String text) {
  final tokens = <Token>[];
  for (final match in _tokenPattern.allMatches(text)) {
    final value = match.group(0)!;
    tokens.add(
      Token(
        index: tokens.length,
        text: value,
        start: match.start,
        end: match.end,
        isWord: _wordPattern.hasMatch(value),
      ),
    );
  }
  return tokens;
}

/// Abreviaturas comuns nos 11 idiomas que não encerram frase.
const Set<String> _abbreviations = {
  'sr',
  'sra',
  'dr',
  'dra',
  'prof',
  'etc',
  'ex',
  'p',
  'pp',
  'vol',
  'cap',
  'mr',
  'mrs',
  'ms',
  'st',
  'vs',
  'approx',
  'fig',
  'no',
  'nr',
  'm',
  'mme',
  'mlle',
  'art',
  'cf',
  'z',
  'b',
  'bzw',
  'ca',
  'u',
  'a',
  'bl',
  's',
  'f',
  'fx',
};

/// Divide o texto em frases, mantendo a pontuação final de cada uma.
///
/// Simples de propósito: corta em `. ! ? …` seguido de espaço/quebra,
/// sem cortar em decimais ("3.5") nem após abreviaturas conhecidas.
/// Linhas em branco também separam.
List<String> splitSentences(String text) {
  final normalized = text.replaceAll('\r\n', '\n').trim();
  if (normalized.isEmpty) return const [];

  final sentences = <String>[];
  final buffer = StringBuffer();
  final chars = normalized.split('');

  bool isDigit(String c) => c.codeUnitAt(0) >= 48 && c.codeUnitAt(0) <= 57;

  for (var i = 0; i < chars.length; i++) {
    final c = chars[i];
    buffer.write(c);

    if (c == '\n') {
      // Quebra de linha dupla encerra a frase; simples vira espaço.
      final next = i + 1 < chars.length ? chars[i + 1] : '';
      if (next == '\n') {
        _flush(sentences, buffer);
      } else {
        buffer.write(' ');
      }
      continue;
    }

    if (c != '.' && c != '!' && c != '?' && c != '…') continue;

    final prev = i > 0 ? chars[i - 1] : '';
    final next = i + 1 < chars.length ? chars[i + 1] : '';

    // Decimal: 3.5 / 1.000
    if (c == '.' && isDigit(prev) && isDigit(next)) continue;

    // Só encerra se vier espaço, quebra, aspas/fechamento ou fim.
    final nextIsBoundary =
        next.isEmpty ||
        next == ' ' ||
        next == '\n' ||
        next == '"' ||
        next == '”' ||
        next == ')' ||
        next == ']';
    if (!nextIsBoundary) continue;

    // Abreviatura: palavra imediatamente antes do ponto.
    if (c == '.') {
      final current = buffer.toString();
      final match = RegExp(
        r"([\p{L}]+)\.$",
        unicode: true,
      ).firstMatch(current.trimRight());
      final word = match?.group(1)?.toLowerCase();
      if (word != null && _abbreviations.contains(word)) continue;
      // Inicial de nome: "J. Silva"
      if (word != null && word.length == 1) continue;
    }

    // Consome pontuação/aspas de fechamento que pertencem à frase.
    var j = i + 1;
    while (j < chars.length && '"”’)]'.contains(chars[j])) {
      buffer.write(chars[j]);
      j++;
    }
    i = j - 1;
    _flush(sentences, buffer);
  }
  _flush(sentences, buffer);
  return sentences;
}

void _flush(List<String> sentences, StringBuffer buffer) {
  final value = buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  if (value.isNotEmpty) sentences.add(value);
  buffer.clear();
}

const Map<String, String> _diacritics = {
  'à': 'a',
  'á': 'a',
  'â': 'a',
  'ã': 'a',
  'ä': 'a',
  'å': 'a',
  'ā': 'a',
  'æ': 'ae',
  'ç': 'c',
  'ć': 'c',
  'è': 'e',
  'é': 'e',
  'ê': 'e',
  'ë': 'e',
  'ē': 'e',
  'ì': 'i',
  'í': 'i',
  'î': 'i',
  'ï': 'i',
  'ī': 'i',
  'ñ': 'n',
  'ò': 'o',
  'ó': 'o',
  'ô': 'o',
  'õ': 'o',
  'ö': 'o',
  'ø': 'o',
  'ō': 'o',
  'œ': 'oe',
  'ù': 'u',
  'ú': 'u',
  'û': 'u',
  'ü': 'u',
  'ū': 'u',
  'ý': 'y',
  'ÿ': 'y',
  'ß': 'ss',
  'š': 's',
  'ž': 'z',
  'č': 'c',
  'ł': 'l',
  'đ': 'd',
  'þ': 'th',
  'ð': 'd',
};

/// Minúsculas sem acentos, para comparar palavras e detectar expressões.
String normalizeWord(String word) {
  final lower = word.toLowerCase();
  final buffer = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    buffer.write(_diacritics[char] ?? char);
  }
  return buffer.toString();
}
