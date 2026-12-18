"""Cross-build the selected-item helper against the exports of the installed UE4SS."""
import argparse
import hashlib
import json
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HOST_HASH = "c253d52bda795bc9f76181045d9182c5b5851697ea5cf8ddde552bf65c124c72"


def run(*cmd):
    return subprocess.check_output(cmd, text=True)


def inputs():
    names = ("native/technician/selected.cpp", "native/technician/upgrade.hpp",
             "native/technician/repair.hpp", "native/technician/stash.hpp",
             "native/technician/feedback.hpp", "native/technician/disposal.hpp",
             "native/technician/disposal_lease.hpp", "native/technician/retail.hpp",
             "tools/build_technician.py")
    return {name: hashlib.sha256((ROOT / name).read_bytes()).hexdigest() for name in names}


def verify():
    folder = ROOT / "build/technician"
    receipt = json.loads((folder / "build.json").read_text())
    binary = (folder / "ZoneIndexerSelected.dll").read_bytes()
    if (receipt.get("inputs") != inputs() or receipt.get("ue4ss") != HOST_HASH or
            receipt.get("dll") != hashlib.sha256(binary).hexdigest()):
        raise ValueError("Stale Technician helper. Rebuild it from the current sources.")
    return binary


def build(host):
    if hashlib.sha256(host.read_bytes()).hexdigest() != HOST_HASH:
        raise ValueError("The installed UE4SS build differs from the target")
    dest = ROOT / "build/technician/ZoneIndexerSelected.dll"
    dest.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        obj = work / "selected.obj"
        run("clang++", "--target=x86_64-pc-windows-msvc", "-std=c++17", "-O2",
            "-fno-exceptions", "-fno-rtti", "-fno-stack-protector", "-Wall", "-Wextra", "-Werror",
            "-c", ROOT / "native/technician/selected.cpp", "-o", obj)
        imports = set(re.findall(r"\bU __imp_(\S+)", run("llvm-nm", "--undefined-only", obj)))
        windows = {"MultiByteToWideChar", "GetModuleHandleW", "GetCurrentProcess", "ReadProcessMemory"}
        host_imports = imports - windows
        exports = set(re.findall(r"^  Name: (.+)$", run("llvm-readobj", "--coff-exports", host), re.M))
        if host_imports - exports or not windows <= imports:
            raise ValueError(f"Unresolved host imports: {host_imports - exports}")
        libraries = []
        for name, symbols in (("UE4SS", host_imports), ("KERNEL32", windows)):
            definition, lib = work / (name + ".def"), work / (name + ".lib")
            definition.write_text("LIBRARY " + name + ".dll\nEXPORTS\n" + "\n".join(sorted(symbols)) + "\n")
            run("llvm-dlltool", "-m", "i386:x86-64", "-d", definition, "-l", lib)
            libraries.append(lib)
        run("lld-link", "/dll", "/noentry", "/nodefaultlib", "/opt:ref", "/timestamp:0",
            "/out:" + str(work / dest.name), obj, *libraries)
        blob = (work / dest.name).read_bytes()
        dest.write_bytes(blob)
        digest = hashlib.sha256(blob).hexdigest()
        (dest.parent / "build.json").write_text(json.dumps(dict(inputs=inputs(), ue4ss=HOST_HASH, dll=digest),
                                                           indent=2) + "\n")
        print(digest, dest)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ue4ss", type=Path)
    build(parser.parse_args().ue4ss)
