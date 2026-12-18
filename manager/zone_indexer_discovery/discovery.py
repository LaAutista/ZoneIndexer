"""Build the normal Zone Indexer data module from effective manager inputs on launch."""
import hashlib
import json
from pathlib import Path
import re
from tempfile import NamedTemporaryFile
from types import SimpleNamespace

from . import catalog

DATA = Path("Binaries/Win64/ue4ss/Mods/ZoneIndexer/Scripts/data/items.lua")
HEADER = "-- Zone Indexer profile discovery v1 "


def refresh(game, folders, overwrite, repak):
    installed = next(folder / DATA for folder in reversed(folders) if (folder / DATA).is_file())
    paks = game / "Stalker2/Content/Paks"
    dlc = sorted(paks.glob("pakchunk1[0-9][0-9]-Windows.pak")) + sorted(game.glob("DLC*/*.pak"))
    args = SimpleNamespace(retail_pak=paks/"pakchunk0-Windows.pak", dlc_pak=dlc, repak=repak,
                           managed_folders=[*folders, overwrite])
    # Include order, identities, and metadata even when an archive filename stays the same.
    inputs = [args.retail_pak, *dlc, installed, Path(repak).resolve()]
    inputs.extend(folder/"meta.ini" for folder in folders)
    inputs.extend(path for _, path in catalog.managed_packages(args, ".pak"))
    signature = [hashlib.sha256(source.read_bytes()).hexdigest()
                 for source in (Path(__file__), Path(catalog.__file__))]
    for path in inputs:
        try:
            stat = path.stat()
            stamp = (stat.st_size, stat.st_mtime_ns, stat.st_ctime_ns)
        except FileNotFoundError:
            stamp = None
        signature.append((str(path), stamp))
    key = hashlib.sha256(json.dumps(signature).encode()).hexdigest()
    marker = HEADER + key
    target = overwrite / DATA
    if target.exists():
        with target.open(encoding="utf-8") as stream:
            previous = stream.readline().rstrip()
        if not previous.startswith(HEADER):
            raise ValueError(f"Existing unmanaged catalog at {target}")
        if previous == marker:
            return False
    rows, fits, *_ = catalog.compile_catalog(args)
    # Preserve the packaged icon audit for unchanged SID/primary-icon pairs.
    for line in installed.read_text(encoding="utf-8").splitlines():
        if 'fallbackIcon="' not in line:
            continue
        fields = dict(re.findall(r'\b(sid|icon|fallbackIcon)="([^"\\]+)"', line))
        row = rows.get(fields.get("sid"))
        if row and row["icon"] == fields.get("icon") and fields.get("fallbackIcon"):
            row["fallbackIcon"] = fields["fallbackIcon"]
    target.parent.mkdir(parents=True, exist_ok=True)
    content = marker + "\n" + catalog.render(rows, fits)
    with NamedTemporaryFile(dir=target.parent, delete=False, mode="w", encoding="utf-8") as stream:
        temp = Path(stream.name)
        stream.write(content)
    try:
        temp.replace(target)
    finally:
        temp.unlink(missing_ok=True)
    return True
