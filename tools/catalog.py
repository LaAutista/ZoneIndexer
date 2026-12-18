#!/usr/bin/env python3
"""Compile visible inventory records and unconditional accessory fits from retail and managed PAKs."""
import argparse
import configparser
import hashlib
import io
import json
import math
from pathlib import Path
from tempfile import NamedTemporaryFile
import re
import struct
import subprocess
from collections import Counter
from dataclasses import dataclass, field

ROOT = Path(__file__).resolve().parents[1]
BASE = "Base Game"
# Official content families, keyed by the game's own DLCGameData folder for the pack that introduced
# an item. Verified on Steam build 26123434: pakchunk101 holds PreOrder, 102 Deluxe, 104 Ultimate, and
# the DLC1 pack is Cost of Hope (its access saves ship in pakchunk108 and the game's update popup
# gives Cost of Hope DLCID 8). A pack being installed does not show that the player owns it.
FAMILIES = {BASE: "Base Game", "PreOrder": "Preorder", "Deluxe": "Deluxe", "Ultimate": "Ultimate",
            "DLC1": "Cost of Hope"}
MODDED = "Modded items"


class ModOrigin(str):
    """A Fluorine mod folder's name used as an origin. It prints like the name, but is never an official
    pack, even when a mod folder is called "Deluxe", "PreOrder" or "Base Game"."""
CATEGORIES = {
    "Ammo": "Ammo", "Armor": "Armor", "Artifact": "Artifacts", "Attach": "Attachments",
    "Weapon": "Weapons", "Grenade": "Weapons", "Consumable": "Consumables",
    "NightVisionGoggles": "Equipment", "Binoculars": "Equipment", "Detector": "Equipment",
    "MutantLoot": "Miscellaneous", "Other": "Miscellaneous",
}
ACCESSORIES = {"Scope", "Grip", "Lasersight", "WeaponFlashlight", "GrenadeLauncher",
               "Shotgun", "Silencer", "Muzzle", "Magazine", "FlashSuppressor", "LaserSight",
               "IronSight", "PlankScope", "Stock", "Buttstock"}
WEAPON_TEMPLATES = {
    "TemplatePistol": "Pistol", "TemplateSMG": "SMG", "TemplateMAC": "Machine pistol",
    "TemplateRifle": "Assault rifle", "TemplateRifleSingleFire": "Semi-auto rifle",
    "TemplateMG": "Machine gun", "TemplateShotgun": "Shotgun", "TemplateDMR": "Marksman rifle",
    "TemplateSniper": "Sniper rifle", "TemplateGLaunch": "Launcher",
}
FIELDS = {"SID", "Type", "Icon", "Cost", "Weight", "Invisible", "InvisibleInPlayerInventory",
          "DestroyOnPickup", "IsQuestItem", "IsQuestItemPrototype", "bPermanent",
          "EffectOnPickPrototypeSIDs", "GeneralWeaponSetup", "AttachType", "LocalizationSID",
          "CompatibleAttachments", "PreinstalledAttachmentsItemPrototypeSIDs", "ItemTypeSwitchValue", "MeshPrototypeSID", "MeshPath",
          "WeaponType", "AmmoCaliber", "AmmoType", "ItemSlotType", "bBlockHead", "ConsumableType", "Rarity"}
EXCLUDED = re.compile(r"template|tamplate|placeholder|debug|dummy|stub|(?:^|_)test|(?:^|_)npc|control$|tutorial|^guardgun|_phantom_|_korshunov_|_strelok_|_sniper_duga_|_scar_|_fake(?:_|$)", re.I)
BEGIN = re.compile(r"^(.+?)\s*:\s*struct\.begin\s*(.*)$", re.I)
VALID_SID = re.compile(r"[A-Za-z0-9_]+\Z")
RELEVANT = re.compile(r"(?:^|/)(ItemPrototypes(?:/[^/]+)*/[^/]+|ItemPrototypes|WeaponData/WeaponGeneralSetupPrototypes(?:/[^/]+)*)\.cfg(?:_patch_[^/]*)?$", re.I)


@dataclass
class Node:
    flags: str = ""
    fields: dict = field(default_factory=dict)


