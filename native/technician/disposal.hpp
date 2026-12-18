// Zone Indexer Disposal bin (reference addresses from Steam 26123434): a model-only item container with no world
// actor, created exactly the way the game creates Skif's personal stash and the two trade carts
// (manager init 0x146b44c36; see evidence/disposal.md). The bin's identity never leaves this file for
// a destructive purpose: Lua receives the UID only to open and recognise the native transfer screen,
// and every other operation works on the handle kept here.
//
// Include after stash.hpp. Requires `field<T>` and `byte` from the including file.
#pragma once

namespace technician_disposal {
constexpr unsigned classMask = 0xf8000000, containerClass = 0x38000000;

struct Operations {
    const void* store;                                   // 0x142602eba(): owner of the pools
    unsigned personalStash;                              // live UID of Skif's stash, 0 if unknown
    const void* defaultPosition;                         // 0x149fa52f0: "no world placement"
    const int* stashSid;                                 // 0x14b0f6ee8: the PlayerStash prototype SID
    void (*initScratch)(void*);                          // 0x1425b71e2
    void (*freeScratch)(void*);                          // 0x1421703b6
    void* (*createStash)(const void*, const void*, void*, const int*, const int*, const int*); // 0x146bab346
    bool (*read)(unsigned long long, void*, unsigned);   // checked memory read
    void (*destroyContainer)(const void*, void*);        // 0x140826078(store, entry): the stock destructor
    unsigned protectedUids[3];                           // Skif's stash and the two trade carts
    void* manager;                                       // [0x14a2c85f8]: the storage manager singleton
    void (*takeAll)(void*, unsigned, unsigned, bool);    // 0x14101f766(manager, source, destination, true)
};

struct Bin { unsigned uid; const void* store; unsigned long long entry; };

// Address of the live pool entry for `uid`, or 0. Same walk the game does: 0x800 entries per block.
static unsigned long long entryOf(const Operations& op, unsigned uid) {
    if ((uid & classMask) != containerClass || !op.store) return 0;
    unsigned index = uid & ~classMask;
    if (index >= 0x20000) return 0;
    auto block = reinterpret_cast<unsigned long long>(op.store) + 0x4db070;
    while (index >= 0x800) {
        unsigned long long next = 0;
        if (!op.read(block, &next, sizeof(next)) || !next) return 0;
        block = next;
        index -= 0x800;
    }
    const auto entry = block + 0x10 + static_cast<unsigned long long>(index) * 0x1d0;
    unsigned actual = 0;
    byte flags = 0;
    // A freed slot keeps its UID, so the UID alone proves nothing: the entry must be live (bit 0x10 of
    // the flag byte at +0xc) and not already being destroyed (bit 0x20, set by the stock destructor).
    if (!op.read(entry + 8, &actual, sizeof(actual)) || actual != uid) return 0;
    if (!op.read(entry + 0xc, &flags, sizeof(flags)) || !(flags & 0x10) || (flags & 0x20)) return 0;
    return entry;
}

static bool isProtected(const Operations& op, unsigned uid) {
    if (!uid || uid == op.personalStash) return true;
    for (unsigned other : op.protectedUids) if (uid == other) return true;
    return false;
}

// The bin as this file made it: live at the remembered entry, a Stash-type container with no world
// object, and not one of the game's own containers.
static unsigned long long ownEntry(const Operations& op, const Bin& bin) {
    if (!bin.uid || !bin.entry || bin.store != op.store || isProtected(op, bin.uid)) return 0;
    const auto entry = entryOf(op, bin.uid);
    int type = 0, object = -1;
    if (!entry || entry != bin.entry) return 0;
    if (!op.read(entry + 0xdc, &type, sizeof(type)) || type != 3) return 0;
    if (!op.read(entry + 0x54, &object, sizeof(object)) || object != 0) return 0;
    return entry;
}

// Items currently in the bin (the entry's +0x110 list count), or -1 when the bin is not usable.
static int count(const Operations& op, const Bin& bin) {
    const auto entry = ownEntry(op, bin);
    int items = -1;
    if (!entry || !op.read(entry + 0x118, &items, sizeof(items)) || items < 0 || items > 0x10000) return -1;
    return items;
}

// The session's bin: the existing one while it is still live in this store, otherwise a new empty one.
// Returns its UID, or a negative code. Refuses unless Skif's own stash is known, so the two can never
// be confused, and refuses any result it cannot read back as a fresh empty container.
static int create(const Operations& op, Bin& bin) {
    if (!op.store || !op.personalStash) return -1;
    if (count(op, bin) >= 0) return static_cast<int>(bin.uid);
    bin = {};
    alignas(16) byte scratch[32] = {};
    int type = 3, zero = 0;                              // EItemContainerType::Stash
    op.initScratch(scratch);
    void* entry = op.createStash(op.store, op.defaultPosition, scratch, op.stashSid, &type, &zero);
    op.freeScratch(scratch);
    if (!entry) return -2;
    const unsigned uid = field<unsigned>(entry, 8);
    if ((uid & classMask) != containerClass || isProtected(op, uid)) return -3;
    Bin made{uid, op.store, reinterpret_cast<unsigned long long>(entry)};
    if (!ownEntry(op, made)) return -3;
    if (count(op, made) != 0) return -4;                 // a new bin must be empty
    bin = made;
    return static_cast<int>(uid);
}

// Item pool entry for an item UID (store + 0x453060, 0x1000 entries of 0x88 bytes per block), or 0.
static unsigned long long itemEntry(const Operations& op, unsigned uid) {
    if ((uid & classMask) != 0x30000000) return 0;
    unsigned index = uid & ~classMask;
    if (index >= 0x200000) return 0;
    auto block = reinterpret_cast<unsigned long long>(op.store) + 0x453060;
    while (index >= 0x1000) {
        unsigned long long next = 0;
        if (!op.read(block, &next, sizeof(next)) || !next) return 0;
        block = next;
        index -= 0x1000;
    }
    return block + 0x10 + static_cast<unsigned long long>(index) * 0x88;
}

// Destroys the bin and everything still in it with the game's own container destructor, once.
// The stock routine walks only this container's item list, unlinks and retires each item, drops the
// container from the store's maps and returns its slot. Before calling it, every listed item must
// read back as the item it claims to be and name this bin as its owner; one foreign item refuses the
// whole operation. Returns 1 when the bin is gone afterwards, otherwise a negative code.
static int destroy(const Operations& op, Bin& bin) {
    const auto entry = ownEntry(op, bin);
    if (!entry) { bin = {}; return -1; }
    const int items = count(op, bin);
    unsigned long long list = 0;
    if (items < 0 || !op.read(entry + 0x110, &list, sizeof(list)) || (items && !list)) return -2;
    for (int i = 0; i < items; ++i) {
        unsigned item = 0, actual = 0;
        unsigned long long owner = 0;
        if (!op.read(list + static_cast<unsigned long long>(i) * 16, &item, sizeof(item))) return -2;
        if (item > 0xffffffefu) continue;                // vacated list record, skipped by the game too
        const auto record = itemEntry(op, item);
        if (!record || !op.read(record + 8, &actual, sizeof(actual)) || actual != item) return -6;
        byte flags = 0;
        if (!op.read(record + 0xc, &flags, sizeof(flags)) || (flags & 0x30) != 0x10) return -6;
        if (!op.read(record + 0x20, &owner, sizeof(owner)) || owner != entry) return -6;
    }
    const Bin doomed = bin;
    bin = {};                                            // one shot, whatever happens next
    op.destroyContainer(op.store, reinterpret_cast<void*>(entry));
    return entryOf(op, doomed.uid) == 0 ? 1 : -7;
}

// Hands everything in the bin back to the player with the game's own Take All, for endings that are
// not a disposal (the transfer screen was switched to another container). `inventory` is the player's
// inventory container UID as the stock Take All reads it from the visible inventory view; it must be a
// live Inventory-type container other than the bin. Returns what is still in the bin (0 = all returned).
static int giveBack(const Operations& op, const Bin& bin, unsigned inventory) {
    if (!ownEntry(op, bin) || !op.manager) return -1;
    const auto destination = entryOf(op, inventory);
    int type = 0;
    if (!destination || inventory == bin.uid || isProtected(op, inventory)) return -3;
    if (!op.read(destination + 0xdc, &type, sizeof(type)) || type != 1) return -3;
    if (count(op, bin) > 0) op.takeAll(op.manager, bin.uid, inventory, true);
    return count(op, bin);
}

// Bit 0: a bin can be created. Bit 1: the bin and its contents can be destroyed.
static int capabilities(const Operations& op) {
    return op.store && op.personalStash ? 3 : 0;
}
}

