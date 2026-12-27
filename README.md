# Tradutor Contextual

Aplicativo pessoal, simples e **totalmente gratuito** para traduzir
textos clicando nas palavras — com a tradução **no contexto da frase**,
não palavra isolada.

- **Celular:** iPhone XR, iOS 18.7.12 (mínimo iOS 18.0).
- **Computador:** Windows 11.
- **Uso só seu:** sem loja, sem venda, sem conta, sem servidor.
- **Custo zero:** sem Apple Developer pago, sem API paga. Internet só
  para baixar pacotes/modelos na primeira vez, compilar no GitHub
  Actions e renovar a assinatura gratuita do iPhone a cada 7 dias.

## Como usa

1. Escolha o idioma de origem e o de destino (11 idiomas: espanhol,
   italiano, francês, português do Brasil, inglês americano,
   neerlandês, alemão, dinamarquês, sueco, finlandês e norueguês
   bokmål — qualquer um como origem ou destino).
2. Na primeira vez, toque em **Baixar pacotes offline** com Wi-Fi.
   Depois disso, traduz **offline**.
3. Cole o texto e toque em **Traduzir**. A tradução é frase por frase.
4. **Toque numa palavra** para ver a tradução dela naquela frase.
   Exemplo: em *“je me suis rendu compte”*, tocar em **rendu** mostra
   o sentido do conjunto (“percebi”), não “devolvido”.
5. Para um trecho, **toque na primeira e depois na última palavra**:
   aparece a tradução do trecho no contexto.
6. Toque em **Salvar** para guardar palavra/frase com o contexto.
   Histórico e salvos ficam só no aparelho/computador.

A tela sempre mostra o modo (offline), o método de alinhamento e a
**confiança** estimada. Tradução e alinhamento são probabilísticos:
não existe “erro zero”, e o app não finge que existe. Expressões
conhecidas são tratadas como unidade; a lista inicial é pequena e
fica em `lib/core/expressions.dart` (dá para ampliar).

## O que já funciona / o que falta

### iPhone (caminho principal, real)

- Interface completa, seleção por palavra/trecho, salvos e histórico.
- Tradução offline com **ML Kit on-device** (cobre os 11 idiomas,
  ~30 MB por pacote de idioma, download único).
- Alinhamento contextual com **NLContextualEmbedding** da Apple
  (modelo latino cobre os 11 idiomas; asset do sistema <100 MB,
  download único). Se o asset não estiver disponível, cai para
  estimativa posicional **rotulada** na tela.
- Pensado para o XR (3 GB de RAM): frase por frase, um par de
  idiomas carregado por vez.

### Windows (helper real, compilado no GitHub Actions)

- Mesma interface, histórico e salvos.
- Tradução offline com **Bergamot** (Firefox Translations, gratuito,
  modelos en↔cada idioma ~17–36 MB/direção; pares sem inglês passam
  pelo inglês como pivô, com aviso na tela), via helper .NET
  (`bergamot_helper.exe`, BergamotTranslatorSharp) empacotado no zip.
- Alinhamento contextual com **embeddings ONNX multilíngues**
  (paraphrase-multilingual-MiniLM-L12-v2 int8, ~118 MB, download
  único). Sem baixar, cai para estimativa posicional rotulada.
- O workflow compila o helper e roda um smoke test de verdade
  (download de modelos + tradução + embeddings) antes de gerar o
  zip — ver `windows_helper/README.md`.

### Ainda não tem

- Sincronização entre iPhone e Windows (histórico/salvos são locais
  em cada aparelho por enquanto).
- Pronúncia/áudio, importar PDF, flashcards.
- Lista grande de expressões (só uma semente inicial).

## Como compilar (grátis, GitHub Actions)

Você não precisa de Mac nem de pagar nada. Repositório público =
Actions gratuito sem cota.

1. Suba esta pasta para o seu repositório público no GitHub.
2. **Windows:** o workflow *Build Windows (grátis)* dispara sozinho
   em push na main (quando o código muda) — ou rode manualmente na
   aba Actions. Baixe o artefato `tradutor-contextual-windows.zip`.