def parse(raw, *, all_fields=False, ordered=None):
    """Read structural nesting even for fields the index does not consume.

    The result is keyed by record name, so a name stated twice keeps the later record. Pass a list as `ordered`
    to also receive every top-level (name, record) in file order, repeats included."""
    root = Node()
    stack = [root]
    for line in raw.splitlines():
        line = line.partition("//")[0].strip().lstrip("\ufeff")
        if not line:
            continue
        if line.lower() == "struct.end":
            if len(stack) < 2:
                raise ValueError("Unexpected struct.end")
            stack.pop()
        elif m := BEGIN.match(line):
            key = m[1].strip()
            node = Node(m[2])
            if stack[-1] is not None and (all_fields or len(stack) != 2 or key in FIELDS):
                if key == "[*]":
                    key = next_index(stack[-1].fields)
                stack[-1].fields[key] = node
                if ordered is not None and len(stack) == 1:
                    ordered.append((key, node))
                stack.append(node)
            else:
                stack.append(None)
        elif stack[-1] is not None:
            if line.lower().endswith(": removenode"):
                stack[-1].fields[line.split(":")[0].strip()] = None
                if ordered is not None and len(stack) == 1:
                    ordered.append((line.split(":")[0].strip(), None))
            elif "=" in line:
                key, val = map(str.strip, line.split("=", 1))
                if all_fields or len(stack) != 2 or key in FIELDS:
                    if key == "[*]":
                        key = next_index(stack[-1].fields)
                    stack[-1].fields[key] = val.split("{")[0].strip()
    if len(stack) != 1:
        raise ValueError("Unclosed struct")
    return root.fields


def next_index(fields):
    # Appended entries must remain append operations when applied on top of a patched array.
    return f"[*{sum(k.startswith('[*') for k in fields)}]"


def appended_index(fields):
    return f"[{1 + max((int(k[1:-1]) for k in fields if k[1:-1].isdigit()), default=-1)}]"


def overlay(old, new):
    if new is None or not isinstance(new, Node) or "bpatch" not in new.flags.lower():
        return new
    fields = old.fields.copy() if isinstance(old, Node) else {}
    for key, child in new.fields.items():
        if key.startswith("[*"):
            key = appended_index(fields)
        merged = overlay(fields.get(key), child)
        if merged is None:
            fields.pop(key, None)
        else:
            fields[key] = merged
    return Node(old.flags if isinstance(old, Node) else "", fields)


class Reader:
    def __init__(self, raw):
        self.stream = io.BytesIO(raw)
        self.size = len(raw)

    def number(self):
        return struct.unpack("<i", self.stream.read(4))[0]

    def string(self):
        n = self.number()
        length = abs(n) * (2 if n < 0 else 1)
        if length > self.size - self.stream.tell():
            raise ValueError("Truncated Unreal string")
        return self.stream.read(length).decode("utf-16le" if n < 0 else "utf-8").rstrip("\0")


def read_prototypes(raw, *, all_fields=False):
    """Retail v2 CFG stores a string pool and a key-indexed, already resolved node tree."""
    r = Reader(raw)
    if r.number() != 2:
        raise ValueError("Unsupported compiled CFG version")
    strings = [r.string() for _ in range(r.number())]
    files = {}

    def node(depth, keep, expected_key):
        k, v, source, flags = struct.unpack("<iiiB", r.stream.read(13))
        if k != expected_key or flags & ~7 or not (0 <= v < len(strings) and 0 <= source < len(strings)):
            raise ValueError("Unsupported compiled CFG node")
        ref = ""
        if flags & 1:
            ref = r.string()
            r.string()  # Relative source path for the reference.
        count = r.number()
        if not 0 <= count <= len(raw) // 17:
            raise ValueError("Invalid compiled CFG child count")
        fields = {}
        for _ in range(count):
            i = r.number()
            if not 0 <= i < len(strings):
                raise ValueError("Invalid compiled CFG string index")
            key = strings[i]
            wanted = keep and (all_fields or depth != 1 or key in FIELDS)
            child = node(depth + 1, wanted, i)
            if wanted:
                fields[key] = child
        if depth == 1:
            file = files.setdefault(strings[source], {})
            file[strings[k]] = Node("{refkey="+ref+"}" if ref else "", fields)
        if count:
            return Node("",fields)
        return strings[v]
    node(0, True, 0)
    if r.stream.tell() != len(raw):
        raise ValueError("Unexpected compiled CFG trailer")
    return files