#ifdef ZONE_INDEXER_DISPOSAL_GLUE
// Dispatcher glue for selected.cpp. Ops take no arguments; the handle lives here.
//   10 create or reuse the bin  -> UID, or negative
//   11 item count in the bin    -> count, or -1
//   12 destroy the bin and its contents -> 1, or negative (nothing destroyed unless 1 or -7)
//   13 capabilities bitmask
//   14 forget the bin (session change): nothing is destroyed
//   15 give the bin's contents back to the player (needs the visible InventoryNew view) -> items left
static technician_disposal::Bin disposalBin;
static void disposalReset() { disposalBin = {}; }
static int disposal(integer op, UObject* view = nullptr) {
    using namespace technician_disposal;
    if (!game) return -1;
    if (op == 14) { disposalReset(); return 1; }
    using Store = const void* (*)();
    unsigned carts[2] = {};
    if (auto manager = field<byte*>(game, technician_retail::active->storageManager)) {
        readStashField(reinterpret_cast<unsigned long long>(manager) + 0x78, &carts[0], sizeof(carts[0]));
        readStashField(reinterpret_cast<unsigned long long>(manager) + 0x7c, &carts[1], sizeof(carts[1]));
    }
    const unsigned personal = personalStashUID();
    const Operations ops{
        reinterpret_cast<Store>(game + technician_retail::active->store)(),
        personal,
        game + technician_retail::active->defaultPosition,
        reinterpret_cast<const int*>(game + technician_retail::active->stashSid),
        reinterpret_cast<decltype(Operations::initScratch)>(game + technician_retail::active->initScratch),
        reinterpret_cast<decltype(Operations::freeScratch)>(game + technician_retail::active->freeScratch),
        reinterpret_cast<decltype(Operations::createStash)>(game + technician_retail::active->createStash),
        readStashField,
        reinterpret_cast<decltype(Operations::destroyContainer)>(game + technician_retail::active->destroyContainer),
        {personal, carts[0], carts[1]},
        field<void*>(game, technician_retail::active->storageManager),
        reinterpret_cast<decltype(Operations::takeAll)>(game + technician_retail::active->takeAll),
    };
    if (op == 15) {
        // The stock Take All (0x142ef5197): owner = view->vtable[0x5a0 / 8](view); UID at [[owner + 0x1c0] + 8].
        if (!view) return -1;
        using Owner = void* (*)(void*);
        const auto table = field<const void*>(view, 0);
        const auto ownerOf = table ? field<Owner>(table, 0x5a0) : nullptr;
        void* owner = ownerOf ? ownerOf(view) : nullptr;
        unsigned long long record = 0;
        unsigned inventory = 0;
        if (!owner || !readStashField(reinterpret_cast<unsigned long long>(owner) + 0x1c0, &record, sizeof(record)) ||
            !record || !readStashField(record + 8, &inventory, sizeof(inventory))) return -1;
        return giveBack(ops, disposalBin, inventory);
    }
    if (op == 10) return create(ops, disposalBin);
    if (op == 11) return count(ops, disposalBin);
    if (op == 12) return destroy(ops, disposalBin);
    if (op == 13) return capabilities(ops);
    return -1;
}
#endif