3. **iPhone:** rode o workflow *Build iOS sem assinatura (grátis,
   sideload)* e baixe `tradutor-contextual-ios-unsigned.ipa`.

Os workflows geram as pastas `windows/` e `ios/` com
`flutter create` sem apagar o código do app, rodam
`flutter analyze` + `flutter test` e compilam em release.

Para compilar localmente (opcional): instale o Flutter stable,
rode `flutter create --platforms=windows,ios --project-name
tradutor_contextual --org br.local .` com backup de `lib/`,
`pubspec.yaml` e `test/` (restaure depois), depois
`python3 scripts/apply_ios_integration.py` para o iOS e
`flutter build windows --release` no Windows. Compilar iOS exige
Mac/Xcode — por isso o caminho normal é o GitHub Actions.

## Como instalar

### Windows 11

1. Baixe e descompacte o zip do workflow.
2. Rode `tradutor_contextual.exe` de dentro da pasta descompactada
   (mantenha os arquivos juntos, incluindo `windows_helper/`).
3. Se o SmartScreen avisar que o app não é assinado, é esperado
   (app pessoal, sem certificado pago): **Mais informações →
   Executar assim mesmo**.
4. Abra o app com internet e toque em **Baixar pacotes offline**
   para o par que for usar (modelos Bergamot ~17–36 MB por direção
   + embeddings ~123 MB uma vez). Depois, traduz offline.

### iPhone XR (AltStore, assinatura gratuita)

1. No Windows, instale o **AltServer** (altstore.io) e o iTunes/iCloud
   do site da Apple (não os da Microsoft Store).
2. Conecte o iPhone por cabo, confie no computador e instale o
   **AltStore** pelo AltServer com seu Apple ID gratuito.
3. No iPhone, confie no certificado em **Ajustes → Geral → VPN e
   Gerenciamento de Dispositivo** e ative o **Modo de Desenvolvedor**
   em **Ajustes → Privacidade e Segurança**, se o iOS pedir.
4. Abra o AltStore, toque em **+** e escolha o
   `tradutor-contextual-ios-unsigned.ipa` baixado.
5. **Renovação de 7 dias:** a assinatura gratuita expira em 7 dias
   (máx. 3 apps sideload). Deixe iPhone e PC no mesmo Wi-Fi com o
   AltServer rodando de vez em quando: o AltStore renova sozinho e
   seus dados ficam. Se expirar, é só renovar/reinstalar pelo
   AltStore — nada é apagado.
6. Abra o app com Wi-Fi e toque em **Baixar pacotes offline** para o
   par que for usar (~30 MB por idioma; os 11 dão ~330 MB, tranquilo
   nos 256 GB). Depois, funciona offline.

## Estrutura do projeto

```
lib/
  core/        idiomas, modelos, tokenização, seleção, alinhamento (DP),
               expressões — Dart puro, testável sem Flutter
  engines/     ML Kit (iOS), helper Bergamot (Windows), fábrica por plataforma
  alignment/   embeddings (NLContextualEmbedding / ONNX) e similaridade
  services/    orquestração frase a frase + persistência JSON local
  ui/          tela única: Traduzir / Salvos / Histórico
ios_native/    canal Swift NLContextualEmbedding (iOS 18.0, SwiftPM)
windows_helper/ helper .NET (Bergamot + ONNX), protocolo e smoke test
scripts/       integração iOS sobre o Runner gerado
.github/workflows/  build Windows e build iOS sem assinatura (grátis)
test/          testes unitários (flutter test)
tool/          testes do núcleo em Dart puro (sem Flutter)
```

## Testes

```bash
flutter test                      # suíte completa
dart run tool/run_core_tests.dart # só o núcleo, sem Flutter
```

## Licenças dos componentes gratuitos

Flutter (BSD), ML Kit (termos do Google, uso no aparelho),
Bergamot, BergamotTranslatorSharp e modelos Firefox Translations
(MPL-2.0), paraphrase-multilingual-MiniLM-L12-v2 (Apache-2.0),
onnxruntime (MIT) e .NET (MIT). Nenhum custo de uso; não versione
arquivos de modelo no Git (são grandes e têm licença própria).