def read_locres(raw):
    """Read UE's optimized v3 locres string indices from the installed English resource."""
    reader = Reader(raw)
    stream, number, string = reader.stream, reader.number, reader.string
    if stream.read(17) != bytes.fromhex("0e147475674a03fc4a15909dc3377f1b03"):
        raise ValueError("Unsupported locres format")
    offset = struct.unpack("<q", stream.read(8))[0]
    number()
    indices = {}
    for _ in range(number()):
        number()
        string()
        for _ in range(number()):
            number()
            k = string()
            number()
            index = number()
            if k.lower().startswith("sid_items_") and k.lower().endswith("_name"):
                indices[k[10:-5].lower()] = index
    if stream.tell() != offset:
        raise ValueError("Invalid locres string table offset")
    strings = []
    for _ in range(number()):
        strings.append(string())
        number()
    return {k: strings[i] for k, i in indices.items() if 0 <= i < len(strings)}


def repak(args, *params):
    return subprocess.check_output([args.repak, *params])


def profile_folders(args):
    if hasattr(args, "managed_folders"):
        return args.managed_folders
    if not args.fluorine:
        return []
    directory = args.fluorine
    lines = (directory/"profiles"/args.profile/"modlist.txt").read_text(encoding="utf-8-sig").splitlines()
    active = [directory/"mods"/line[1:] for line in reversed(lines) if line.startswith("+")]
    excluded = getattr(args, "exclude_managed_mod", None)
    return [folder for folder in active if folder.name != excluded] + [directory/"overwrite"]


def managed_name(folder):
    metadata = configparser.ConfigParser(interpolation=None, strict=False)
    try:
        with (folder / "meta.ini").open(encoding="utf-8-sig") as stream:
            metadata.read_file(stream)
        general = metadata["General"]
    except (OSError, UnicodeError, KeyError, configparser.Error):
        return "Unknown"
    # MO2 normally stores the display name as the managed directory name.
    return general.get("modName", "").strip() or general.get("name", "").strip() or folder.name


def managed_packages(args, suffix):
    winners = {}
    for folder in profile_folders(args):
        for path in sorted(p for p in folder.rglob("*") if p.suffix.lower() == suffix):
            rel = path.relative_to(folder)
            if tuple(s.casefold() for s in rel.parts[:2]) == ("content","paks") or rel.parts[0].casefold() == "mods":
                winners[str(rel).casefold()] = (folder, path)
    return list(winners.values())


def sources(args):
    base, mods = {}, []
    tables = [("GameData",BASE,args.retail_pak)]
    for pak in args.dlc_pak:
        for path in repak(args,"list",pak).decode().splitlines():
            dlc = re.fullmatch(r"Stalker2/Content/GameLite/(DLCGameData/([^/]+))/ItemPrototypes\.cfg\.bin",path)
            if dlc:
                tables.append((dlc[1], dlc[2], pak))
    enabled_tables = {folder for folder, _, _ in tables}
    for folder,origin,pak in tables:
        for table in ("ItemPrototypes", "WeaponData/WeaponGeneralSetupPrototypes"):
            name = f"Stalker2/Content/GameLite/{folder}/{table}.cfg.bin"
            for path, nodes in read_prototypes(repak(args,"get",pak,name)).items():
                base[path] = (origin, path, nodes)
    original = list(base.values())
    for folder,pak in managed_packages(args, ".pak"):
        for name in repak(args, "list", pak).decode().splitlines():
            dlc = re.search(r"/(DLCGameData/[^/]+)/",name)
            if not RELEVANT.search(name) or (dlc and dlc[1] not in enabled_tables):
                continue
            data = repak(args, "get", pak, name)
            logical = name.partition("Content/GameLite/")[2]
            try:
                nodes = parse(data.decode("utf-8-sig"))
            except (UnicodeError, ValueError) as exc:
                raise ValueError(f"{pak.name}: {name}: {exc}") from exc
            if logical in base:
                # A loose CFG at the original path supplies that source file before extension patches.
                # Keep retail identity for vanilla keys, including a mounted copy of the CFG dump.
                base_nodes = base[logical][2]
                additions = {k:v for k,v in nodes.items() if k not in base_nodes}
                base[logical] = (base[logical][0], logical, {k:v for k,v in nodes.items() if k in base_nodes})
                if additions:
                    mods.append((ModOrigin(folder.name), name, additions))
            else:
                mods.append((ModOrigin(folder.name), name, nodes))
    return list(base.values()), mods, original


