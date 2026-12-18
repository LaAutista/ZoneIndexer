"""Inspect installed UE5.5 Zen export headers to validate Zone Indexer preview paths."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
from pathlib import Path
import re
import struct
import subprocess

from catalog import managed_packages, parse, repak


def top_level_exports(raw):
    """Read the unversioned UE5.5 package name map and export map, without loading its payload."""
    versioned, header_end, package_name, package_number, _, _, _, _, start, end, *_ = struct.unpack_from("<13I", raw)
    if versioned or not (52 <= start <= end <= header_end <= len(raw)) or (end - start) % 72:
        raise ValueError("Unsupported Zen package header or export map")
    count, size, hash_algorithm = struct.unpack_from("<IIQ", raw, 52)
    if not count or hash_algorithm != 0xC1640000 or 68 + 10 * count + size > start:
        raise ValueError("Unsupported or invalid Zen name map")
    lengths = struct.unpack_from(f">{count}H", raw, 68 + 8 * count)
    string_start = pos = 68 + 10 * count
    names = []
    for length in lengths:
        wide = length >> 15
        stop = pos + (length & 32767) * (1 + wide)
        names.append(raw[pos:stop].decode("utf-16le" if wide else "utf-8"))
        pos = stop
    if pos != string_start + size:
        raise ValueError("Zen name map size mismatch")

    def name(index, number):
        if index >= len(names):
            raise ValueError("Unsupported external name in Zen export map")
        return names[index] + (f"_{number - 1}" if number else "")

    package = name(package_name, package_number)
    exports = {}
    for offset in range(start, end, 72):
        index, number, outer, kind = struct.unpack_from("<IIQQ", raw, offset + 16)
        if outer == 0xFFFFFFFFFFFFFFFF:
            exports[f"{package}.{name(index, number)}"] = kind
    return exports


def candidates(rows, retail_rows, items, mesh_paths):
    """The source prototype, or an item-specific case mesh named by the same mod, supplies identity."""
    variants = {}
    for sid, row in rows.items():
        primary = row["icon"]
        retail = retail_rows.get(sid, {}).get("icon")
        if retail and retail.casefold() != primary.casefold():
            variants[sid] = (retail, "same SID in retail/DLC inventory CFG")
            continue
        mesh = mesh_paths.get(items[sid].get("MeshPrototypeSID"))
        if not mesh or not re.fullmatch(
            r"/LootingItems/_Stalker_2/Items/Textures/Icons/(T_KpLootCrate\w+)\.\1", primary, re.I
        ):
            continue
        match = re.fullmatch(r"StaticMesh'/LootingItems/_Stalker_2/Items/Meshes/SM_(KpLootCase\w+)\.SM_\1'", mesh, re.I)
        if match:
            stem = "T_" + match[1]
            variants[sid] = (f"{primary.rsplit('/', 1)[0]}/{stem}.{stem}", mesh)
    return variants


def resolve(rows, variants, exports):
    present = {path.casefold(): info for path, info in exports.items()}
    recovered, missing = {}, {}
    for sid, row in rows.items():
        primary = row["icon"]
        if primary.casefold() in present:
            continue
        fallback, proof = variants.get(sid, ("", None))
        if fallback.casefold() not in present:
            missing[sid] = primary
            continue
        row["fallbackIcon"] = fallback
        recovered[sid] = dict(primary=primary, fallback=fallback, identity=proof,
                              container=present[fallback.casefold()])
    return recovered, missing


def audit(args, rows, retail_rows, items):
    managed = managed_packages(args, ".pak")
    mesh_paths = {}
    # This mod's mesh CFG identifies each faction case even where its texture reference is misspelled.
    for _, pak in managed:
        for path in repak(args, "list", pak).decode().splitlines():
            if path.endswith("/MeshPrototypes/KpLM_MeshPrototypes.cfg") and "/Mods/LootingItems/" in path:
                nodes = parse(repak(args, "get", pak, path).decode("utf-8-sig"))
                mesh_paths.update({sid: node.fields.get("MeshPath") for sid, node in nodes.items() if hasattr(node, "fields")})
    variants = candidates(rows, retail_rows, items, mesh_paths)
    primary = {row["icon"] for row in rows.values()}
    wanted = {p.casefold() for p in primary | {p for p, _ in variants.values()}}
    symbols = {p.rsplit("/", 1)[-1].split(".")[0] for p in wanted}

    def command(*parts):
        return subprocess.check_output([args.retoc, *parts])
    script_objects = command("print-script-objects", args.retail_pak.parent / "global.utoc").decode()
    match = re.search(r"^Texture2D:\n\s+global_index:\s+Some\((\d+)\)", script_objects, re.M)
    if not match:
        raise ValueError("Texture2D script object missing in the supplied global.utoc")
    texture_class = int(match[1])
    tocs = sorted(set(args.retail_pak.parent.glob("*.utoc")) |
                  {p.with_suffix(".utoc") for p in args.dlc_pak} |
                  {path for _, path in managed_packages(args, ".utoc")})
    def scan(toc):
        hits = []
        for line in command("list", "--path", toc).decode().splitlines():
            fields = line.split(None, 3)
            if len(fields) != 4 or fields[2] != "ExportBundleData":
                continue
            file = fields[3].rsplit("/", 1)[-1].casefold()
            if file.endswith(".uasset") and file[:-7] in symbols:
                hits.append((toc, fields[1]))
        return hits

    def read(hit):
        toc, chunk = hit
        exports = top_level_exports(command("get", toc, chunk))
        return {p: toc.name for p, kind in exports.items() if p.casefold() in wanted and kind == texture_class}

    assets = {}
    with ThreadPoolExecutor(max_workers=2) as pool:
        hits = [h for matches in pool.map(scan, tocs) for h in matches]
        for exports in pool.map(read, hits):
            assets.update(exports)
    paks = sorted(set(args.retail_pak.parent.glob("*.pak")) | set(args.dlc_pak) | {p for _, p in managed})
    # Legacy packages are uncommon in this build. Report any matches explicitly instead of treating filenames as exports.
    legacy = []
    for pak in paks:
        for path in repak(args, "list", pak).decode().splitlines():
            file = path.rsplit("/", 1)[-1].casefold()
            if file.endswith(".uasset") and file[:-7] in symbols:
                legacy.append(f"{pak.name}: {path}")
    recovered, missing = resolve(rows, variants, assets)
    found = {p.casefold() for p in assets}
    manifest = "\n".join(sorted(f"{p.casefold()}\t{container}" for p, container in assets.items()))
    return dict(scope="Offline file audit of configured full object paths against cooked top-level Texture2D exports.",
                retoc=command("-V").decode().strip(), textureClassGlobalIndex=str(texture_class), profile=args.profile,
                ioStoreContainers=len(tocs), legacyPaks=len(paks), legacyFilenameMatches=sorted(legacy),
                exportHeadersRead=len(hits), candidateTextureManifestSha256=hashlib.sha256(manifest.encode()).hexdigest(),
                items=len(rows), distinctPrimaryIcons=len(primary), verifiedPrimaryIcons=sum(p.casefold() in found for p in primary),
                itemsWithVerifiedPrimary=len(rows)-len(recovered)-len(missing), itemsWithVerifiedFallback=len(recovered),
                itemsWithoutVerifiedArt=len(missing), verifiedFallbacks=recovered, withoutVerifiedArt=missing)
