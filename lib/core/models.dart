import 'languages.dart';

/// Como uma tradução/alinhamento foi produzido. A interface mostra isso
/// sempre: nada de fingir certeza onde há estimativa.
enum EngineMode {
  /// Tradução feita no aparelho, sem internet (após baixar pacotes).
  offlineLocal('Offline no aparelho'),

  /// Motor indisponível nesta plataforma/estado.
  unavailable('Indisponível');

  const EngineMode(this.labelPt);
  final String labelPt;
}

/// Método usado para alinhar palavras da origem com trechos do destino.
enum AlignmentMethod {
  /// Embeddings contextuais (NLContextualEmbedding no iOS; ONNX no Windows).
  contextualEmbeddings('Alinhamento por contexto (embeddings)'),

  /// Estimativa por posição + palavras iguais/cognatas. Menos confiável.
  positionalEstimate('Alinhamento estimado por posição');

  const AlignmentMethod(this.labelPt);
  final String labelPt;
}

String confidenceLabelPt(double confidence) {
  if (confidence >= 0.75) return 'confiança alta';
  if (confidence >= 0.45) return 'confiança média';
  return 'confiança baixa — confira';
}

/// Um token (palavra ou pontuação) com posição no texto original.
/// [start]/[end] são índices UTF-16, iguais aos de `String.substring`.
class Token {
  const Token({
    required this.index,
    required this.text,
    required this.start,
    required this.end,
    required this.isWord,
  });

  final int index;
  final String text;
  final int start;
  final int end;
  final bool isWord;

  @override
  String toString() => 'Token($index, "$text", $start..$end, word=$isWord)';
}

/// Intervalo de tokens selecionado (inclusive), sempre com start <= end.
class SelectionRange {
  const SelectionRange(this.start, this.end)
    : assert(start <= end, 'start deve ser <= end');

  factory SelectionRange.normalized(int a, int b) =>
      a <= b ? SelectionRange(a, b) : SelectionRange(b, a);

  final int start;
  final int end;

  int get length => end - start + 1;
  bool get isSingle => start == end;
  bool contains(int index) => index >= start && index <= end;
  bool overlaps(SelectionRange other) =>
      start <= other.end && other.start <= end;

  /// Texto original coberto pela seleção, usando os offsets dos tokens.
  String textFrom(String sentence, List<Token> tokens) {
    if (tokens.isEmpty) return '';
    final s = tokens[start.clamp(0, tokens.length - 1)].start;
    final e = tokens[end.clamp(0, tokens.length - 1)].end;
    return sentence.substring(s, e);
  }

  @override
  bool operator ==(Object other) =>
      other is SelectionRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() => 'SelectionRange($start..$end)';
}

/// Ligação entre um trecho da origem e um trecho do destino.
/// Trechos podem ter várias palavras (expressões) dos dois lados.
class AlignmentLink {
  const AlignmentLink({
    required this.source,
    required this.target,
    required this.confidence,
    this.isExpression = false,
    this.notePt,
  });

  final SelectionRange source;
  final SelectionRange target;

  /// 0..1. Estimativa, não garantia.
  final double confidence;

  /// Verdadeiro quando o trecho da origem é uma expressão conhecida
  /// tratada como unidade (ex.: "se rendre compte").
  final bool isExpression;

  final String? notePt;

  AlignmentLink copyWith({
    SelectionRange? source,
    SelectionRange? target,
    double? confidence,
    bool? isExpression,
    String? notePt,
  }) {
    return AlignmentLink(
      source: source ?? this.source,
      target: target ?? this.target,
      confidence: confidence ?? this.confidence,
      isExpression: isExpression ?? this.isExpression,
      notePt: notePt ?? this.notePt,
    );
  }
}

/// Uma frase traduzida, com tokens e alinhamento para os cliques.
class SentencePair {
  const SentencePair({
    required this.sourceText,
    required this.targetText,
    required this.sourceTokens,
    required this.targetTokens,
    required this.links,
    required this.mode,
    required this.alignmentMethod,
    required this.engineLabel,
    this.pivotNotePt,
  });

  final String sourceText;
  final String targetText;
  final List<Token> sourceTokens;
  final List<Token> targetTokens;
  final List<AlignmentLink> links;
  final EngineMode mode;
  final AlignmentMethod alignmentMethod;

  /// Ex.: "ML Kit no iPhone" ou "Bergamot no Windows".
  final String engineLabel;

  /// Ex.: "Passou pelo inglês (pivô) porque não há modelo direto."
  final String? pivotNotePt;

  double get overallConfidence {
    if (links.isEmpty) return 0;
    final sum = links.fold<double>(0, (acc, l) => acc + l.confidence);
    return sum / links.length;
  }