def materialize(files):
    trees = {"items": {}, "setups": {}}
    origins = {}
    for origin, path, nodes in files:
        group = "setups" if "/WeaponGeneralSetupPrototypes" in path else "items"
        tree = trees[group]
        for key, node in nodes.items():
            if isinstance(node, Node) and (key in tree or "bpatch" not in node.flags.lower()):
                if group == "items":
                    origins.setdefault(key, origin)
                tree[key] = overlay(tree.get(key), node)
            elif node is None:
                tree.pop(key, None)
                if group == "items":
                    origins.pop(key, None)
    def resolve(tree):
        done = {}
        def visit(key, visiting):
            if key in done:
                return done[key]
            if key not in tree or key in visiting:
                return None
            node = tree[key]
            match = re.search(r"refkey\s*=\s*([^;} ]+)", node.flags, re.I)
            parent = visit(match[1], visiting | {key}) if match else {}
            if parent is None:
                return None
            done[key] = {**parent, **node.fields}
            if key in WEAPON_TEMPLATES:
                done[key]["_weaponFamily"] = WEAPON_TEMPLATES[key]
            return done[key]
        for key in tree:
            visit(key, set())
        return done
    return resolve(trees["items"]), resolve(trees["setups"]), origins


def active_values(node):
    if isinstance(node, Node):
        return any(active_values(v) for v in node.fields.values())
    return isinstance(node, str) and node.lower() not in ("empty", "none", "false", "")


def family(origin, official):
    """The catalog family for an item's introducing source. An unmapped official pack is an error."""
    if isinstance(origin, ModOrigin):
        return MODDED
    if origin in FAMILIES:
        return FAMILIES[origin]
    if origin in official:
        raise ValueError(f"Official content pack '{origin}' has no verified family; add it to FAMILIES")
    return MODDED


def type_label(item_type, item, setup):
    if item_type == "Weapon":
        if setup.get("AmmoCaliber") in ("EAmmoCaliber::APG7V", "EAmmoCaliber::AVOG", "EAmmoCaliber::AHEDP"):
            return "Launcher"
        return setup.get("_weaponFamily") or item.get("_weaponFamily") or {
            "EWeaponType::Rifle": "Rifle", "EWeaponType::Pistol": "Pistol", "EWeaponType::Shotgun": "Shotgun",
        }.get(setup.get("WeaponType"))
    if item_type == "Armor":
        slot = item.get("ItemSlotType")
        if slot == "EInventoryEquipmentSlot::Body":
            return "Full suit" if item.get("bBlockHead", "").lower() == "true" else "Body armor"
        return "Headgear" if slot == "EInventoryEquipmentSlot::Head" else None
    field = {"Ammo": "AmmoType", "Consumable": "ConsumableType", "Artifact": "Rarity"}.get(item_type)
    if field:
        value = item.get(field, "").rsplit("::", 1)[-1]
        if value in ("", "None", "GetCount", "Count"):
            return None
        return {"ArmorPiercing": "Armor-piercing", "Default": "Standard"}.get(value, value)
    return {"NightVisionGoggles": "Night vision", "Binoculars": "Binoculars", "Detector": "Detector",
            "MutantLoot": "Mutant part", "Other": "Other", "Grenade": "Grenade"}.get(item_type)


