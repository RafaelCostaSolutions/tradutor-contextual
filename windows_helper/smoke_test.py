#!/usr/bin/env python3
"""Smoke test do helper do Windows (protocolo JSON por linha).

Uso:
    python smoke_test.py CAMINHO_DO_HELPER [PASTA_DE_MODELOS]

Exercita de verdade: ping, status, ensureModels (fr→pt, com pivô
pelo inglês), translate, ensureEmbeddings e embeddings. Na primeira
vez baixa os modelos (~70 MB Bergamot + ~123 MB embeddings, com
internet); depois usa o cache da pasta informada.

Roda no GitHub Actions (Windows) após o publish e também localmente
no Linux/macOS com o helper compilado para a plataforma.
Sai com código != 0 se qualquer verificação falhar.
"""
import json
import subprocess
import sys
import tempfile
from pathlib import Path

# Console do Windows pode estar em cp1252; força UTF-8 para as setas/acentos.
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")


class Helper:
    def __init__(self, executable: str, work_dir: Path) -> None:
        self.process = subprocess.Popen(
            [executable,
             "--models-dir", str(work_dir / "bergamot"),
             "--embeddings-dir", str(work_dir / "embeddings")],
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            text=True,
            encoding="utf-8",
        )
        self.next_id = 1

    def call(self, method: str, params: dict) -> dict:
        request = {"id": self.next_id, "method": method, "params": params}
        self.next_id += 1
        assert self.process.stdin and self.process.stdout
        self.process.stdin.write(json.dumps(request, ensure_ascii=False) + "\n")
        self.process.stdin.flush()
        line = self.process.stdout.readline()
        if not line:
            raise AssertionError(f"helper fechou sem responder a {method}")
        response = json.loads(line)
        assert response["id"] == request["id"], response
        if not response.get("ok"):
            raise AssertionError(f"{method} falhou: {response.get('error')}")
        return response["result"]

    def close(self) -> None:
        if self.process.stdin:
            self.process.stdin.close()
        self.process.wait(timeout=30)


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    executable = sys.argv[1]
    work_dir = (Path(sys.argv[2]) if len(sys.argv) > 2
                else Path(tempfile.mkdtemp(prefix="tradutor-smoke-")))
    work_dir.mkdir(parents=True, exist_ok=True)
    print(f"helper: {executable}\nmodelos: {work_dir}")

    helper = Helper(executable, work_dir)
    try:
        ping = helper.call("ping", {})
        assert ping["pong"] is True, ping
        print(f"ping ok (helper {ping['helperVersion']})")

        status = helper.call("status", {"source": "fr", "target": "pt"})
        assert status["available"] is True, status
        print(f"status ok: {status['messagePt']}")

        ensured = helper.call("ensureModels", {"source": "fr", "target": "pt"})
        assert ensured["ready"] is True, ensured
        print(f"ensureModels ok (baixou: {ensured['downloaded']})")

        status = helper.call("status", {"source": "fr", "target": "pt"})
        assert status["modelsReady"] is True, status

        sentence = "Je me suis rendu compte que le système ne fonctionnait pas."
        translated = helper.call("translate", {
            "text": sentence, "source": "fr", "target": "pt"})
        assert translated["usedPivot"] is True, translated
        assert "sistema" in translated["text"].lower(), translated
        print(f"translate fr→pt (pivô): {translated['text']}")

        direct = helper.call("translate", {
            "text": "Hello world.", "source": "en", "target": "pt"})
        assert direct["usedPivot"] is False, direct
        assert direct["text"].strip(), direct
        print(f"translate en→pt (direto): {direct['text']}")

        embeddings_ready = helper.call("ensureEmbeddings", {"language": "fr"})
        assert embeddings_ready["ready"] is True, embeddings_ready
        print("ensureEmbeddings ok")

        embedded = helper.call("embeddings", {
            "text": sentence, "language": "fr"})
        assert embedded["dimension"] == 384, embedded["dimension"]
        tokens = embedded["tokens"]
        assert tokens, "embeddings sem tokens"
        for token in tokens:
            assert 0 <= token["start"] < token["end"] <= len(sentence), token
            assert len(token["vector"]) == 384
        pieces = [sentence[t["start"]:t["end"]] for t in tokens]
        print(f"embeddings ok: {len(tokens)} subpalavras, offsets {pieces}")
    finally:
        helper.close()
    print("SMOKE TEST OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
