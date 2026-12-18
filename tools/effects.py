"""Build and verify the Zone Indexer effect prototypes and Slate scope badge."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

PROJECT = Path(__file__).resolve().parents[1]
MEMBERS = {
    "Stalker2/Content/GameLite/GameData/EffectPrototypes/ZoneIndexer.cfg": PROJECT / "source/effects/ZoneIndexer.cfg",
    "Stalker2/Content/Slate/ZoneIndexer/AttachmentScope.png": PROJECT / "source/ui/AttachmentScope.png",
}
OUTPUT = PROJECT / "build/effects/ZoneIndexer_Effects_P.pak"
WEAPON_CFG = "Stalker2/Content/GameLite/GameData/EffectPrototypes/ZoneIndexer_WeaponTiming.cfg"


def weapon_timing_cfg():
    parents = {
        "reload_speed": "ReloadingTimeDecBy25",
        "ads_time": "AimingTimeDecBy50",
        "equip_speed": "ShowEquipmentTimeEffectFast",
        "holster_speed": "HideEquipmentTimeEffectFast",
    }
    records = []
    for setting, parent in parents.items():
        for level in (50, 75, 125, 150, 175, 200):
            # Reload speed is the inverse of duration. ADS is a duration control.
            percent = 10000 / level - 100 if setting == "reload_speed" else level - 100
            sid = f"ZoneIndexer_WB_{setting}_{level}"
            records.append(
                f"{sid} : struct.begin {{refurl=../EffectPrototypes.cfg;refkey={parent}}}\n"
                f"   SID = {sid}\n   ValueMin = {percent:.6f}%\n   ValueMax = {percent:.6f}%\n"
                "   bIsPermanent = true\n   IsSaveable = false\n"
                "   DuplicationType = EDuplicateResolveType::KeepNew\nstruct.end\n"
            )
    return "".join(records).encode("ascii")


def member_bytes():
    return {**{path: src.read_bytes() for path, src in MEMBERS.items()}, WEAPON_CFG: weapon_timing_cfg()}


def receipt(blob):
    return {
        "pak": hashlib.sha256(blob).hexdigest(),
        "members": {name: hashlib.sha256(data).hexdigest() for name, data in member_bytes().items()},
    }


def verify(output=OUTPUT):
    blob = output.read_bytes()
    record = output.with_suffix(".json")
    if not record.is_file() or json.loads(record.read_text()) != receipt(blob):
        raise ValueError("Stale Zone Indexer effects or scope badge. Rebuild with tools/effects.py.")
    return blob


def build(repak, output):
    output.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=output.parent) as temporary:
        root = Path(temporary) / "stage"
        contents = member_bytes()
        for name, data in contents.items():
            member = root / name
            member.parent.mkdir(parents=True, exist_ok=True)
            member.write_bytes(data)
        candidate = Path(temporary) / output.name
        # With three entries, parallel packing can change the order of the data blocks.
        subprocess.run([repak, "pack", "--version", "V11", root, candidate],
                       env={**os.environ, "RAYON_NUM_THREADS": "1"}, check=True)
        listing = subprocess.check_output([repak, "list", candidate], text=True).splitlines()
        if sorted(listing) != sorted(contents):
            raise ValueError("Unexpected Zone Indexer PAK contents")
        for name, data in contents.items():
            if subprocess.check_output([repak, "get", candidate, name]) != data:
                raise ValueError(f"Packed {name} differs from the source")
        record = candidate.with_suffix(".json")
        record.write_text(json.dumps(receipt(candidate.read_bytes()), indent=2) + "\n")
        candidate.replace(output)
        record.replace(output.with_suffix(".json"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repak", default="repak")
    args = parser.parse_args()
    build(args.repak, OUTPUT)