def index(files, names, official=()):
    items, setups, origins = materialize(files)
    excluded_sids = {key for _,path,nodes in files
                     if re.search(r"/(?:QuestItem|KeyItem|GDItem|Money|Blueprint)Prototypes(?:[./_])",path,re.I)
                     for key in nodes}
    rows, fits = {}, {}
    for key, item in items.items():
        sid = item.get("SID", "")
        item_type = item.get("Type", "").split("::")[-1]
        if (sid != key or not VALID_SID.fullmatch(sid) or EXCLUDED.search(sid)
                or sid in excluded_sids or item_type not in CATEGORIES
                or any(active_values(item.get(flag)) for flag in ("IsQuestItem","IsQuestItemPrototype",
                    "Invisible","InvisibleInPlayerInventory","DestroyOnPickup","EffectOnPickPrototypeSIDs","bPermanent"))):
            continue
        try:
            cost = float(item.get("Cost", 0))
            weight = float(item.get("Weight", 0))
        except ValueError:
            continue
        texture = re.search(r"Texture2D'(/[^']+)'", item.get("Icon",""))
        if not (math.isfinite(cost) and cost > 0 and math.isfinite(weight) and texture
                and "placeholder" not in texture[1].lower()):
            continue
        kind = "item"
        if item_type == "Weapon":
            kind = "weapon"
        elif item_type == "Attach":
            kind = "weapon_attachment" if item.get("AttachType","").split("::")[-1] in ACCESSORIES else "attachment"
        name = names.get(item.get("LocalizationSID",sid).lower()) or names.get(sid.lower()) or sid
        rows[sid] = dict(sid=sid,name=name,category=CATEGORIES[item_type],kind=kind,origin=origins[key],
                         family=family(origins[key], official),icon=texture[1],weight=weight)
        setup = setups.get(item.get("GeneralWeaponSetup"), {})
        label = type_label(item_type, item, setup)
        if label:
            rows[sid]["typeLabel"] = label
        pickup = re.fullmatch(r"(?:/Script/AkAudio\.)?AkSwitchValue'(/[^']+\.[^'/]+)'", item.get("ItemTypeSwitchValue", ""))
        if pickup:
            rows[sid]["pickupSwitch"] = pickup[1]
        if item_type == "Attach":
            subtype = item.get("AttachType","").split("::")[-1]
            if subtype and subtype != "GetCount":
                rows[sid]["subtype"] = subtype
        if kind == "weapon":
            table = setup.get("CompatibleAttachments")
            if isinstance(table, Node):
                fits[sid] = unconditional_attachments(table)
                if texture[1].startswith("/ReArmament/"):
                    magazine = default_magazine_icon(setup, table)
                    if magazine:
                        rows[sid]["defaultMagazineIcon"] = magazine
    attachments = {sid for sid, row in rows.items() if row["category"] == "Attachments"}
    return rows, {sid: choices & attachments for sid, choices in fits.items()}


def default_magazine_icon(setup, compatible):
    # ReArmament authors the default magazine on the same transparent canvas as the body.
    installed = setup.get("PreinstalledAttachmentsItemPrototypeSIDs")
    if not isinstance(installed, Node):
        return None
    default_sids = {entry.fields.get("AttachSID") for entry in installed.fields.values() if isinstance(entry, Node)}
    candidates = []
    for entry in compatible.fields.values():
        if not isinstance(entry, Node):
            continue
        fields = entry.fields
        if (fields.get("Socket") != "jnt_magazine" or not fields.get("AttachPrototypeSID")
                or fields["AttachPrototypeSID"] not in default_sids):
            continue
        candidates.append(fields)
    if len(candidates) != 1:
        return None
    fields = candidates[0]
    if (fields.get("IconPosX"), fields.get("IconPosY")) != ("0", "0"):
        return None
    match = re.fullmatch(r"(?:/Script/Engine\.)?Texture2D'(/ReArmament/[^']+\.[^'/]+)'", fields.get("WeaponSpecificIcon", ""))
    return match[1] if match else None


def unconditional_attachments(table):
    choices = set()
    for entry in table.fields.values():
        if not isinstance(entry, Node):
            continue
        sid = entry.fields.get("AttachPrototypeSID")
        gated = any(active_values(value) for field, value in entry.fields.items()
                    if field.lower() in ("requiredupgradeids", "blockingupgradeids"))
        if sid and not gated:
            choices.add(sid)
    return choices


