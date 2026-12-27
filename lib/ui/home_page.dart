import 'package:flutter/material.dart';

import '../core/languages.dart';
import '../core/models.dart';
import '../core/selection.dart';
import '../engines/engine_factory.dart';
import '../engines/translation_engine.dart';
import '../services/storage.dart';
import '../services/translator_service.dart';

/// Tela única e simples: Traduzir / Salvos / Histórico.
///
/// Fluxo: escolher idiomas, colar o texto, baixar pacotes uma vez,
/// traduzir, tocar numa palavra (tradução no contexto) ou tocar na
/// primeira e na última palavra de um trecho (tradução da frase).
class HomePage extends StatefulWidget {
  const HomePage({super.key, this.engines, this.store});

  /// Injetáveis para teste; no app real vêm da plataforma.
  final PlatformEngines? engines;
  final LocalStore? store;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final PlatformEngines _engines;
  late final TranslatorService _service;
  late final LocalStore _store;

  final TextEditingController _textController = TextEditingController();
  final SelectionController _selection = SelectionController();

  AppLanguage _source = AppLanguage.french;
  AppLanguage _target = AppLanguage.portuguese;

  int _tab = 0;
  bool _busy = false;
  String? _statusMessage;
  String? _progressMessage;

  /// Erro persistente na tela. SnackBar some em segundos e o usuário
  /// fica sem saber o que houve (relato real de 27/12/2026).
  String? _errorMessage;
  int _statusGeneration = 0;
  List<SentencePair> _sentences = const [];
  int? _selectedSentenceIndex;
  List<SavedItem> _saved = const [];
  List<HistoryEntry> _history = const [];

  @override
  void initState() {
    super.initState();
    _engines = widget.engines ?? createPlatformEngines();
    _service = TranslatorService(
      engine: _engines.translation,
      embeddings: _engines.embeddings,
    );
    _store = widget.store ?? JsonFileStore();
    _loadLocalData();
    _refreshStatus();
  }

  @override
  void dispose() {
    _textController.dispose();
    _engines.dispose();
    super.dispose();
  }

  Future<void> _loadLocalData() async {
    final saved = await _store.loadSaved();
    final history = await _store.loadHistory();
    if (!mounted) return;
    setState(() {
      _saved = saved;
      _history = history;
    });
  }

  Future<void> _refreshStatus() async {
    // Status nunca compete com download/tradução nem sobrescreve um
    // resultado mais novo com um antigo.
    if (_busy) return;
    final generation = ++_statusGeneration;
    final source = _source;
    final target = _target;
    try {
      final status = await _service.status(source, target);
      if (!mounted || generation != _statusGeneration || _busy) return;
      setState(() => _statusMessage = status.messagePt);
    } catch (_) {
      // Status é só informativo; erro de verdade aparece ao agir.
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _downloadModels() async {
    setState(() {
      _busy = true;
      _errorMessage = null;
      _progressMessage =
          'Preparando download dos pacotes… Na primeira vez pode '
          'demorar alguns minutos, com internet. Aguarde sem fechar '
          'o app.';
    });
    try {
      await _service.ensureModels(
        _source,
        _target,
        onProgress: (message) {
          if (mounted) setState(() => _progressMessage = message);
        },
      );
      if (mounted) {
        setState(
          () => _statusMessage =
              'Pacotes de ${_source.labelPt} e ${_target.labelPt} '
              'prontos neste computador. Traduz offline.',
        );
      }
    } on TranslationException catch (error) {
      if (mounted) setState(() => _errorMessage = error.messagePt);
    } catch (error) {
      if (mounted) {
        setState(
          () => _errorMessage =
              'Não consegui baixar os pacotes: $error. Confira a '
              'internet e tente de novo.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressMessage = null;
        });
        _refreshStatus();
      }
    }
  }

  Future<void> _translate() async {
    final text = _textController.text.trim();
    if (text.isEmpty) {
      _showMessage('Cole ou escreva um texto primeiro.');
      return;
    }
    setState(() {
      _busy = true;
      _errorMessage = null;
      _progressMessage = 'Traduzindo frase por frase…';
      _selection.clear();
      _selectedSentenceIndex = null;
    });
    try {
      final sentences = await _service.translateText(
        text,
        _source,
        _target,
        onProgress: (done, total) {
          if (mounted) {
            setState(
              () => _progressMessage = 'Traduzindo frase $done de $total…',
            );
          }
        },
        onStatusMessage: (message) {
          if (mounted) setState(() => _progressMessage = message);
        },
      );
      final entry = HistoryEntry(
        id: DateTime.now().microsecondsSinceEpoch.toString(),
        sourceText: text,
        targetText: sentences.map((s) => s.targetText).join(' '),
        sourceLanguage: _source,
        targetLanguage: _target,
        createdAt: DateTime.now(),
      );
      final history = [entry, ..._history];
      await _store.saveHistory(history);
      if (!mounted) return;
      setState(() {
        _sentences = sentences;
        _history = history;
      });
    } on TranslationException catch (error) {
      if (mounted) setState(() => _errorMessage = error.messagePt);
    } catch (error) {
      if (mounted) {
        setState(
          () => _errorMessage =
              'Não consegui traduzir: $error. Tente de novo; se '
              'continuar, feche e abra o app.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progressMessage = null;
        });
        _refreshStatus();
      }
    }
  }

