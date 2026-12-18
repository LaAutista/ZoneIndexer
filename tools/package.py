"""Package only the Zone Indexer Lua mod, relative to Fluorine's Stalker2 data root."""
import argparse
import hashlib
from effects import verify as verified_effects
from build_technician import verify as verified_technician
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

ROOT = Path(__file__).resolve().parents[1]
RUNTIME = ROOT / "runtime"
PREFIX = "Binaries/Win64/ue4ss/Mods/ZoneIndexer/"
REQUIRED = {"slate_texture", "main", "view", "view_layout", "viewport", "pda_controls", "technician_backend", "technician",
            "technician_timing", "stash", "disposal", "browser", "catalog", "inventory", "native", "cheats", "game_driver",
            "player", "weapons", "tuning", "tuning_store"}


def build(path=ROOT / "build/ZoneIndexer.zip"):
    files = sorted(RUNTIME.rglob("*.lua"))
    missing = REQUIRED - {p.stem for p in files if p.parent == RUNTIME}
    if not (RUNTIME / "data/items.lua").is_file():
        missing.add("data/items.lua")
    if missing:
        raise SystemExit("Missing runtime module(s): " + ", ".join(sorted(missing)))
    path.parent.mkdir(parents=True, exist_ok=True)
    pending = path.with_suffix(".tmp")
    effect = ROOT / "build/effects/ZoneIndexer_Effects_P.pak"
    if not effect.is_file():
        raise SystemExit("Build the effects PAK first (see EFFECTS.md).")
    entries = {PREFIX + "enabled.txt": b"", "Content/Paks/~mods/" + effect.name: verified_effects()}
    helper = ROOT / "build/technician/ZoneIndexerSelected.dll"
    if not helper.is_file():
        raise SystemExit("Build the Technician helper first (see TECHNICIAN.md).")
    entries[PREFIX + "Scripts/" + helper.name] = verified_technician()
    for file in files:
        entries[PREFIX + "Scripts/" + file.relative_to(RUNTIME).as_posix()] = file.read_bytes()
    with ZipFile(pending, "w") as archive:
        for name, content in entries.items():
            archive.writestr(ZipInfo(name), content, compress_type=ZIP_DEFLATED)
    with ZipFile(pending) as check:
        assert check.testzip() is None and set(check.namelist()) == set(entries)
    pending.replace(path)
    print(hashlib.sha256(path.read_bytes()).hexdigest(), path)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "build/ZoneIndexer.zip")
    build(parser.parse_args().output)
