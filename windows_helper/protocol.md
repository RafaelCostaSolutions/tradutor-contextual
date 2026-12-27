# Protocolo do helper do Windows

O app Flutter conversa com um processo local separado (o *helper*) por
**JSON por linha** no stdin/stdout. Um pedido por linha, uma resposta
por linha, na mesma ordem dos `id`s.

## Pedido

```json
{"id": 1, "method": "translate", "params": {"text": "Bonjour le monde.", "source": "fr", "target": "pt"}}
```

## Resposta de sucesso

```json
{"id": 1, "ok": true, "result": {"text": "Olá mundo.", "usedPivot": true}}
```

## Resposta de erro

```json
{"id": 1, "ok": false, "error": {"code": "ENGINE_NOT_INSTALLED", "messagePt": "Motor Bergamot ainda não compilado/empacotado."}}
```

`messagePt` é mostrado direto na tela, em português simples.

## Métodos

| Método | Params | Result |
| --- | --- | --- |
| `ping` | `{}` | `{"pong": true, "helperVersion": "..."}` |
| `status` | `{"source": "fr", "target": "pt"}` | `{"available": bool, "modelsReady": bool, "embeddingsReady": bool, "messagePt": "..."}` |
| `ensureModels` | `{"source": "fr", "target": "pt"}` | `{"ready": true, "downloaded": ["fr-en", "en-pt"]}` |
| `translate` | `{"text": "...", "source": "fr", "target": "pt"}` | `{"text": "...", "usedPivot": bool}` |
| `ensureEmbeddings` | `{"language": "fr"}` | `{"ready": bool}` |
| `embeddings` | `{"text": "...", "language": "fr"}` | `{"dimension": 384, "tokens": [{"start": 0, "end": 7, "vector": [0.01, ...]}]}` |

- Códigos de idioma: `es it fr pt en nl de da sv fi nb`
  (norueguês bokmål é `nb` no Bergamot).
- `start`/`end` dos embeddings são offsets UTF-16 no texto, iguais aos
  índices de `String` no Dart.
- `translate` recebe **uma frase por vez** (o app divide o texto).

## Modelos Bergamot

- Direções existentes: `en↔cada idioma` (ex.: `fr-en`, `en-pt`,
  `nb-en`, `en-da`). Par sem inglês usa **pivô pelo inglês**
  (`fr→en→pt`) e responde `usedPivot: true`; a interface avisa.
- Registro oficial da Mozilla:
  `https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/db/models.json`
  (campo `baseUrl` + `models[direção]` com arquivos `model`, `lex`,
  `vocab`/`srcvocab`/`trgvocab`, tamanhos e hashes).
- Pasta local sugerida:
  `%LOCALAPPDATA%\TradutorContextual\models\bergamot\<direção>\`
  com os arquivos descompactados (`.bin`, `.spm`).
- Cada direção tem ~35 MB. Baixar as 20 direções (en↔10 idiomas)
  dá ~700 MB — tranquilo no desktop; baixar só o necessário também vale.
- Licença dos modelos e do Bergamot: MPL-2.0 (gratuito).

## Embeddings (alinhamento)

- **paraphrase-multilingual-MiniLM-L12-v2** em ONNX int8 (~118 MB,
  Apache-2.0, cobre os 11 idiomas), rodando no helper com
  onnxruntime + tokenizer SentencePiece do modelo. Download único
  (~123 MB com o tokenizer) de revisões fixadas do Hugging Face,
  com SHA-256 conferido; cache em
  `%LOCALAPPDATA%\TradutorContextual\models\embeddings\`.
- O helper devolve vetores (384 dimensões) por subpalavra com
  offsets UTF-16, sem os tokens especiais `<s>`/`</s>`; o Dart junta
  por palavra (média) e alinha por similaridade do cosseno +
  programação dinâmica, igual ao iOS.
- Se o modelo ainda não foi baixado, `embeddings` responde erro
  `EMBEDDINGS_NOT_INSTALLED` e o app usa a estimativa posicional
  rotulada. Nada de fingir alinhamento contextual sem modelo.