def render(rows, fits, item_icons=None, item_names=None):
    def quote(value):
        escape = lambda m: "\\" + (m[0] if m[0] in ('"', "\\") else f"{ord(m[0]):03d}")
        return '"' + re.sub(r'[\\"\x00-\x1f\x7f]', escape, value) + '"'
    lines = ["-- Generated by tools/catalog.py from the selected installation.", "return {items = {"]
    for sid, row in sorted(rows.items()):
        fields = [k+"="+quote(v) for k,v in row.items() if k != "weight"]
        fields.append("weight="+str(row["weight"]))
        lines.append("    {"+", ".join(fields)+"},")
    lines.append("}, fits = {")
    for sid, aa in sorted(fits.items()):
        if aa:
            lines.append("    ["+quote(sid)+"]={"+", ".join("["+quote(a)+"]=true" for a in sorted(aa))+"},")
    if item_icons:
        lines.append("}, itemIcons = {")
        for sid, path in sorted(item_icons.items()):
            lines.append("    [" + quote(sid) + "]=" + quote(path) + ",")
    if item_names:
        lines.append("}, itemNames = {")
        for sid, name in sorted(item_names.items()):
            lines.append("    [" + quote(sid) + "]=" + quote(name) + ",")
    return "\n".join([*lines,"}}",""])


def compile_catalog(args):
    loc = repak(args,"get",args.retail_pak,"Stalker2/Content/Localization/Game/en/Game.locres")
    names = read_locres(loc)
    base,mods,original = sources(args)
    official = {origin for origin,_,_ in original}
    rows,fits = index(base+mods,names,official)
    # Two mods can independently replace a weapon's entire attachment table. Hide disputed pairs.
    groups = {}
    for record in mods:
        groups.setdefault(record[0],[]).append(record)
    for origin,group in groups.items():
        other = [r for r in mods if r[0] != origin]
        eligible,alt = index(base+other+group,names,official)
        rows = {sid:row for sid,row in rows.items() if sid in eligible}
        for sid, aa in fits.items():
            aa.intersection_update(alt.get(sid,set()))
    fits = {w:aa.intersection(rows) for w,aa in fits.items() if w in rows}
    display_names = {folder.name: managed_name(folder) for folder in profile_folders(args)}
    for row in rows.values():
        if isinstance(row["origin"], ModOrigin):
            row["origin"] = display_names.get(str(row["origin"]), "Unknown")
    return rows, fits, base, mods, original, names, official


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--retail-pak", required=True, type=Path, help="pakchunk0-Windows.pak")
    parser.add_argument("--dlc-pak",type=Path,action="append",default=[],
                        help="PAK for an installed and owned DLC (repeatable)")
    parser.add_argument("--fluorine", type=Path, help="Fluorine/STALKER2 installation, optional")
    parser.add_argument("--profile", default="Default")
    parser.add_argument("--repak", default="repak")
    parser.add_argument("--output", type=Path, default=ROOT/"runtime/data/items.lua")
    parser.add_argument("--retoc", help="retoc 0.1.5. Verify cooked icon exports and resolve available fallback art.")
    parser.add_argument("--icon-report", type=Path, help="Write cooked-icon evidence JSON (requires --retoc).")
    args = parser.parse_args()
    if args.icon_report and not args.retoc:
        parser.error("--icon-report requires --retoc")
    rows, fits, base, mods, original, names, official = compile_catalog(args)
    if args.retoc:
        from catalog_icons import audit
        retail_rows, _ = index(original, names, official)
        items, _, _ = materialize(base+mods)
        report = audit(args, rows, retail_rows, items)
    data = render(rows, fits)
    if args.icon_report:
        report["catalogSha256"] = hashlib.sha256(data.encode()).hexdigest()
        args.icon_report.parent.mkdir(parents=True, exist_ok=True)
        args.icon_report.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    args.output.parent.mkdir(parents=True,exist_ok=True)
    with NamedTemporaryFile(dir=args.output.parent, delete=False, mode="w", encoding="utf-8") as tmp:
        pending = Path(tmp.name)
        try:
            tmp.write(data)
            tmp.close()
            pending.replace(args.output)
        finally:
            pending.unlink(missing_ok=True)
    print(f"{len(rows)} items, {sum(map(len,fits.values()))} unconditional pairs, {len(base)} retail source tables and {len(mods)} mod CFGs")
    print(dict(Counter(r["origin"] for r in rows.values())))
    print(dict(Counter(r["family"] for r in rows.values())))
    print(f"SHA256 {hashlib.sha256(data.encode()).hexdigest()}")

if __name__ == "__main__":
    main()
