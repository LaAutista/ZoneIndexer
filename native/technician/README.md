# Selected-item helper

The packaged Win64 DLL has two Lua loader exports. The first checks the running retail and UE4SS builds and creates a UE4SS-owned coroutine. The second accepts operations only on that coroutine. It resolves the PDA menu and clicked slot by typed Unreal object paths. Each operation uses an exact-build internal game function on the selected model. The helper does not install a code hook or modify an executable image.

`selected.cpp` binds the worker to one exact game and loader pair through `retail.hpp`. `upgrade.hpp` and `repair.hpp` implement mutations and same-component readback. UE4SS supplies the Lua ABI, UObject resolution and the reflected panel arrays. Skif’s wallet getter returns a float. The calling Lua operation requires a finite, nonnegative balance below 16,777,216 so a one-coupon debit is distinguishable. A confirmed item change with a changed wallet is reported as such.

`capabilities.json` records offline inspection of retail and loader binaries. The C++ fixtures run the same transaction code against bounded synthetic item and widget models. They exercise duplicate items, reference lifetimes, direction of a module change, condition verification and session changes during an operation. The feedback fixture exercises native event selection and loss of a selected item during refresh. The Disposal fixtures cover the typed container lifecycle and the engine weak reference that invalidates its identity on removal. Live acceptance of the combined build remains outstanding. [Installation and acceptance](../../TECHNICIAN.md)

```sh
clang++ -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined tests/technician_repair_test.cpp -o /tmp/zone-indexer-repair-test
/tmp/zone-indexer-repair-test
clang++ -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined tests/technician_upgrade_test.cpp -o /tmp/zone-indexer-upgrade-test
/tmp/zone-indexer-upgrade-test
```

## Checking the two retail layouts

The loader recognizes the original Steam 26123434 and updated 27328483
executables with the existing UE4SS build. Other combinations stop before
worker creation. The image identifier, age, size and timestamp must agree.
References in the earlier evidence use the original addresses.

Run the following from the Zone Indexer directory with Python 3.11 or newer,
`pefile`, Capstone 5 and the corresponding local binaries.

```sh
python3 -B tools/check_retail_layout.py "$EXE_26123434" "$EXE_27328483" "$UE4SS_DLL"
clang++ -std=c++17 -Wall -Wextra -Werror -fsanitize=address,undefined tests/technician_retail_test.cpp -o /tmp/zone-indexer-retail-test
/tmp/zone-indexer-retail-test
```

The file check pins all three SHA-256 values. The December 14 comparison
matched 30 function bodies and 23 supporting routines after normalizing
RIP-relative and external branch displacements. It compared 237 references
to the declared targets, including all nine data locations. The reference
table resolves the two remaining virtual methods. This covers 39 distinct
bindings. No running process is needed. The comparison does not establish
that every external callee, game object or UI behaves identically.
