#!/usr/bin/env python3
"""Aplica a integração iOS sobre o Runner gerado pelo `flutter create`.

1. Deployment target iOS 18.0 no ios/Podfile.
2. Anexa ios_native/ContextualEmbeddingChannel.swift ao
   ios/Runner/AppDelegate.swift e registra o canal.

Falha alto (exit != 0) se os padrões do template não forem encontrados,
para o workflow não gerar um .ipa silenciosamente sem o canal.
Idempotente: rodar duas vezes não duplica nada.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PODFILE = ROOT / "ios" / "Podfile"
APP_DELEGATE = ROOT / "ios" / "Runner" / "AppDelegate.swift"
CHANNEL_SWIFT = ROOT / "ios_native" / "ContextualEmbeddingChannel.swift"
MARKER = "// tradutor_contextual: canal NLContextualEmbedding"


def fail(message: str) -> None:
    print(f"ERRO: {message}", file=sys.stderr)
    sys.exit(1)


def patch_podfile() -> None:
    if not PODFILE.exists():
        fail(f"{PODFILE} não existe. Rode flutter create --platforms=ios antes.")
    text = PODFILE.read_text(encoding="utf-8")

    # platform :ios, 'XX.X' (com ou sem comentário inicial)
    new_text, count = re.subn(
        r"^#?\s*platform :ios, '[^']+'",
        "platform :ios, '18.0'",
        text,
        count=1,
        flags=re.MULTILINE,
    )
    if count == 0:
        new_text = "platform :ios, '18.0'\n" + text
    text = new_text

    # Força o deployment target dos pods no post_install, se houver.
    if "IPHONEOS_DEPLOYMENT_TARGET" not in text:
        hook = (
            "    target.build_configurations.each do |config|\n"
            "      config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '18.0'\n"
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
            r"\g<1>18.0\g<2>",
            text,
        )
    PODFILE.write_text(text, encoding="utf-8")
    print("Podfile: deployment target iOS 18.0 aplicado.")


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

    # Registra o canal depois do super.application(...).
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
    if not pattern.search(text):
        fail(
            "Não encontrei o retorno padrão do AppDelegate gerado. "
            "Faça a integração manual (ios_native/README_INTEGRACAO_IOS.md)."
        )
    text = pattern.sub(register_code, text, count=1)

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
    patch_podfile()
    patch_app_delegate()
    print("Integração iOS concluída.")


if __name__ == "__main__":
    main()
