// Exercises the Disposal bin logic against a fake container pool and item pool. No game needed.
#include <cassert>
#include <cstring>
#include <vector>
using byte = unsigned char;
template<class T> static T field(const void* obj, unsigned offset) {
    T value;
    std::memcpy(&value, static_cast<const byte*>(obj) + offset, sizeof(T));
    return value;
}
#include "../native/technician/disposal.hpp"
using namespace technician_disposal;

// One store: item pool header at +0x453060, container pool header at +0x4db070 (as in the game).
static std::vector<byte> storeMemory(0x4db070 + 0x10 + 0x800 * 0x1d0);
static std::vector<byte> secondBlock(0x10 + 0x800 * 0x1d0);
static std::vector<byte> itemBlock(0x10 + 0x1000 * 0x88);   // chained second item block
static std::vector<unsigned long long> lists(0x40);
static byte* slot(unsigned index) {
    return index < 0x800 ? storeMemory.data() + 0x4db070 + 0x10 + index * 0x1d0
                         : secondBlock.data() + 0x10 + (index - 0x800) * 0x1d0;
}
static byte* item(unsigned index) {
    return index < 0x1000 ? nullptr : itemBlock.data() + 0x10 + (index - 0x1000) * 0x88;
}
template<class T> static void poke(byte* at, T value) { std::memcpy(at, &value, sizeof(value)); }
static void put(unsigned index, unsigned uid, int items, int type = 3, byte flags = 0x10) {
    poke(slot(index) + 8, uid); poke(slot(index) + 0xc, flags);
    poke(slot(index) + 0xdc, type); poke(slot(index) + 0x54, 0);
    poke(slot(index) + 0x118, items);
}
// Gives container `index` a list of item UIDs; each item names `owner` as its container.
static void fill(unsigned index, std::vector<unsigned> uids, byte* owner) {
    static std::vector<std::vector<byte>> storage;
    storage.emplace_back(uids.size() * 16 + 16);
    for (size_t i = 0; i < uids.size(); ++i) {
        poke(storage.back().data() + i * 16, uids[i]);
        if (uids[i] <= 0xffffffefu) {
            byte* record = item(uids[i] & 0x7ffffff);
            poke(record + 8, uids[i]); poke(record + 0xc, byte{0x10});
            poke(record + 0x20, owner);
        }
    }
    poke(slot(index) + 0x110, storage.back().data());
    poke(slot(index) + 0x118, static_cast<int>(uids.size()));
}
static bool readable = true;
static bool read(unsigned long long address, void* out, unsigned size) {
    if (!readable) return false;
    std::memcpy(out, reinterpret_cast<const void*>(address), size);
    return true;
}
static int inits, frees, creates, nextIndex, madeItems, destroys, transfers;
static unsigned forcedUid;
static bool refuse, destructorWorks, transferWorks;
static void initScratch(void* p) { ++inits; std::memset(p, 0x5a, 16); }
static void freeScratch(void*) { ++frees; }
static const double noPlace[3] = {};
static const int stashSid = 77;
static int managerObject;
static void* createStash(const void* store, const void* pos, void* scratch, const int* sid, const int* type, const int* zero) {
    assert(store == storeMemory.data() && pos == noPlace && sid == &stashSid && *type == 3 && *zero == 0);
    assert(static_cast<byte*>(scratch)[0] == 0x5a);        // initialised by the game's own routine first
    ++creates;
    if (refuse) return nullptr;
    const unsigned uid = forcedUid ? forcedUid : (0x38000000u | static_cast<unsigned>(nextIndex));
    put(static_cast<unsigned>(nextIndex), uid, madeItems);
    return slot(static_cast<unsigned>(nextIndex));
}
static void destroyContainer(const void* store, void* entry) {
    assert(store == storeMemory.data());
    ++destroys;
    if (destructorWorks) poke(static_cast<byte*>(entry) + 0xc, static_cast<byte>(0)); // live bit cleared, UID kept
}
static void takeAll(void* manager, unsigned source, unsigned destination, bool flag) {
    assert(manager == &managerObject && flag && destination == 0x38000001);
    ++transfers;
    if (transferWorks) poke(slot(source & 0x7ffffff) + 0x118, 0);
}
static Operations ops(unsigned personal = 0x38000005) {
    return {storeMemory.data(), personal, noPlace, &stashSid, initScratch, freeScratch, createStash, read,
            destroyContainer, {personal, 0x38000006, 0x38000007}, &managerObject, takeAll};
}
static void reset() {
    std::fill(storeMemory.begin(), storeMemory.end(), 0);
    std::fill(secondBlock.begin(), secondBlock.end(), 0);
    std::fill(itemBlock.begin(), itemBlock.end(), 0);
    poke(storeMemory.data() + 0x4db070, secondBlock.data());
    poke(storeMemory.data() + 0x453060, itemBlock.data());
    inits = frees = creates = destroys = transfers = 0;
    nextIndex = 9; madeItems = 0; forcedUid = 0;
    refuse = false; readable = true; destructorWorks = transferWorks = true;
    put(1, 0x38000001, 20, 1);                             // the player's inventory
    put(5, 0x38000005, 12);                                // Skif's own stash, with items in it
    put(6, 0x38000006, 0, 4); put(7, 0x38000007, 0, 5);    // the trade carts
}

