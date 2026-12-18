// Exercises the production selection/readback logic without a running game.
#include <array>
#include <cassert>
#include <cstring>
#include <limits>
using byte = unsigned char;
struct UObject { std::array<byte, 0x590> storage{}; };
static byte* game = nullptr;

template<class T> static T field(const void* obj, unsigned offset) {
    T value;
    std::memcpy(&value, static_cast<const byte*>(obj)+offset, sizeof(T));
    return value;
}
#include "../native/technician/repair.hpp"

struct Item { float condition; };
static UObject menu;
static Item first{}, other{};
static Item* live;
static int writes;
enum After { Apply, NoChange, ReplaceSelection, ReplaceComponent, ChangeMode };
static After after;

static void select(Item* item) {
    std::memcpy(menu.storage.data()+0x588, &item, sizeof(item));
}
static void* lookup(void*) { return live; }
static float condition(void* item) { return static_cast<Item*>(item)->condition; }
static void restore(void* ptr) {
    ++writes;
    auto* item = static_cast<Item*>(ptr);
    if (after != NoChange) item->condition = 1.0f;
    if (after == ReplaceSelection) select(&other);
    if (after == ReplaceComponent) live = &other;
    if (after == ChangeMode) menu.storage[0x541] = 1;
}
static int attempt() { return technician_repair::run(&menu, lookup, condition, restore); }
static void reset(float value) {
    menu = {}; live = &first; first.condition=value; other.condition=0.19f;
    writes = 0; after = Apply; select(&first);
}
int main() {
    reset(0.0f);
    assert(repair(&menu) == -1);
    assert(attempt() == 3 && writes == 1 && first.condition == 1.0f && other.condition == 0.19f);
    assert(attempt() == -2 && writes == 1);
    reset(0.785f); menu.storage[0x541] = 1; assert(attempt() == -1 && writes == 0);
    reset(0.1f); select(nullptr); assert(attempt() == -1 && writes == 0);
    reset(0.1f); live=nullptr; assert(attempt() == -1 && writes == 0);
    for (float value : {-1.0f, 1.3f, std::numeric_limits<float>::quiet_NaN()}) {
        reset(value); assert(attempt() == -1 && writes == 0);
    }
    for (After change : {NoChange, ReplaceSelection, ReplaceComponent, ChangeMode}) {
        reset(0.785f); after = change; assert(attempt() == -3 && writes == 1);
    }
    // Construct the same virtual read shape as the stock interface and verify its second entry.
    technician_repair::ReadCondition table[] = {nullptr, [](void*) -> float { return 0.42f; }};
    const auto* vtable = &table[0]; assert(technician_repair::normalizedCondition(&vtable)==0.42f);
}
