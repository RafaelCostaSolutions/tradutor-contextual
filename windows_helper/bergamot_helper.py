#!/usr/bin/env python3
"""Helper de REFERÊNCIA em Python — não é o helper real do Windows.

O helper real é o bergamot_helper.exe (.NET, pasta BergamotHelper/),
compilado no GitHub Actions com BergamotTranslatorSharp + ONNX
Runtime: traduz de verdade e gera embeddings. Este arquivo ficou só
para desenvolvimento/diagnóstico do protocolo e do download de
modelos (ensureModels baixa do registro oficial da Mozilla, com
verificação de SHA-256 quando o registro informa).

Aqui, translate/embeddings respondem erro honesto (não traduz).
Sem dependências além da biblioteca padrão do Python 3.10+.
Uso: python bergamot_helper.py [--models-dir PASTA]
"""
import argparse
import gzip
import hashlib
import json
import os
import shutil
import sys
import urllib.request
from pathlib import Path

REGISTRY_URL = (
    "https://storage.googleapis.com/"
    "moz-fx-translations-data--303e-prod-translations-data/db/models.json"
)
LANGUAGES = ["es", "it", "fr", "pt", "en", "nl", "de", "da", "sv", "fi", "nb"]
HELPER_VERSION = "0.1.0-referencia-python"


def default_models_dir() -> Path:
    local_app_data = os.environ.get("LOCALAPPDATA")
    if local_app_data:
        return Path(local_app_data) / "TradutorContextual" / "models" / "bergamot"
    return Path.home() / ".tradutor_contextual" / "models" / "bergamot"