int main() {
    Bin bin{};
    // Created once, the stock way, and reused while it stays the same live entry.
    reset();
    assert(create(ops(), bin) == 0x38000009 && bin.uid == 0x38000009 && creates == 1 && inits == 1 && frees == 1);
    assert(bin.entry == reinterpret_cast<unsigned long long>(slot(9)) && count(ops(), bin) == 0);
    assert(create(ops(), bin) == 0x38000009 && creates == 1);
    assert(capabilities(ops()) == 3 && capabilities(ops(0)) == 0);
    // A bin in the second pool block is found through the block chain.
    reset(); bin = {}; nextIndex = 0x800 + 4;
    assert(create(ops(), bin) == static_cast<int>(0x38000804) && count(ops(), bin) == 0);
    // Skif's stash must be known first; the game's own containers can never be the bin.
    reset(); bin = {};
    assert(create(ops(0), bin) == -1 && creates == 0 && bin.uid == 0);
    for (unsigned own : {0x38000005u, 0x38000006u, 0x38000007u}) {
        reset(); bin = {}; forcedUid = own; nextIndex = static_cast<int>(own & 0xff);
        assert(create(ops(), bin) == -3 && bin.uid == 0);
        bin = {own, storeMemory.data(), reinterpret_cast<unsigned long long>(slot(own & 0xff))};
        assert(count(ops(), bin) == -1 && destroy(ops(), bin) == -1 && destroys == 0);
    }
    // Anything that does not read back as a fresh, empty, live, model-only Stash container is refused.
    reset(); bin = {}; refuse = true;
    assert(create(ops(), bin) == -2 && frees == 1 && bin.uid == 0);
    reset(); bin = {}; forcedUid = 0x30000009;
    assert(create(ops(), bin) == -3 && bin.uid == 0);
    reset(); bin = {}; madeItems = 2;
    assert(create(ops(), bin) == -4 && bin.uid == 0);
    reset(); bin = {};
    assert(create(ops(), bin) > 0);
    readable = false; assert(count(ops(), bin) == -1); readable = true;
    poke(slot(9) + 0xdc, 7); assert(count(ops(), bin) == -1);            // no longer a Stash
    poke(slot(9) + 0xdc, 3); poke(slot(9) + 0x54, 44); assert(count(ops(), bin) == -1);  // has a world object
    poke(slot(9) + 0x54, 0); assert(count(ops(), bin) == 0);
    // A freed slot keeps its UID: only the live bit says the bin is gone. A slot being destroyed is not ours either.
    poke(slot(9) + 0xc, static_cast<byte>(0)); assert(count(ops(), bin) == -1);
    poke(slot(9) + 0xc, static_cast<byte>(0x30)); assert(count(ops(), bin) == -1);
    // A lost handle is replaced by a new bin; a handle whose UID now sits at another entry is not ours.
    nextIndex = 12; assert(create(ops(), bin) == 0x3800000c && creates == 2);
    Bin moved{0x3800000c, storeMemory.data(), reinterpret_cast<unsigned long long>(slot(13))};
    assert(count(ops(), moved) == -1);

    // Destroy: every listed item must be itself and must name the bin as owner; then the stock destructor runs once.
    reset(); bin = {};
    assert(create(ops(), bin) > 0);
    fill(9, {0x30001000, 0xffffffff, 0x30001002}, slot(9));              // a vacated record in the middle
    assert(count(ops(), bin) == 3 && destroy(ops(), bin) == 1 && destroys == 1 && bin.uid == 0);
    assert(destroy(ops(), bin) == -1 && destroys == 1);                  // one shot
    // An empty bin is retired too.
    reset(); bin = {};
    assert(create(ops(), bin) > 0 && destroy(ops(), bin) == 1 && destroys == 1 && bin.uid == 0);
    // One item owned by another container, or not the item it claims to be: nothing is destroyed.
    reset(); bin = {};
    assert(create(ops(), bin) > 0);
    fill(9, {0x30001000, 0x30001001}, slot(9));
    poke(item(0x1001) + 0x20, slot(5));
    assert(destroy(ops(), bin) == -6 && destroys == 0 && bin.uid == 0x38000009);
    poke(item(0x1001) + 0x20, slot(9)); poke(item(0x1001) + 8, 0x30001007u);
    assert(destroy(ops(), bin) == -6 && destroys == 0);
    poke(item(0x1001) + 8, 0x30001001u);
    poke(item(0x1001) + 0xc, byte{0x30});
    assert(destroy(ops(), bin) == -6 && destroys == 0);
    fill(9, {0x38001000}, slot(9));
    assert(destroy(ops(), bin) == -6 && destroys == 0);
    fill(9, {0x30001001}, slot(9));
    // If the game's routine leaves the entry live, that is reported and the handle is dropped anyway.
    destructorWorks = false;
    assert(destroy(ops(), bin) == -7 && destroys == 1 && bin.uid == 0);

    // Give back: the game's Take All into the player's inventory, and only into an Inventory container.
    reset(); bin = {};
    assert(create(ops(), bin) > 0);
    fill(9, {0x30001000}, slot(9));
    assert(giveBack(ops(), bin, 0x38000005) == -3 && giveBack(ops(), bin, 0x38000009) == -3);
    assert(giveBack(ops(), bin, 0x3800000a) == -3 && giveBack(ops(), bin, 0x30000001) == -3 && transfers == 0);
    assert(giveBack(ops(), bin, 0x38000001) == 0 && transfers == 1 && destroys == 0);
    assert(giveBack(ops(), bin, 0x38000001) == 0 && transfers == 1);     // nothing left: no second call
    fill(9, {0x30001000}, slot(9)); transferWorks = false;
    assert(giveBack(ops(), bin, 0x38000001) == 1 && transfers == 2);     // reports what stayed behind
    Bin none{};
    assert(giveBack(ops(), none, 0x38000001) == -1);
    return 0;
}
