#!/usr/bin/env python3
"""Auditoria de dependências nativas do pacote Windows final.

Motivo: o runner do GitHub tem Visual Studio instalado, então um smoke
test lá passa mesmo se faltar DLL de runtime no zip — e o erro só
aparece no PC comum do usuário. Esta auditoria lê a tabela de imports
de cada .exe/.dll do pacote e falha se alguma dependência não for
DLL de sistema do Windows e não estiver na mesma pasta de quem a
carrega (app-local). É a garantia principal de "PC limpo"; o runner
não é um Windows limpo de verdade (o System32 dele tem runtimes).

Uso: python audit_native_deps.py PASTA_DO_PACOTE
"""
import struct
import sys
from pathlib import Path

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")

# DLLs que fazem parte do Windows 10/11 (System32) ou são resolvidas
# pelo próprio sistema (API sets). Tudo fora daqui precisa estar no zip.
SYSTEM_DLLS = {
    "advapi32.dll", "bcrypt.dll", "cfgmgr32.dll", "combase.dll",
    "comctl32.dll", "comdlg32.dll", "crypt32.dll", "dbghelp.dll",
    "dwmapi.dll", "dxgi.dll", "gdi32.dll", "gdi32full.dll",
    "imm32.dll", "iphlpapi.dll", "kernel32.dll", "kernelbase.dll",
    "mscoree.dll", "msvcrt.dll", "ntdll.dll", "ole32.dll",
    "oleacc.dll", "oleaut32.dll", "opengl32.dll", "propsys.dll",
    "psapi.dll", "rpcrt4.dll", "secur32.dll", "setupapi.dll",
    "shell32.dll", "shlwapi.dll", "sspicli.dll", "uiautomationcore.dll",
    "user32.dll", "win32u.dll", "winmm.dll", "ws2_32.dll",
}

# Exceções documentadas: import estático de DLL que só é carregada se
# o recurso for usado, e que o app não usa no Windows.
# - dartjni.dll importa jvm.dll (Java), mas nada no app chama JNI no
#   Windows; o app abre e roda sem Java instalado.
OPTIONAL_IMPORTS = {
    ("dartjni.dll", "jvm.dll"),
}

# Runtime do Visual C++ que precisa vir no zip, ao lado de quem carrega
# (app na raiz e helper em windows_helper/).
REQUIRED_VC_DLLS = [
    "msvcp140.dll",
    "msvcp140_1.dll",
    "vcruntime140.dll",
    "vcruntime140_1.dll",
]


def pe_imports(path: Path) -> list[str]:
    """Nomes das DLLs importadas (tabela de imports) de um PE32/PE32+."""
    data = path.read_bytes()
    if data[:2] != b"MZ":
        return []
    pe_off = struct.unpack_from("<I", data, 0x3C)[0]
    if data[pe_off:pe_off + 4] != b"PE\0\0":
        return []
    num_sections = struct.unpack_from("<H", data, pe_off + 6)[0]
    opt_size = struct.unpack_from("<H", data, pe_off + 20)[0]
    opt_off = pe_off + 24
    magic = struct.unpack_from("<H", data, opt_off)[0]
    # Data directories: PE32+ começa em opt_off+112, PE32 em opt_off+96.
    dirs_off = opt_off + (112 if magic == 0x20B else 96)
    import_rva, import_size = struct.unpack_from("<II", data, dirs_off + 8)
    if import_rva == 0 or import_size == 0:
        return []
    sections = []
    sec_off = opt_off + opt_size
    for i in range(num_sections):
        off = sec_off + i * 40
        vsize, vaddr, raw_size, raw_ptr = struct.unpack_from(
            "<IIII", data, off + 8)
        sections.append((vaddr, max(vsize, raw_size), raw_ptr))

    def rva_to_off(rva: int) -> int | None:
        for vaddr, vsize, raw_ptr in sections:
            if vaddr <= rva < vaddr + vsize:
                return raw_ptr + (rva - vaddr)
        return None

    def read_cstr(off: int) -> str:
        end = data.index(b"\0", off)
        return data[off:end].decode("ascii", errors="replace")

    names = []
    desc_off = rva_to_off(import_rva)
    if desc_off is None:
        return names
    while True:
        fields = struct.unpack_from("<IIIII", data, desc_off)
        if all(f == 0 for f in fields):
            break
        name_off = rva_to_off(fields[3])
        if name_off is not None:
            names.append(read_cstr(name_off))
        desc_off += 20
    return names


def is_system_dll(name: str) -> bool:
    lower = name.lower()
    return (
        lower in SYSTEM_DLLS
        or lower.startswith("api-ms-win-")
        or lower.startswith("ext-ms-win-")
    )


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    root = Path(sys.argv[1])
    if not root.is_dir():
        print(f"ERRO: pasta não existe: {root}")
        return 2

    problems: list[str] = []
    checked = 0
    for binary in sorted(root.rglob("*")):
        if binary.suffix.lower() not in (".exe", ".dll"):
            continue
        imports = pe_imports(binary)
        if not imports:
            continue  # assembly gerenciado .NET, sem imports nativos
        checked += 1
        siblings = {p.name.lower() for p in binary.parent.iterdir()
                    if p.is_file()}
        for dep in imports:
            lower = dep.lower()
            if is_system_dll(lower) or lower in siblings:
                continue
            if (binary.name.lower(), lower) in OPTIONAL_IMPORTS:
                print(f"aviso: {binary.relative_to(root)} importa {dep} "
                      "(opcional documentado, não carregado no Windows)")
                continue
            problems.append(
                f"{binary.relative_to(root)} importa {dep}, que não é "
                "DLL de sistema e não está na mesma pasta")

    for folder in (root, root / "windows_helper"):
        for dll in REQUIRED_VC_DLLS:
            if not (folder / dll).is_file():
                problems.append(
                    f"falta {dll} em {folder.relative_to(root) or '.'} "
                    "(runtime Visual C++ app-local)")

    print(f"binários nativos auditados: {checked}")
    if problems:
        print("AUDITORIA FALHOU — pacote não está apto para PC limpo:")
        for problem in problems:
            print(f"  - {problem}")
        return 1
    print("AUDITORIA OK: toda dependência não-sistema está no pacote, "
          "ao lado de quem a carrega.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
