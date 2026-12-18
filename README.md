# Zone Indexer

An in-game toolkit for S.T.A.L.K.E.R. 2: Heart of Chornobyl, opened with **Shift+Z**. It has an item browser and spawner, a list of attachments that fit the selected weapon, the personal stash from anywhere, a disposal bin, a free Technician bench, cheats, player and weapon tuning, and weather and time-of-day controls.

> **Beta.** Gameplay testing is still in progress. Expect rough edges.

Players: download the packaged mod from Nexus Mods. This repository is the source, for anyone who wants to fix, extend or learn from it.

## Layout

| Path | What it is |
| --- | --- |
| `runtime/` | The UE4SS Lua mod (`main.lua` is the entry point). `runtime/data/items.lua` is the generated item catalog. |
| `native/technician/` | C++ source for `ZoneIndexerSelected.dll`, the Win64 helper behind Technician, Skif's Stash and Disposal. See [TECHNICIAN.md](TECHNICIAN.md). |
| `source/effects/`, `source/ui/` | Effect prototypes for the cheat toggles and weapon timing, plus the attachment badge art. See [EFFECTS.md](EFFECTS.md). |
| `tools/` | Builders for the catalog, effects PAK, native helper and release ZIP. |
| `manager/` | Mod-manager discovery used when rebuilding the catalog. See [CATALOG.md](CATALOG.md). |
| `tests/` | Offline Lua, Python and C++ tests. |

## Build

You need Python 3, Lua 5.4, [repak 0.2.3](https://github.com/trumank/repak/releases/tag/v0.2.3) and an LLVM toolchain that can target Windows (`clang`, `lld-link`).

```sh
python3 tools/build_technician.py /path/to/ue4ss/UE4SS.dll   # native helper
python3 tools/effects.py --repak /path/to/repak               # effects PAK
python3 tools/package.py                                       # build/ZoneIndexer.zip
```

The native helper is tied to exact builds. It checks the PE identity of the game executable (Steam builds 27328483 and 26123434) and of UE4SS from [iDek9x's UE4SS for 2.1.0](https://www.nexusmods.com/stalker2heartofchornobyl/mods/2810). `build_technician.py` refuses any other `UE4SS.dll`. Supporting another game or UE4SS build means updating the addresses and identities in `native/technician/retail.hpp` and `capabilities.json`.

The release ZIP's root is the game's `Stalker2/` data folder (`Binaries/` and `Content/`). Mod managers and manual installs both use it as-is.

## Test

```sh
for t in tests/*_test.lua; do lua "$t" || exit 1; done
python3 -m unittest discover -s tests -p '*_test.py'
for c in tests/*_test.cpp; do clang++ -std=c++20 -I native/technician -o /tmp/zi-test "$c" && /tmp/zi-test || exit 1; done
```

These tests check logic offline. They don't prove in-game behavior.

## Rebuilding the catalog

The shipped catalog was generated from one installation, which included several popular item mods. Modded entries only spawn when that mod is installed. To build a catalog for another setup, follow [CATALOG.md](CATALOG.md).

## Contributing

Issues and pull requests are welcome. Please say which game build, UE4SS build and mod list you tested on, and whether the change was tried in game.

## Credits

Built with AI coding assistants (OpenAI Codex and Anthropic Claude), directed and tested by the project owner. Thanks to the [RE-UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) team, iDek9x for the ready-to-use UE4SS package, Unrestricted Equipment Upgrades (the behavior reference for the Technician), and [stalker2-send-to-stash](https://github.com/tinbtb/stalker2-send-to-stash) for its personal stash research.

This is an unofficial fan project, not affiliated with GSC Game World. S.T.A.L.K.E.R. 2 and its assets belong to their owners. The item names and asset paths in the catalog only reference the installed game.

## License

[MIT](LICENSE)
