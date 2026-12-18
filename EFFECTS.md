# Gameplay effect package

`build/effects/ZoneIndexer_Effects_P.pak` is the companion to the UE4SS cheat toggles. Include it at `Content/Paks/~mods/ZoneIndexer_Effects_P.pak` relative to the Fluorine STALKER2 data root. Build with `python tools/effects.py --repak /path/to/repak`. Python 3 and repak 0.2.3 are build dependencies. The game reads the resulting PAK directly. [repak](https://github.com/trumank/repak/releases/tag/v0.2.3)

The PAK contains the private weapon timing definitions in `Stalker2/Content/GameLite/GameData/EffectPrototypes/ZoneIndexer_WeaponTiming.cfg`, the existing `Stalker2/Content/GameLite/GameData/EffectPrototypes/ZoneIndexer.cfg` and the category badge `Stalker2/Content/Slate/ZoneIndexer/AttachmentScope.png`. Its format is V11, uncompressed, with mount point `../../../`. The enabled Alive Movement package uses this format and places a plain CFG in the same folder. OXA’s weapon effects in Default use relative inheritance from `../EffectPrototypes.cfg`. The installed SDK supplies all four named parent prototypes. Hunger and thirst share the stock permanent needs-modifier shape, with a separate explicit type and text for thirst. [GSC prototype patch convention](https://cdn.stalker2.com/guides/How_to_apply_modifications_to_vanilla_.cfg_files.pdf)

| Toggle | Zone Indexer SID | Configured behavior |
| --- | --- | --- |
| No Recoil | `ZoneIndexer_NoRecoil` | Applies a −100% recoil modifier derived from `RecoilTemplate`. |
| No Spread | `ZoneIndexer_NoSpread` | Applies a −100% dispersion modifier derived from `DispersionTemplate`. |
| No Hunger | `ZoneIndexer_NoHunger` | Reduces the natural hunger increase rate by 100%. |
| No Thirst | `ZoneIndexer_NoThirst` | Reduces the natural thirst increase rate by 100%. Skif’s vanilla 2.1 rate is already zero. |
| No Radiation | `ZoneIndexer_NoRadiation` | Adds 100 absolute radiation protection while enabled. It has no effect that directly changes Skif’s existing dose. |

The installed 2.1 `EffectPrototypes.cfg` uses recoil and dispersion effects in Skif’s sleepiness condition at lines 26164 and 26176. It defines `ProtectionAbsoluteRadiation9` at line 2942 and percentage-based hunger regeneration at line 6907. The hunger effect inherits the named `AddRegenHungerPoints` record. Thirst uses the explicit `EEffectType::RegenThirstPoints` type found in the retail executable. The player record in `ObjPrototypes.cfg` sets hunger regeneration to 0.015 and thirst regeneration to 0.0.

The highest stock `RadioactivityValue` in `CoreVariables.cfg` is 100. The `Deadly` and `RadBlock` presets also apply `RadBlockFieldDamage`, a separate damage effect with `ShouldIgnoreArmor=true`. The degree of protection against field exposure, artifacts and scripted damage needs separate gameplay checks.

Apply each using `XApplyEffectOnPlayer <SID>`. Remove the same SID using `XRemoveEffectFromPlayer <SID>`. Each prototype sets `bIsPermanent=true` for explicit removal, `IsSaveable=false` to exclude the effect from serialization, and `KeepNew` for duplicate resolution. [Apply declaration](https://github.com/Kein/Stalker2/blob/87683a0202c624361951414cbacb34ab0f73d6f2/Source/Stalker2/Public/CustomConsoleManagerRK.h#L138) · [Remove declaration](https://github.com/Kein/Stalker2/blob/87683a0202c624361951414cbacb34ab0f73d6f2/Source/Stalker2/Public/CustomConsoleManagerMH.h#L37)

`python tests/effects_test.py` passed. The builder reopens the candidate PAK and compares all extracted files byte-for-byte with their sources. The accompanying `build/effects/ZoneIndexer_Effects_P.json` records their hashes and the package hash for ZIP assembly. The weapon timing build has PAK SHA-256 `2021747dbcfe965d61bcfeb8e60146afd848a490bfc43a90aa3b005cc65501ef`. The earlier Player build used PAK `67e39ef6ef42cbf742924819d11236b207e512f92686cffc41fa1fe01d29d8bf`.

Retail checks pending at handoff include the actual recoil and dispersion across equipped weapons, possible residual pellet or camera motion, radiation under continuous exposure, rates under a mod that adds thirst gain, and removal after disable or save/load. The effect names and package contents establish the configuration. They do not establish the result of the game’s stat calculations.

## Weapons & Ballistics

The build generates six private effect records per control, one for each non-neutral step. At 1× the runtime removes the control’s effect. All 24 records inherit the matching stock effect, override both magnitude bounds with the same percentage and set `IsSaveable=false`. For reload speed the duration change is `100 / speed_multiplier − 100` percent. For ADS duration and draw or holster speed the percentage is `100 × (multiplier − 1)`. The game combines the weapon, equipped upgrades and player modifiers. Retail timings · Native ownership

## Attachments artwork

The 256 × 256 [scope badge](source/ui/AttachmentScope.png) uses the flared hood, raised turret and open mount of the in-game Western 4× scope. Its two colors come from the Weapons and Armor badges in the supplied 1440p retail screenshot. The game imports the PNG into one cached `UImage` using `UKismetRenderingLibrary::ImportFileAsTexture2D`. The comparison at 1440p composites the authored badge beside the user’s captured stock icons. The new icon still needs a retail visual check.

The [editable artwork](source/ui/AttachmentScope.svg) uses an SVG mask for the clearance around the scope and the open detail inside it. The PNG is included in source so standard mod builds only need repak and Python. To regenerate after editing the artwork, run these from the project directory with librsvg and Pillow installed.

```sh
rsvg-convert -w 1024 -h 1024 source/ui/AttachmentScope.svg -o /tmp/zone-indexer-scope-1024.png
python -c "from PIL import Image; Image.open('/tmp/zone-indexer-scope-1024.png').convert('RGBA').resize((256,256), Image.Resampling.LANCZOS).save('source/ui/AttachmentScope.png', optimize=True)"
```
