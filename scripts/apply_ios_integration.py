#!/usr/bin/env python3
"""Aplica a integração iOS sobre o Runner gerado pelo `flutter create`.

1. Deployment target iOS 18.0 no projeto Xcode
   (ios/Runner.xcodeproj/project.pbxproj). Se um Podfile antigo
   existir, ele também é ajustado; o Flutter atual usa Swift
   Package Manager e não gera Podfile.
2. Anexa ios_native/ContextualEmbeddingChannel.swift ao
   ios/Runner/AppDelegate.swift e registra o canal no ciclo atual
   (FlutterImplicitEngineDelegate / UIScene), com fallback para o
   template antigo baseado em window/rootViewController.

Falha alto (exit != 0) se os padrões do template não forem encontrados,
para o workflow não gerar um .ipa silenciosamente sem o canal.
Idempotente: rodar duas vezes não duplica nada.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PODFILE = ROOT / "ios" / "Podfile"
XCODE_PROJECT = ROOT / "ios" / "Runner.xcodeproj" / "project.pbxproj"
APP_DELEGATE = ROOT / "ios" / "Runner" / "AppDelegate.swift"
CHANNEL_SWIFT = ROOT / "ios_native" / "ContextualEmbeddingChannel.swift"
MARKER = "// tradutor_contextual: canal NLContextualEmbedding"
DEPLOYMENT_TARGET = "18.0"


def fail(message: str) -> None:
    print(f"ERRO: {message}", file=sys.stderr)
    sys.exit(1)


def patch_xcode_project() -> None:
    if not XCODE_PROJECT.exists():
        fail(
            f"{XCODE_PROJECT} não existe. "
            "Rode flutter create --platforms=ios antes."
        )
    text = XCODE_PROJECT.read_text(encoding="utf-8")
    new_text, count = re.subn(
        r"(IPHONEOS_DEPLOYMENT_TARGET\s*=\s*)[0-9]+(?:\.[0-9]+)?(\s*;)",
        rf"\g<1>{DEPLOYMENT_TARGET}\g<2>",
        text,
    )
    if count == 0:
        fail(
            "Não encontrei IPHONEOS_DEPLOYMENT_TARGET no projeto Xcode; "
            "não vou gerar um app com deployment target desconhecido."
        )
    XCODE_PROJECT.write_text(new_text, encoding="utf-8")
    print(
        "Projeto Xcode: deployment target iOS "
        f"{DEPLOYMENT_TARGET} aplicado em {count} configuração(ões)."
    )


def patch_podfile_if_present() -> None:
    if not PODFILE.exists():
        print(
            "Podfile: ausente (Flutter atual usa Swift Package Manager); "
            "deployment target fica no projeto Xcode."
        )
        return
    text = PODFILE.read_text(encoding="utf-8")

    # platform :ios, 'XX.X' (com ou sem comentário inicial)
    new_text, count = re.subn(
        r"^#?\s*platform :ios, '[^']+'",
        f"platform :ios, '{DEPLOYMENT_TARGET}'",
        text,
        count=1,
        flags=re.MULTILINE,
    )
    if count == 0:
        new_text = f"platform :ios, '{DEPLOYMENT_TARGET}'\n" + text
    text = new_text

    # Força o deployment target dos pods no post_install, se houver.
    if "IPHONEOS_DEPLOYMENT_TARGET" not in text:
        hook = (
            "    target.build_configurations.each do |config|\n"
            "      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] "
            f"= '{DEPLOYMENT_TARGET}'\n"
            "    end\n"
        )
        anchor = "flutter_additional_ios_build_settings(target)"
        if anchor in text:
            text = text.replace(anchor, anchor + "\n" + hook.rstrip("\n"), 1)
        else:
            print(
                "AVISO: post_install padrão não encontrado no Podfile; "
                "confira o deployment target dos pods manualmente.",
                file=sys.stderr,
            )
    else:
        text = re.sub(
            r"(IPHONEOS_DEPLOYMENT_TARGET'\] = ')[^']+(')",
            rf"\g<1>{DEPLOYMENT_TARGET}\g<2>",
            text,
        )
    PODFILE.write_text(text, encoding="utf-8")
    print(f"Podfile: deployment target iOS {DEPLOYMENT_TARGET} aplicado.")


def register_channel(text: str) -> str:
    """Registra o canal no AppDelegate, template novo ou antigo."""
    # Template atual (UIScene): a engine implícita só existe neste
    # callback; window pode ser nil em didFinishLaunching. O messenger
    # correto é o do applicationRegistrar da engine recém-criada.
    implicit_pattern = re.compile(
        r"(?P<indent>[ \t]*)GeneratedPluginRegistrant\.register\("
        r"with:\s*engineBridge\.pluginRegistry\)"
    )
    match = implicit_pattern.search(text)
    if match:
        indent = match.group("indent")
        registration = (
            f"{indent}ContextualEmbeddingChannel.register(\n"
            f"{indent}  messenger: "
            "engineBridge.applicationRegistrar.messenger())"
        )
        return (
            text[: match.end()]
            + "\n"
            + registration
            + text[match.end() :]
        )

    # Template antigo: registra depois do super.application(...),
    # usando o FlutterViewController da janela.
    register_code = (
        "    let launched = super.application(application, "
        "didFinishLaunchingWithOptions: launchOptions)\n"
        "    if let controller = window?.rootViewController "
        "as? FlutterViewController {\n"
        "      ContextualEmbeddingChannel.register("
        "messenger: controller.binaryMessenger)\n"
        "    }\n"
        "    return launched"
    )
    pattern = re.compile(
        r"return super\.application\(application, "
        r"didFinishLaunchingWithOptions: launchOptions\)"
    )
    if pattern.search(text):
        return pattern.sub(register_code, text, count=1)

    fail(
        "Não encontrei nem o registro de plugins da engine implícita "
        "nem o retorno padrão do AppDelegate gerado. "
        "Faça a integração manual (ios_native/README_INTEGRACAO_IOS.md)."
    )
    raise AssertionError("unreachable")


def patch_app_delegate() -> None:
    if not APP_DELEGATE.exists():
        fail(
            f"{APP_DELEGATE} não existe. "
            "Rode flutter create --platforms=ios antes."
        )
    if not CHANNEL_SWIFT.exists():
        fail(f"{CHANNEL_SWIFT} não existe.")

    text = APP_DELEGATE.read_text(encoding="utf-8")
    if MARKER in text:
        print("AppDelegate: canal já integrado, nada a fazer.")
        return

    # Garante os imports necessários no topo.
    for import_line in ("import Flutter", "import UIKit", "import NaturalLanguage"):
        if import_line not in text:
            text = import_line + "\n" + text

    text = register_channel(text)

    # Anexa o código do canal (sem repetir imports).
    channel_code = CHANNEL_SWIFT.read_text(encoding="utf-8")
    channel_lines = [
        line
        for line in channel_code.splitlines()
        if not line.startswith("import ")
    ]
    text = (
        text.rstrip()
        + "\n\n"
        + MARKER
        + "\n"
        + "\n".join(channel_lines).strip()
        + "\n"
    )
    APP_DELEGATE.write_text(text, encoding="utf-8")
    print("AppDelegate: canal NLContextualEmbedding integrado.")


def main() -> None:
    patch_xcode_project()
    patch_podfile_if_present()
    patch_app_delegate()
    print("Integração iOS concluída.")


if __name__ == "__main__":
    main()