  /// Links que tocam a seleção do usuário.
  List<AlignmentLink> linksForSelection(SelectionRange selection) =>
      links.where((l) => l.source.overlaps(selection)).toList();

  /// Tradução contextual do trecho selecionado: união dos trechos de
  /// destino alinhados, na ordem do destino. Se houver buraco no meio
  /// (ex.: negação separada "ne ... pas"), devolve o intervalo contínuo
  /// inteiro, que é a frase como ela aparece na tradução.
  SelectionTranslation translationForSelection(SelectionRange selection) {
    final matched = linksForSelection(selection);
    if (matched.isEmpty || targetTokens.isEmpty) {
      return const SelectionTranslation(
        text: '',
        confidence: 0,
        notePt: 'Sem alinhamento para este trecho.',
      );
    }
    var tStart = matched.first.target.start;
    var tEnd = matched.first.target.end;
    var confidence = matched.first.confidence;
    var hasExpression = false;
    String? note;
    for (final link in matched) {
      if (link.target.start < tStart) tStart = link.target.start;
      if (link.target.end > tEnd) tEnd = link.target.end;
      if (link.confidence < confidence) confidence = link.confidence;
      hasExpression = hasExpression || link.isExpression;
      note ??= link.notePt;
    }
    final range = SelectionRange(
      tStart.clamp(0, targetTokens.length - 1),
      tEnd.clamp(0, targetTokens.length - 1),
    );
    return SelectionTranslation(
      text: range.textFrom(targetText, targetTokens),
      confidence: confidence,
      isExpression: hasExpression,
      notePt:
          note ??
          (hasExpression
              ? 'Expressão tratada como unidade: o sentido é do conjunto, '
                    'não palavra por palavra.'
              : null),
    );
  }
}

class SelectionTranslation {
  const SelectionTranslation({
    required this.text,
    required this.confidence,
    this.isExpression = false,
    this.notePt,
  });

  final String text;
  final double confidence;
  final bool isExpression;
  final String? notePt;
}

/// Resultado bruto de um motor de tradução para uma frase.
class TranslationResult {
  const TranslationResult({
    required this.text,
    required this.engineLabel,
    required this.mode,
    this.usedPivot = false,
    this.pivotNotePt,
  });

  final String text;
  final String engineLabel;
  final EngineMode mode;
  final bool usedPivot;
  final String? pivotNotePt;
}

/// Palavra/frase salva pelo usuário, com a frase de contexto.
class SavedItem {
  const SavedItem({
    required this.id,
    required this.sourceText,
    required this.targetText,
    required this.sourceLanguage,
    required this.targetLanguage,
    required this.contextSentence,
    required this.createdAt,
  });

  final String id;
  final String sourceText;
  final String targetText;
  final AppLanguage sourceLanguage;
  final AppLanguage targetLanguage;
  final String contextSentence;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'sourceText': sourceText,
    'targetText': targetText,
    'sourceLanguage': sourceLanguage.code,
    'targetLanguage': targetLanguage.code,
    'contextSentence': contextSentence,
    'createdAt': createdAt.toIso8601String(),
  };

  factory SavedItem.fromJson(Map<String, Object?> json) => SavedItem(
    id: json['id'] as String,
    sourceText: json['sourceText'] as String,
    targetText: json['targetText'] as String,
    sourceLanguage: AppLanguage.fromCode(json['sourceLanguage'] as String),
    targetLanguage: AppLanguage.fromCode(json['targetLanguage'] as String),
    contextSentence: json['contextSentence'] as String? ?? '',
    createdAt: DateTime.parse(json['createdAt'] as String),
  );
}

/// Entrada do histórico local de textos traduzidos.
class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.sourceText,
    required this.targetText,
    required this.sourceLanguage,
    required this.targetLanguage,
    required this.createdAt,
  });

  final String id;
  final String sourceText;
  final String targetText;
  final AppLanguage sourceLanguage;
  final AppLanguage targetLanguage;
  final DateTime createdAt;

  Map<String, Object?> toJson() => {
    'id': id,
    'sourceText': sourceText,
    'targetText': targetText,
    'sourceLanguage': sourceLanguage.code,
    'targetLanguage': targetLanguage.code,
    'createdAt': createdAt.toIso8601String(),
  };

  factory HistoryEntry.fromJson(Map<String, Object?> json) => HistoryEntry(
    id: json['id'] as String,
    sourceText: json['sourceText'] as String,
    targetText: json['targetText'] as String,
    sourceLanguage: AppLanguage.fromCode(json['sourceLanguage'] as String),
    targetLanguage: AppLanguage.fromCode(json['targetLanguage'] as String),
    createdAt: DateTime.parse(json['createdAt'] as String),
  );
}
