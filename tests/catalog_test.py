import hashlib
import json
import struct
import sys
import unittest
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from catalog import BASE, FAMILIES, MODDED, ModOrigin, family, index, parse, read_prototypes
from catalog_icons import candidates, resolve, top_level_exports

ITEMS = """[0]: struct.begin
 SID = Empty
 Type = EItemType::None
struct.end
Rifle: struct.begin {refkey=[0]}
 SID = Rifle
 Type = EItemType::Weapon
 GeneralWeaponSetup = RifleSetup
 Cost = 10
 Icon = Texture2D'/Game/Icon.Icon'
 ItemTypeSwitchValue = AkSwitchValue'/Game/Audio/Heavy.Heavy'
struct.end
Scope: struct.begin {refkey=Rifle}
 SID = Scope
 Type = EItemType::Attach
 AttachType = EAttachType::Scope
struct.end
Locked: struct.begin {refkey=Scope}
 SID = Locked
 ItemTypeSwitchValue = AkSwitchValue''
struct.end
Trigger: struct.begin {refkey=Scope}
 SID = Trigger
 EffectOnPickPrototypeSIDs: struct.begin
  [*] = StartMission
 struct.end
struct.end
Mission: struct.begin {refkey=Rifle}
 SID = Mission
 IsQuestItem = true
struct.end
Unresolved: struct.begin {refkey=Missing}
 SID = Unresolved
struct.end
"""
SETUP = """RifleSetup: struct.begin
 CompatibleAttachments: struct.begin
  [0]: struct.begin
   AttachPrototypeSID = Scope
  struct.end
  [1]: struct.begin
   AttachPrototypeSID = Locked
   BlockingUpgradeIds: struct.begin
    [0] = PreventFit
   struct.end
  struct.end
 struct.end
 WeaponReloadTimePerAttachment: struct.begin
  [0]: struct.begin
   AttachPrototypeSID = Trigger
  struct.end
 struct.end
struct.end
"""
class CatalogTest(unittest.TestCase):
    def test_cfg_fit_and_eligibility(self):
        items = ("Base Game", "ItemPrototypes/items.cfg", parse(ITEMS))
        setup = ("Base Game", "WeaponData/WeaponGeneralSetupPrototypes.cfg", parse(SETUP))
        rows, fits = index([items,setup], {"rifle":"Friendly name"})
        self.assertEqual(set(rows), {"Rifle","Scope","Locked"})
        self.assertEqual(rows["Rifle"]["name"], "Friendly name")
        self.assertEqual(rows["Scope"]["subtype"], "Scope")
        self.assertEqual(rows["Scope"]["kind"], "weapon_attachment")
        self.assertEqual(rows["Scope"]["pickupSwitch"], "/Game/Audio/Heavy.Heavy")
        self.assertNotIn("pickupSwitch", rows["Locked"])
        override = "Scope: struct.begin {bpatch}\n ItemTypeSwitchValue = /Script/AkAudio.AkSwitchValue'/Mod/Audio/Scope.Scope'\nstruct.end"
        self.assertEqual(index([items, ("Mod", "ItemPrototypes/mod.cfg", parse(override))], {})[0]["Scope"]["pickupSwitch"], "/Mod/Audio/Scope.Scope")
        self.assertEqual(fits["Rifle"], {"Scope"})
        patch = """RifleSetup: struct.begin {bpatch}
 CompatibleAttachments: struct.begin {bpatch}
  [0]: removenode
  [*]: struct.begin
   AttachPrototypeSID = Locked
  struct.end
 struct.end
struct.end
"""
        rows, fits = index([items,setup,("Mod","WeaponData/WeaponGeneralSetupPrototypes/mod.cfg",parse(patch))], {})
        self.assertEqual(fits["Rifle"], {"Locked"})
        self.assertEqual(rows["Scope"]["origin"], BASE)

    def test_authored_magazine_is_the_single_preinstalled_layer(self):
        example = SETUP.replace("   AttachPrototypeSID = Scope", """   AttachPrototypeSID = Scope
   Socket = jnt_magazine
   IconPosX = 0
   IconPosY = 0
   WeaponSpecificIcon = Texture2D'/ReArmament/Art/Mag.Mag'""").replace(
            " WeaponReloadTimePerAttachment:", """ PreinstalledAttachmentsItemPrototypeSIDs: struct.begin
  [0]: struct.begin
   AttachSID = Scope
  struct.end
 struct.end
 WeaponReloadTimePerAttachment:""")
        def icon(setup, mount="/ReArmament"):
            files = [(BASE, "ItemPrototypes/items.cfg", parse(ITEMS.replace("/Game/Icon", mount+"/Icon"))),
                     (BASE, "WeaponData/WeaponGeneralSetupPrototypes.cfg", parse(setup))]
            return index(files, {})[0]["Rifle"].get("defaultMagazineIcon")
        self.assertEqual(icon(example), "/ReArmament/Art/Mag.Mag")
        self.assertIsNone(icon(example, mount="/Game"))
        self.assertIsNone(icon(example.replace("AttachSID = Scope", "AttachSID = Other")))
        self.assertIsNone(icon(example.replace("IconPosX = 0", "IconPosX = 20")))
        self.assertIsNone(icon(example.replace("Socket = jnt_magazine", "Socket = X4ScopeSocket")))
        self.assertIsNone(icon(example.replace("/ReArmament/Art/Mag", "/Game/Donor/Mag")))

    def test_attachment_slot_types_survive_indexing(self):
        for subtype in ("Stock", "Buttstock", "FlashSuppressor", "IronSight", "LaserSight", "PlankScope", "ModSlot"):
            with self.subTest(subtype=subtype):
                records = parse(ITEMS.replace("EAttachType::Scope", "EAttachType::" + subtype))
                rows, _ = index([(BASE, "GameData/ItemPrototypes.cfg", records)], {})
                self.assertEqual(rows["Locked"]["subtype"], subtype)
                self.assertEqual(rows["Locked"]["kind"], "attachment" if subtype == "ModSlot" else "weapon_attachment")

    def test_source_families(self):
        self.assertEqual(sorted(FAMILIES.values()), ["Base Game", "Cost of Hope", "Deluxe", "Preorder", "Ultimate"])
        official = {BASE, "PreOrder", "Deluxe", "Ultimate", "DLC1", "DLC2"}
        self.assertEqual(family("PreOrder", official), "Preorder")
        self.assertEqual(family("DLC1", official), "Cost of Hope")
        self.assertEqual(family("Some Mod by Author", official), MODDED)
        with self.assertRaisesRegex(ValueError, "no verified family"):
            family("DLC2", official)  # an official pack nobody has verified is never guessed
        items = (BASE, "GameData/ItemPrototypes.cfg", parse(ITEMS))
        deluxe = ("Deluxe", "DLCGameData/Deluxe/ItemPrototypes.cfg", parse(ITEMS.replace("Rifle", "Carbine")))
        patch = ("Tweak Mod", "GameData/ItemPrototypes/tweak.cfg", parse("Carbine: struct.begin {bpatch}\n Cost = 99\nstruct.end\n"))
        added = ("Gun Mod", "GameData/ItemPrototypes/gun.cfg", parse(ITEMS.replace("Rifle", "Blaster")))
        rows, _ = index([items, deluxe, patch, added], {}, official)
        self.assertEqual((rows["Rifle"]["family"], rows["Rifle"]["origin"]), ("Base Game", BASE))
        self.assertEqual((rows["Carbine"]["family"], rows["Carbine"]["origin"]), ("Deluxe", "Deluxe"))
        self.assertEqual((rows["Blaster"]["family"], rows["Blaster"]["origin"]), (MODDED, "Gun Mod"))

    def test_mod_folder_named_like_an_official_pack(self):
        official = {BASE, "PreOrder", "Deluxe", "Ultimate", "DLC1"}
        for label in ("Deluxe", "PreOrder", "Ultimate", "DLC1", BASE):
            self.assertEqual(family(ModOrigin(label), official), MODDED, label)
            self.assertNotEqual(family(label, official), MODDED, label)  # the real pack keeps its family
        self.assertEqual(str(ModOrigin("Deluxe")), "Deluxe")               # the pretty origin is unchanged
        items = (BASE, "GameData/ItemPrototypes.cfg", parse(ITEMS))
        real = ("Deluxe", "DLCGameData/Deluxe/ItemPrototypes.cfg", parse(ITEMS.replace("Rifle", "Carbine")))
        mod = (ModOrigin("Deluxe"), "GameData/ItemPrototypes/extra.cfg", parse(ITEMS.replace("Rifle", "Blaster")))
        base_named = (ModOrigin(BASE), "GameData/ItemPrototypes/more.cfg", parse(ITEMS.replace("Rifle", "Lance")))
        rows, _ = index([items, real, mod, base_named], {}, official)
        self.assertEqual((rows["Carbine"]["family"], rows["Carbine"]["origin"]), ("Deluxe", "Deluxe"))
        self.assertEqual((rows["Blaster"]["family"], rows["Blaster"]["origin"]), (MODDED, "Deluxe"))
        self.assertEqual((rows["Lance"]["family"], rows["Lance"]["origin"]), (MODDED, BASE))
        self.assertEqual(rows["Rifle"]["family"], "Base Game")

    def test_bad_input(self):
        with self.assertRaisesRegex(ValueError, "Unsupported"):
            read_prototypes(bytes(12))
        with self.assertRaisesRegex(ValueError, "Unclosed"):
            parse("Broken: struct.begin")

    def test_icon_identity_and_verified_fallback(self):
        sid = "KpLootCaseMilitary"
        prefix = "/LootingItems/_Stalker_2/Items/"
        primary = prefix + "Textures/Icons/T_KpLootCrateIPSF.T_KpLootCrateIPSF"
        fallback = prefix + "Textures/Icons/T_KpLootCaseISPF.T_KpLootCaseISPF"
        mesh = "StaticMesh'" + prefix + "Meshes/SM_KpLootCaseISPF.SM_KpLootCaseISPF'"
        rows = {sid: {"icon":primary}, "Gun": {"icon":"/Mod/G.G"}, "Missing": {"icon":"/Mod/M.M"}}
        retail = {"Gun":{"icon":"/Game/G.G"}}
        items = {sid:{"MeshPrototypeSID":"MilitaryCase"}, "Gun":{}, "Missing":{}}
        variants = candidates(rows, retail, items, {"MilitaryCase": mesh})
        self.assertEqual(variants[sid], (fallback, mesh))
        evidence, missing = resolve(rows, variants, {fallback:"loot.utoc", "/MOD/G.G":"mod.utoc", "/Game/G.G":"base.utoc"})
        self.assertEqual(set(evidence), {sid})
        self.assertEqual(rows[sid], {"icon":primary, "fallbackIcon":fallback})
        self.assertEqual(rows["Gun"], {"icon":"/Mod/G.G"})
        self.assertEqual(set(missing), {"Missing"})
        self.assertNotIn(sid, candidates(rows, retail, items, {"MilitaryCase":mesh.replace("KpLootCaseISPF","Bag")}))
        evidence, _ = resolve({"Gun":rows["Gun"]}, variants, {"/Game/G.G":"base.utoc"})
        self.assertEqual(evidence["Gun"]["fallback"], "/Game/G.G")

    def test_cooked_export_names_and_outer(self):
        strings = [b"/Mod/Scope", b"Scope", b"Inner"]
        name_map = (struct.pack("<IIQ", 3, sum(map(len, strings)), 0xC1640000) + bytes(8*3)
                    + struct.pack(">3H", *map(len,strings)) + b"".join(strings))
        start = 52 + len(name_map)
        end = start + 144
        header = struct.pack("<13I", 0,end,0,0,0,0,0,0,start,end,0,0,0)
        exports = bytearray(144)
        struct.pack_into("<IIQQ", exports, 16, 1, 0, 0xffffffffffffffff, 17)
        struct.pack_into("<IIQQ", exports, 88, 2, 0, 0, 3)
        self.assertEqual(top_level_exports(header + name_map + exports), {"/Mod/Scope.Scope":17})
        with self.assertRaises(ValueError):
            top_level_exports(header + name_map + exports[:-1])

    def test_shipped_cooked_icon_receipt_matches_catalog(self):
        project = Path(__file__).resolve().parents[1]
        catalog = (project / "runtime/data/items.lua").read_bytes()
        receipt = json.loads((project/"evidence/cooked-icons.json").read_text())
        self.assertEqual(receipt["catalogSha256"], hashlib.sha256(catalog).hexdigest())
        self.assertEqual(receipt["items"], sum(receipt[key] for key in (
            "itemsWithVerifiedPrimary", "itemsWithVerifiedFallback", "itemsWithoutVerifiedArt")))
        self.assertEqual(catalog.count(b"fallbackIcon="), len(receipt["verifiedFallbacks"]))
