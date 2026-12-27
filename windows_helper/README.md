# Helper do Windows (Bergamot + embeddings) — real, compilado no Actions

O helper é um executável .NET 8 (`bergamot_helper.exe`) que o app
Flutter chama como processo local, falando JSON por linha
(`protocol.md`). Ele traduz offline com Bergamot (Firefox
Translations) e gera embeddings contextuais ONNX para o alinhamento
palavra a palavra. Sem custo: compila no GitHub Actions (repositório
público) e os modelos são gratuitos, baixados uma vez.

## Como é compilado e empacotado

O workflow `.github/workflows/build-windows.yml` (dispara em push na
main e manualmente) faz, no runner Windows gratuito:

1. `dotnet publish` do projeto `BergamotHelper/` — win-x64,
   self-contained (não precisa instalar .NET no seu PC). O pacote
   NuGet **BergamotTranslatorSharp** (MPL-2.0) já traz a DLL nativa
   `bergamot.dll`; **Microsoft.ML.OnnxRuntime** traz o
   `onnxruntime.dll`. A pasta publicada tem ~135 MB.
2. **Smoke test de verdade** (`smoke_test.py`): ping, status,
   download dos modelos fr→pt, tradução com pivô pelo inglês,
   tradução direta en→pt, download dos embeddings e vetores com
   offsets. Se falhar, o build para e nenhum zip é publicado.
3. Build do app Flutter e zip com o helper em `windows_helper/`
   ao lado do executável do app.

## O que ele faz

- **Tradução Bergamot**: modelos en↔cada um dos 11 idiomas
  (es/it/fr/pt/nl/de/da/sv/fi/nb), do registro oficial da Mozilla,
  ~17–36 MB por direção. Par sem inglês usa **pivô pelo inglês**
  (ex.: fr→en→pt) e responde `usedPivot: true`; a tela avisa.
  Download com verificação de SHA-256/tamanho quando o registro
  informa; depois é offline.
- **Embeddings**: paraphrase-multilingual-MiniLM-L12-v2 em ONNX
  int8 (~118 MB, Apache-2.0, cobre os 11 idiomas) + tokenizer
  SentencePiece, de revisões fixadas do Hugging Face, com SHA-256
  conferido no download. Devolve vetor de 384 dimensões por
  subpalavra, com offsets UTF-16 — é isso que permite alinhar
  “rendu compte” com “percebi” pelo sentido no contexto.
- Cache local em `%LOCALAPPDATA%\TradutorContextual\models\`
  (`bergamot\<direção>\` e `embeddings\...`). Baixar os 20 sentidos
  Bergamot dá ~600 MB; só o par em uso também vale. Os embeddings
  são um download único de ~123 MB para todos os idiomas.

## Arquivos

- `BergamotHelper/` — código C# do helper (Program/Helper/
  BergamotModels/Embeddings + .csproj com versões fixadas).
- `protocol.md` — contrato JSON por linha com o app.
- `smoke_test.py` — teste de ponta a ponta usado no workflow
  (também roda no Linux/macOS com o helper compilado p/ a plataforma).
- `bergamot_helper.py` — referência antiga em Python (protocolo +
  download de modelos). **Não é o helper real**; ficou só para
  desenvolvimento/diagnóstico. O app prefere o `.exe` quando existe.

## Limites honestos

- Tradução e alinhamento são probabilísticos: não existe erro zero.
  O pivô pelo inglês pode perder nuance (a tela mostra o aviso).
- A primeira vez de cada par precisa de internet para baixar os
  modelos; depois, offline.
- O zip não é assinado (sem certificado pago): o SmartScreen pode
  avisar na primeira abertura — **Mais informações → Executar assim
  mesmo**. Mantenha a pasta `windows_helper/` junto do app.
