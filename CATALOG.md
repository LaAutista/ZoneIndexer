# Item catalog

The packaged catalog contains 925 inventory prototypes from the local Steam build 26123434 and Fluorine Default. The game’s own item and weapon setup tables supply the SIDs, categories, texture paths, weights, accessory types and weapon fits. The 161 attachments have nine accessory types. Every eligible attachment in this load order has a weapon accessory type, so All Attachments and Weapon Attachments return the same count before applying the weapon fit filter.

| Family | Original source (`origin`) | Items |
| --- | --- | ---: |
| Base Game | Base Game | 351 |
| Preorder | PreOrder | 2 |
| Deluxe | Deluxe | 8 |
| Ultimate | Ultimate | 6 |
| Cost of Hope | DLC1 | 32 |
| Modded items | Lootable Zone | 386 |
| Modded items | OXA - Oxide's eXpanded Armory | 85 |
| Modded items | Headless Armors by sdwvit | 37 |
| Modded items | Backpacks | 13 |
| Modded items | Equipment Expanded - BPREX | 5 |

## Attachment types

The Attachments type selector uses each inventory prototype’s resolved `AttachType`. It intersects with the existing source, search, weapon accessory and verified-fit filters. In the packaged Default loadout it finds 48 magazines, 47 optics, 35 suppressors, 12 other muzzle devices, ten laser sights, four grips, three grenade launchers, one underbarrel shotgun and one weapon light.

Stocks is selectable and yields zero standalone inventory items on this loadout. The retail `GameData/UpgradePrototypes.cfg.bin` has 115 records explicitly targeting `EUpgradeTargetPartType::Stock`, including `GunViper_Upgrade_Attachment_Offset_Stock`. Those records belong to the Technician tree. A catalog attachment explicitly typed `Stock` or `Buttstock` appears under Stocks.

## Source families

