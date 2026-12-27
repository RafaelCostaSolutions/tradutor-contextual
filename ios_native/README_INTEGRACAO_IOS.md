# Integração iOS (Runner gerado pelo flutter create)

O repositório **não** versiona a pasta `ios/` inteira. Ela é gerada
pelo `flutter create` (local ou no GitHub Actions) e depois ajustada
por `scripts/apply_ios_integration.py`, que faz três coisas:

1. **Deployment target iOS 18.0** no `ios/Podfile` gerado
   (o iPhone XR do Rafael está no iOS 18.7.12; 18.0 é o mínimo que
   inclui o aparelho dele).
2. **Canal NLContextualEmbedding**: anexa
   `ios_native/ContextualEmbeddingChannel.swift` ao final do
   `ios/Runner/AppDelegate.swift` gerado e registra o canal no
   `didFinishLaunchingWithOptions`. Anexar ao AppDelegate evita editar
   o `project.pbxproj` na mão (arquivo novo exigiria entradas no
   projeto Xcode).
3. Confere se os padrões esperados existem; se o template do Flutter
   mudar, o script **falha alto** em vez de gerar um app quebrado em
   silêncio. Nesse caso, faça a integração manual abaixo.

## Integração manual (se o script falhar)

1. Gere a plataforma: `flutter create --platforms=ios --project-name tradutor_contextual --org br.local .`
   (faça backup de `lib/`, `pubspec.yaml` e `test/` antes e restaure depois).
2. No `ios/Podfile`, deixe a primeira linha como `platform :ios, '18.0'`
   e, no `post_install`, force
   `config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '18.0'`.
   Veja `ios_native/Podfile` como referência.
3. Abra `ios/Runner/AppDelegate.swift`, cole o conteúdo de
   `ios_native/ContextualEmbeddingChannel.swift` no final do arquivo
   (sem repetir os `import`) e, dentro de
   `application(_:didFinishLaunchingWithOptions:)`, depois do
   `super.application(...)`, registre o canal:

   ```swift
   let launched = super.application(application, didFinishLaunchingWithOptions: launchOptions)
   if let controller = window?.rootViewController as? FlutterViewController {
       ContextualEmbeddingChannel.register(messenger: controller.binaryMessenger)
   }
   return launched
   ```

4. Ative o Swift Package Manager se o plugin do ML Kit pedir:
   `flutter config --enable-swift-package-manager`
5. Compile sem assinatura (para sideload):
   `flutter build ios --release --no-codesign`
   e empacote `build/ios/iphoneos/Runner.app` em `Payload/` dentro de
   um `.ipa` (zip). O workflow `build-ios-unsigned.yml` já faz isso.

## Assinatura gratuita e AltStore

- Sem Apple Developer pago: a assinatura com Apple ID gratuito expira
  em **7 dias** (máx. 3 apps sideload por aparelho).
- Instale o **AltServer** no Windows e o **AltStore** no iPhone,
  instale o `.ipa` por ele e deixe iPhone e PC no mesmo Wi-Fi de vez
  em quando: a renovação é automática e os dados do app ficam.
- Ative o **Modo de Desenvolvedor** no iPhone
  (Ajustes → Privacidade e Segurança → Modo de Desenvolvedor) se o
  iOS pedir, e confie no certificado em
  Ajustes → Geral → VPN e Gerenciamento de Dispositivo.