  void _onTokenTap(int sentenceIndex, int tokenIndex) {
    setState(() {
      if (_selectedSentenceIndex != sentenceIndex) {
        _selection.clear();
        _selectedSentenceIndex = sentenceIndex;
      }
      _selection.tap(tokenIndex);
    });
  }

  Future<void> _saveSelection() async {
    final sentenceIndex = _selectedSentenceIndex;
    final range = _selection.range;
    if (sentenceIndex == null || range == null) return;
    final sentence = _sentences[sentenceIndex];
    final translation = sentence.translationForSelection(range);
    final item = SavedItem(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      sourceText: range.textFrom(sentence.sourceText, sentence.sourceTokens),
      targetText: translation.text,
      sourceLanguage: _source,
      targetLanguage: _target,
      contextSentence: sentence.sourceText,
      createdAt: DateTime.now(),
    );
    final saved = [item, ..._saved];
    await _store.saveSaved(saved);
    if (!mounted) return;
    setState(() => _saved = saved);
    _showMessage('Salvo. Veja na aba Salvos.');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Tradutor Contextual')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: switch (_tab) {
            1 => _buildSavedTab(),
            2 => _buildHistoryTab(),
            _ => _buildTranslateTab(),
          },
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (index) => setState(() => _tab = index),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.translate), label: 'Traduzir'),
          NavigationDestination(
            icon: Icon(Icons.bookmark_outline),
            label: 'Salvos',
          ),
          NavigationDestination(icon: Icon(Icons.history), label: 'Histórico'),
        ],
      ),
    );
  }

  Widget _buildTranslateTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _languagePickers(),
        const SizedBox(height: 12),
        TextField(
          controller: _textController,
          minLines: 4,
          maxLines: 10,
          decoration: const InputDecoration(
            labelText: 'Texto para traduzir',
            hintText: 'Cole aqui o texto no idioma de origem…',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy ? null : _translate,
              icon: const Icon(Icons.translate),
              label: const Text('Traduzir'),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : _downloadModels,
              icon: const Icon(Icons.download_for_offline_outlined),
              label: const Text('Baixar pacotes offline'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _source = AppLanguage.french;
                      _target = AppLanguage.portuguese;
                      _textController.text =
                          'Je me suis rendu compte que le système ne '
                          'fonctionnait pas.';
                    }),
              child: const Text('Exemplo'),
            ),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _textController.clear();
                      _sentences = const [];
                      _selection.clear();
                      _selectedSentenceIndex = null;
                    }),
              child: const Text('Limpar'),
            ),
          ],
        ),
        if (_busy) ...[
          const SizedBox(height: 16),
          const LinearProgressIndicator(),
          if (_progressMessage != null) ...[
            const SizedBox(height: 8),
            Text(_progressMessage!),
          ],
        ],
        if (_errorMessage != null) ...[
          const SizedBox(height: 16),
          Card(
            color: Theme.of(context).colorScheme.errorContainer,
            child: ListTile(
              leading: Icon(
                Icons.error_outline,
                color: Theme.of(context).colorScheme.onErrorContainer,
              ),
              title: Text(
                'Algo deu errado',
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                  fontWeight: FontWeight.bold,
                ),
              ),
              subtitle: Text(
                _errorMessage!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onErrorContainer,
                ),
              ),
              trailing: IconButton(
                tooltip: 'Fechar aviso',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _errorMessage = null),
              ),
            ),
          ),
        ],
        if (_statusMessage != null) ...[
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.offline_bolt_outlined),
              title: Text(_engines.translation.label),
              subtitle: Text(_statusMessage!),
            ),
          ),
        ],
        const SizedBox(height: 16),
        const Text(
          'Toque numa palavra para ver a tradução dela nesta frase. '
          'Para um trecho, toque na primeira e depois na última palavra.',
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < _sentences.length; i++)
          _sentenceCard(i, _sentences[i]),
        if (_selectedSentenceIndex != null && _selection.hasSelection)
          _selectionCard(),
      ],
    );
  }

  Widget _languagePickers() {
    return Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<AppLanguage>(
            value: _source,
            decoration: const InputDecoration(
              labelText: 'De',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final language in AppLanguage.values)
                DropdownMenuItem(
                  value: language,
                  child: Text(language.labelPt),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) {
                    if (value == null) return;
                    setState(() => _source = value);
                    _refreshStatus();
                  },
          ),
        ),
        IconButton(
          tooltip: 'Inverter idiomas',
          onPressed: _busy
              ? null
              : () {
                  setState(() {
                    final old = _source;
                    _source = _target;
                    _target = old;
                  });
                  _refreshStatus();
                },
          icon: const Icon(Icons.swap_horiz),
        ),
        Expanded(
          child: DropdownButtonFormField<AppLanguage>(
            value: _target,
            decoration: const InputDecoration(
              labelText: 'Para',
              border: OutlineInputBorder(),
            ),
            items: [
              for (final language in AppLanguage.values)
                DropdownMenuItem(
                  value: language,
                  child: Text(language.labelPt),
                ),
            ],
            onChanged: _busy
                ? null
                : (value) {
                    if (value == null) return;
                    setState(() => _target = value);
                    _refreshStatus();
                  },
          ),
        ),
      ],
    );
  }

  Widget _sentenceCard(int sentenceIndex, SentencePair sentence) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final token in sentence.sourceTokens)
                  if (token.isWord)
                    Semantics(
                      button: true,
                      label: 'Palavra ${token.text}',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => _onTokenTap(sentenceIndex, token.index),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: _isSelected(sentenceIndex, token.index)
                                ? theme.colorScheme.primary
                                : theme.colorScheme.surfaceContainerHighest,
                          ),
                          child: Text(
                            token.text,
                            style: TextStyle(
                              fontSize: 17,
                              color: _isSelected(sentenceIndex, token.index)
                                  ? theme.colorScheme.onPrimary
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(
                        token.text,
                        style: const TextStyle(fontSize: 17),
                      ),
                    ),
              ],
            ),
            const Divider(height: 24),
            Text(sentence.targetText, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Chip(
                  avatar: const Icon(Icons.offline_bolt, size: 16),
                  label: Text(sentence.mode.labelPt),
                ),
                Chip(
                  avatar: const Icon(Icons.hub_outlined, size: 16),
                  label: Text(sentence.alignmentMethod.labelPt),
                ),
                Chip(
                  avatar: const Icon(Icons.speed_outlined, size: 16),
                  label: Text(confidenceLabelPt(sentence.overallConfidence)),
                ),
              ],
            ),
            if (sentence.pivotNotePt != null) ...[
              const SizedBox(height: 8),
              Text(sentence.pivotNotePt!, style: theme.textTheme.bodySmall),
            ],
          ],
        ),
      ),
    );
  }

  bool _isSelected(int sentenceIndex, int tokenIndex) {
    return _selectedSentenceIndex == sentenceIndex &&
        (_selection.range?.contains(tokenIndex) ?? false);
  }

  Widget _selectionCard() {
    final sentence = _sentences[_selectedSentenceIndex!];
    final range = _selection.range!;
    final sourceText = range.textFrom(
      sentence.sourceText,
      sentence.sourceTokens,
    );
    final translation = sentence.translationForSelection(range);
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              range.isSingle ? 'Palavra no contexto' : 'Trecho no contexto',
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 4),
            Text(sourceText, style: theme.textTheme.titleMedium),
            Text(
              translation.text.isEmpty ? '—' : translation.text,
              style: theme.textTheme.headlineSmall,
            ),
            const SizedBox(height: 4),
            Text(confidenceLabelPt(translation.confidence)),
            if (translation.notePt != null) ...[
              const SizedBox(height: 4),
              Text(translation.notePt!),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                FilledButton.icon(
                  onPressed: _saveSelection,
                  icon: const Icon(Icons.bookmark_add_outlined),
                  label: const Text('Salvar'),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _selection.clear();
                    _selectedSentenceIndex = null;
                  }),
                  child: const Text('Limpar seleção'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSavedTab() {
    if (_saved.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Nada salvo ainda. Traduza um texto, toque numa palavra ou '
            'trecho e toque em Salvar.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _saved.length,
      itemBuilder: (context, index) {
        final item = _saved[index];
        return Card(
          child: ListTile(
            title: Text('${item.sourceText} → ${item.targetText}'),
            subtitle: Text(
              '${item.sourceLanguage.labelPt} → '
              '${item.targetLanguage.labelPt}\n'
              'Contexto: ${item.contextSentence}',
            ),
            isThreeLine: true,
            trailing: IconButton(
              tooltip: 'Apagar',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final saved = List<SavedItem>.of(_saved)..removeAt(index);
                await _store.saveSaved(saved);
                if (mounted) setState(() => _saved = saved);
              },
            ),
          ),
        );
      },
    );
  }

  Widget _buildHistoryTab() {
    if (_history.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Histórico vazio. Os textos traduzidos ficam guardados '
            'só neste aparelho/computador.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _history.length,
      itemBuilder: (context, index) {
        final entry = _history[index];
        return Card(
          child: ListTile(
            title: Text(
              entry.sourceText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              '${entry.sourceLanguage.labelPt} → '
              '${entry.targetLanguage.labelPt}\n${entry.targetText}',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
            isThreeLine: true,
            onTap: () => setState(() {
              _source = entry.sourceLanguage;
              _target = entry.targetLanguage;
              _textController.text = entry.sourceText;
              _tab = 0;
            }),
          ),
        );
      },
    );
  }
}
