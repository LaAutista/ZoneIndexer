// The camp storage manager holds Skif's persistent container ID. Match the ID in the
// live storage pool before giving it to UIManagerEx.OnOpenLootMenu on the game thread.
template<class Read>
static unsigned personalStashRecord(unsigned uid, const void* store, Read read) {
    constexpr unsigned classMask = 0xf8000000;
    if ((uid & classMask) != 0x38000000 || !store) return 0;
    unsigned index = uid & ~classMask;
    auto block = reinterpret_cast<unsigned long long>(store) + 0x4db070;
    // Normal saves use a small number of blocks. Bound traversal for a damaged ID.
    if (index >= 0x20000) return 0;
    while (index >= 0x800) {
        unsigned long long next = 0;
        if (!read(block, &next, sizeof(next)) || !next) return 0;
        block = next;
        index -= 0x800;
    }
    unsigned actual = 0;
    return read(block + 0x18 + index * 0x1d0, &actual, sizeof(actual)) && actual == uid ? uid : 0;
}