class Helper:
    def __init__(self, models_dir: Path) -> None:
        self.models_dir = models_dir

    # ---------- utilidades ----------
    def directions_for(self, source: str, target: str) -> list[str]:
        """Direções Bergamot necessárias (pivô pelo inglês se preciso)."""
        if source == target:
            return []
        if source == "en" or target == "en":
            return [f"{source}-{target}"]
        return [f"{source}-en", f"en-{target}"]

    def direction_ready(self, direction: str) -> bool:
        folder = self.models_dir / direction
        if not folder.is_dir():
            return False
        names = [p.name for p in folder.iterdir() if p.is_file()]
        has_model = any(n.startswith("model") for n in names)
        has_vocab = any("vocab" in n for n in names)
        return has_model and has_vocab

    def bergamot_binary(self) -> Path | None:
        """Binário nativo do Bergamot, quando for empacotado (futuro)."""
        candidates = [
            Path(__file__).parent / "bergamot.exe",
            Path(__file__).parent / "bergamot-translator.exe",
        ]
        env = os.environ.get("BERGAMOT_BIN")
        if env:
            candidates.insert(0, Path(env))
        for candidate in candidates:
            if candidate.exists():
                return candidate
        found = shutil.which("bergamot")
        return Path(found) if found else None

    # ---------- métodos do protocolo ----------
    def ping(self, _params: dict) -> dict:
        return {"pong": True, "helperVersion": HELPER_VERSION}

    def status(self, params: dict) -> dict:
        source = params.get("source", "")
        target = params.get("target", "")
        directions = self.directions_for(source, target)
        ready = all(self.direction_ready(d) for d in directions)
        binary = self.bergamot_binary()
        if binary is None:
            message = (
                "Este é o helper de referência em Python (só protocolo e "
                "download de modelos). O helper real é o "
                "bergamot_helper.exe do zip do app. "
                "Ver windows_helper/README.md."
            )
            return {"available": False, "modelsReady": ready,
                    "messagePt": message}
        message = (
            "Modelos prontos. Traduz offline."
            if ready
            else "Falta baixar modelo(s) deste par (uma vez, com internet)."
        )
        return {"available": True, "modelsReady": ready,
                "messagePt": message}

    def ensure_models(self, params: dict) -> dict:
        source = params.get("source", "")
        target = params.get("target", "")
        downloaded = []
        for direction in self.directions_for(source, target):
            if self.direction_ready(direction):
                continue
            self._download_direction(direction)
            downloaded.append(direction)
        return {"ready": True, "downloaded": downloaded}

    def translate(self, _params: dict) -> dict:
        # Referência em Python: não traduz (o .exe real traduz).
        raise HelperError(
            "ENGINE_NOT_INSTALLED",
            "Este helper de referência em Python não traduz. Use o "
            "bergamot_helper.exe do zip do app (Bergamot real). "
            "Ver windows_helper/README.md.",
        )

    def ensure_embeddings(self, _params: dict) -> dict:
        return {"ready": False}

    def embeddings(self, _params: dict) -> dict:
        raise HelperError(
            "EMBEDDINGS_NOT_INSTALLED",
            "Helper de referência em Python sem embeddings. O "
            "bergamot_helper.exe real gera os vetores ONNX.",
        )

    # ---------- download de modelos ----------
    def _download_direction(self, direction: str) -> None:
        registry = self._fetch_json(REGISTRY_URL)
        base_url = registry.get("baseUrl", "").rstrip("/")
        models = registry.get("models", {})
        candidates = models.get(direction)
        if not candidates:
            raise HelperError(
                "MODEL_NOT_FOUND",
                f"O registro da Mozilla não tem modelo para {direction}.",
            )
        # Prefere candidato Release; senão o primeiro.
        chosen = next(
            (c for c in candidates
             if str(c.get("releaseStatus", c.get("status", ""))).lower()
             == "release"),
            candidates[0],
        )
        files = chosen.get("files", {})
        if isinstance(files, dict):
            file_entries = list(files.values())
        else:
            file_entries = list(files)
        if not file_entries:
            raise HelperError(
                "MODEL_NOT_FOUND",
                f"Registro sem arquivos para {direction} "
                "(formato mudou? confira protocol.md).",
            )
        folder = self.models_dir / direction
        folder.mkdir(parents=True, exist_ok=True)
        for entry in file_entries:
            self._download_file(base_url, entry, folder)

    def _download_file(self, base_url: str, entry: dict, folder: Path) -> None:
        name = entry.get("name") or entry.get("path") or ""
        url = entry.get("url") or entry.get("attachment") or ""
        if not url and entry.get("path"):
            # Formato atual do registro: path relativo ao baseUrl.
            url = f"{base_url}/{str(entry['path']).lstrip('/')}"
        if url and not url.startswith("http"):
            url = f"{base_url}/{url.lstrip('/')}"
        if not url:
            raise HelperError(
                "MODEL_NOT_FOUND",
                "Arquivo do modelo sem URL no registro da Mozilla.",
            )
        file_name = Path(name or url.split("/")[-1]).name
        destination = folder / file_name
        request = urllib.request.Request(
            url, headers={"User-Agent": "TradutorContextual/0.1"}
        )
        with urllib.request.urlopen(request) as response:
            data = response.read()
        # Arquivos do registro costumam vir gzipados (.gz).
        if file_name.endswith(".gz"):
            data = gzip.decompress(data)
            destination = folder / file_name[:-3]
        expected_hash = (
            entry.get("uncompressedHash")
            or entry.get("hash")
            or entry.get("sha256")
        )
        if expected_hash:
            actual = hashlib.sha256(data).hexdigest()
            if actual.lower() != str(expected_hash).lower():
                raise HelperError(
                    "HASH_MISMATCH",
                    f"Hash não confere em {destination.name}; "
                    "download descartado. Tente de novo.",
                )
        destination.write_bytes(data)

    @staticmethod
    def _fetch_json(url: str) -> dict:
        request = urllib.request.Request(
            url, headers={"User-Agent": "TradutorContextual/0.1"}
        )
        with urllib.request.urlopen(request) as response:
            return json.loads(response.read().decode("utf-8"))

    # ---------- loop principal ----------
    def handle(self, request: dict) -> dict:
        request_id = request.get("id")
        method = request.get("method", "")
        params = request.get("params") or {}
        handlers = {
            "ping": self.ping,
            "status": self.status,
            "ensureModels": self.ensure_models,
            "translate": self.translate,
            "ensureEmbeddings": self.ensure_embeddings,
            "embeddings": self.embeddings,
        }
        handler = handlers.get(method)
        if handler is None:
            return self._error(request_id, "UNKNOWN_METHOD",
                               f"Método desconhecido: {method}")
        try:
            result = handler(params)
            return {"id": request_id, "ok": True, "result": result}
        except HelperError as error:
            return self._error(request_id, error.code, error.message_pt)
        except Exception as error:  # nunca derrubar o loop por um pedido
            return self._error(
                request_id, "HELPER_ERROR",
                f"Erro no helper do Windows: {error}",
            )

    @staticmethod
    def _error(request_id, code: str, message_pt: str) -> dict:
        return {
            "id": request_id,
            "ok": False,
            "error": {"code": code, "messagePt": message_pt},
        }


class HelperError(Exception):
    def __init__(self, code: str, message_pt: str) -> None:
        super().__init__(message_pt)
        self.code = code
        self.message_pt = message_pt


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--models-dir", type=Path, default=None)
    args = parser.parse_args()
    helper = Helper(args.models_dir or default_models_dir())
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            request = json.loads(line)
        except json.JSONDecodeError:
            continue
        response = helper.handle(request)
        sys.stdout.write(json.dumps(response, ensure_ascii=False) + "\n")
        sys.stdout.flush()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