Every row has `family`, one of `Base Game`, `Preorder`, `Deluxe`, `Ultimate`, `Cost of Hope`, `Modded items`, and keeps `origin` as the real introducing source (the game pack's folder name, or the Fluorine mod that created the item).

The family is the pack that introduced the item's identity, read from the game's own files on Steam build 26123434:

| Family | Evidence in the installation |
| --- | --- |
| Preorder | `pakchunk101-Windows.pak` holds `GameLite/DLCGameData/PreOrder/ItemPrototypes.cfg.bin` and its weapon setups. |
| Deluxe | `pakchunk102-Windows.pak` holds `GameLite/DLCGameData/Deluxe/…`. |
| Ultimate | `pakchunk104-Windows.pak` holds `GameLite/DLCGameData/Ultimate/…`. |
| Cost of Hope | `DLC1/S2_DLC1Stalker2-Windows.pak` holds `GameLite/DLCGameData/DLC1/…`. The game's `UpdatePopupPrototypes.cfg` gives the Cost of Hope popup `DLCID = 8`, and the DLC1 access saves ship in `pakchunk108`, following the same 100 + ID numbering as PreOrder (1), Deluxe (2) and Ultimate (4). Steam lists the DLC depot as app 3765020. |

The base game's `GlobalVariablePrototypes.cfg` names the same three editions (`DLC00_State`: 1 PreOrder, 2 Deluxe, 3 Ultimate).

Rules the generator applies:

- A mod that only patches an official item (Better Ballistics, OXA's edition and DLC patches) does not change that item's family or origin.
- An item first defined by a mod is `Modded items` with the mod's Fluorine name as origin, including when the mod files it under a `DLCGameData` folder.
- An official pack with no verified family stops the build with an error instead of being guessed. Add it to `FAMILIES` in `tools/catalog.py` with its evidence.

Limits: a pack being installed does not show the player owns that edition, and the catalog does not check entitlement. The 16 edition items are the ones that pass the same eligibility rules as everything else; `Deluxe_GunAK74_ST` is defined in the Ultimate pack despite its name, has no localized name, and is listed under Ultimate because that is where the game defines it.

## Rebuild

Run from the Zone Indexer project directory. The release build uses Python 3.10+, repak 0.2.3 and retoc 0.1.5. Repak handles Oodle-compressed input when present. The packaged Lua index loads without these build tools or Zone Kit. [Repak release](https://github.com/trumank/repak/releases/tag/v0.2.3)

```sh
game="$HOME/.local/share/Steam/steamapps/common/S.T.A.L.K.E.R. 2 Heart of Chornobyl"
python3 tools/catalog.py \
  --retail-pak "$game/Stalker2/Content/Paks/pakchunk0-Windows.pak" \
  --dlc-pak "$game/DLC1/S2_DLC1Stalker2-Windows.pak" \
  --dlc-pak "$game/Stalker2/Content/Paks/pakchunk101-Windows.pak" \
  --dlc-pak "$game/Stalker2/Content/Paks/pakchunk102-Windows.pak" \
  --dlc-pak "$game/Stalker2/Content/Paks/pakchunk104-Windows.pak" \
  --fluorine "$HOME/Desktop/Fluorine/STALKER2" \
  --retoc /path/to/retoc --icon-report evidence/cooked-icons.json
python3 -B -m unittest discover -s tests -p 'catalog*.py'
lua tests/catalog_runtime.lua
```

Without `--retoc` and `--icon-report`, the generator uses only configured primary icons. Use `--repak /path/to/repak` when it is outside PATH. Omit the DLC argument for an installation without that DLC. Repeat it for additional installed DLC PAKs with matching prototype tables. This workstation has the DLC1 depot in the Steam manifest. The runtime test checks this Default profile’s specific SIDs.

With the [manager discovery plugin](manager/README.md) installed, a managed game launch refreshes the catalog after the game, DLC or enabled packages change. The packaged snapshot remains available for installations without the plugin. Each build reads the retail v2 compiled item/weapon CFGs, English v3 locres and the selected profile’s enabled PAKs, including matching CFGs in ModGameData. The generator uses a SID for display when the retail locres lacks a matching name. Asset-only / script-created records without discoverable inventory CFGs and optional DLC packs omitted from the build arguments are outside this snapshot. The game’s resolved live item registry is not exposed by the inspected `UItemManager` reflection interface.

## Optional ReArmament catalog

ReArmament supplies `Binaries/Win64/ue4ss/Mods/shared/ReArmamentCatalog/ReArmamentCatalog.lua` in its own package. The module contains the weapon’s inventory metadata and explicit, unconditional attachment fits from its packaged CFG. Zone Indexer reads it when creating the browser and includes a ReArmament row only if the game can load the row’s ReArmament-owned inventory texture. This also checks stale ReArmament rows in a locally generated snapshot. ReArmament can run independently of Zone Indexer.

The native Technician uses the selected inventory instance and its inherited upgrade tree. Test applying a real upgrade to the new weapon in PIE. Search and fit checks alone exercise the catalog.

The AK integration archive lives under `build/rearmament/`. It has two separate private PIE runs on the development map. In the mounted AK run, `catalog_pie.py` loads the exact Lua from both ZIPs, drives the packaged Search, spawn and attachment actions and reads the native texture and Skif's inventory count. In the standalone timing run, the editor's view excludes the ReArmament plugin. Search must retain the stock AK, return zero entries for the ReArmament SID and confirm the texture is absent. The same play world also measures reload, ADS, equip and holster before the change, after it, and after Reset. The headless editor cannot establish audible pickup feedback.

After both runs finish, `tools/catalog_pie_receipt.py --standalone-job PATH --mounted-job PATH` validates the two witnesses against the same Zone Indexer ZIP. It writes the six checks and their evidence under `build/rearmament-preview/`. The previous layered-preview-free candidate and its passing evidence remain in `build/rearmament/`. Run `python ../../tools/pie_gate.py build/rearmament-preview build/rearmament-preview/ZoneIndexer.zip` from the project directory to check the combined result.

## Eligibility and fits

Click **Category** in All Items to group the full filtered list by category. Inside a category, click **Type** to group by its native classification. A second click reverses the group order. Names, then exact SIDs, order results within each group.

Weapon labels follow the effective weapon setup's template ancestry, then the item template or declared weapon type. Launcher ammunition identifies launchers even when their animation template is a sniper rifle. Armor uses the native head/body slot and whether a suit blocks the head slot. The artifact column uses the actual `EArtifactRarity` order, Common, Uncommon, Rare and Epic. Ammo, consumables, equipment, mutant loot and attachments use their respective prototype enums. A record without a declared subtype shows **Unspecified** and sorts last. In this profile 109 consumables explicitly declare `EConsumableType::None`. The 234 `EItemType::Other` entries sort together in Miscellaneous.

Records need a concrete inventory type, a declared non-placeholder inventory texture, a positive cost and a finite weight. These criteria omit some zero-price or iconless items. The generator also drops quest/technical records, hidden inventory entries, permanent attachments, pickup-effect triggers and destroy-on-pickup items. The origin is the package that introduced the identity. Later mods can override presentation or fit data while preserving that origin.

The weapon item’s `GeneralWeaponSetup` leads to `CompatibleAttachments[*].AttachPrototypeSID`. Only explicit rows without required/blocking upgrades qualify. Generic weapon groups and reload-timing tables do not establish a fit. The generator resolves source inheritance, CFG replacements, nested `{bpatch}`, removals and appends, then rechecks compatibility with each mod as the final writer. A disagreement removes the pair. The resulting 603 configured pairs cover 76 weapons. Individual weapon condition, installed parts, slots already occupied and in-game equipping remain outside this static check. [GSC CFG patch behavior](https://zonekit-support.stalker2.com/en-US/kb/article/172/how-to-patch-contents-of-a-cfg-file)

## Preview textures

ReArmament’s AK uses separate full-canvas body and magazine textures in its native inventory. Its optional catalog module gets `defaultMagazineIcon` from the magazine listed in `PreinstalledAttachmentsItemPrototypeSIDs` and the matching `CompatibleAttachments` entry’s `WeaponSpecificIcon`. Zone Indexer draws both textures on the same fitted rectangle when their dimensions match and the attachment’s configured offset is zero. A missing magazine texture leaves the body visible. An item with fallback art, an older catalog without layer metadata, or a vanilla gun keeps its original single-texture preview.

The Default profile has 839 distinct primary icon references across 925 items. The audit read 930 export headers from candidates in 100 IoStore indexes and checked filenames in 107 legacy PAKs. It matched 813 primary object paths to top-level Texture2D exports, covering 899 items. It resolves the class index through the installed `global.utoc`. The 13 verified fallbacks bring coverage to 912 items. [Cooked icon receipt](evidence/cooked-icons.json)

For Maximum (`GunSVU_CQB_SP`), the alternate comes from the same SID in the installed DLC inventory CFG. For twelve Lootable Zone faction cases, the item's mesh prototype names the matching cooked case texture in the mod's inventory icon directory. This preserves distinctions such as the military case's `ISPF` spelling. The view tries the configured texture first, then the verified alternate if needed. The receipt lists the 13 remaining items for which the scan found no matching art. They stay browseable and show “Preview unavailable” if the engine cannot load their declared texture. These checks establish packaged object identity. Retail loading and drawing remain unverified.

## Checks performed

- Parsed 41 retail source tables and 73 mod extension CFGs. The compiled readers consumed both retail source trees to EOF. As an independent baseline check, the 339 eligible items and 187 fits from the base retail PAK matched the Zone Kit text-config result exactly, including row metadata.
- Read the packaged-path Lua module and checked the game-localized PTM name, OXA and Backpacks records, magazine subtype and exclusions. PTM accepts `GunPM_MagIncreased`. UDP Compact accepts `GunUDP_MagIncreased` and rejects the PTM magazine.
- Python fixture tests exercised unresolved refs, banned grants, nested removals, appends, conditional fit rejection and malformed inputs. A retail session is required to observe physical attachment and actual spawn success.

| Input or output | SHA-256 |
| --- | --- |
| Retail pakchunk0-Windows.pak | `e37ccfe24aafdbf284a303c5f5d2f8bcfc566d655a100eb2de6322787bb0521a` |
| Installed DLC1 PAK | `31328cb820be11811a7a50b780be8a1f6163d6cec489df320d27cb32c599ae51` |
| PreOrder pakchunk101 | `c51867be1ab1b148427c982ea2abf41ac392da6657059cffa337e434f29c24c6` |
| Deluxe pakchunk102 | `6ce6a471a72ee3aa0963cb6439b5f03407f82b68b05a0c71555f547772a2b3dc` |
| Ultimate pakchunk104 | `9b5df473d5cd72ed4feeb7d36bc2bb58b9490dd7a1fbdc1facb66f21ffe8bc1d` |
| Default modlist at extraction | `2a4a092b7b5c2f874beccd70c70294911d6ff48bc157bd81621504e1475217ba` |
| runtime/data/items.lua | `fda8d4604e5ac5277e7d1f18e3e07cc9856f3db1b4daa12b44157fcac9f3360f` |
