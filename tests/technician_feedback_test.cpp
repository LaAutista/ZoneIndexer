// Reentrant UI callbacks may replace the selected model, recycle slots, or close the PDA.
#include <array>
#include <cassert>
#include <cstring>
#include <cwchar>
#include <vector>
using byte = unsigned char;
struct Property { int offset; int GetOffset_Internal() const { return offset; } };
struct UObject {
    std::array<byte, 0x600> bytes{};
    Property* GetPropertyByNameInChain(const wchar_t* name) {
        static Property sections{0x100}, slots{0x110};
        if (!std::wcscmp(name, L"SectionWidgetsArray")) return &sections;
        if (!std::wcscmp(name, L"Slots")) return &slots;
        return nullptr;
    }
};
static byte* game = nullptr;
template<class T> static T field(const void* object, unsigned offset) {
    T result;
    std::memcpy(&result, static_cast<const byte*>(object) + offset, sizeof result);
    return result;
}
template<class T> static void put(void* object, unsigned offset, T value) {
    std::memcpy(static_cast<byte*>(object) + offset, &value, sizeof value);
}
#include "../native/technician/upgrade.hpp"
#include "../native/technician/feedback.hpp"

struct Fixture {
    UObject menu, section, clicked, sibling;
    UObject* sections[1]{&section};
    UObject* slots[2]{&clicked, &sibling};
    int model{};
    void* component{&model};
    int state{2};
    enum Step { Slot, Preview, Details, Stats, Select, Sound, RepairIcon };
    std::vector<Step> steps;
    int sound{}, interrupt{-1};
    bool weapon{};
    enum Change { Rebind, Recycle, Detach, PaidMode, Destroy, ReplaceComponent } change = Rebind;
    Fixture() {
        using technician_upgrade::Widgets;
        put(&menu, 0x100, Widgets{sections, 1, 1});
        put(&section, 0x110, Widgets{slots, 2, 2});
        put(&menu, 0x588, &model);
        put(&clicked, 0x370, -123);
        put(&sibling, 0x370, 200);
    }
    void step(Step step) {
        steps.push_back(step);
        if (static_cast<int>(steps.size()) != interrupt) return;
        switch (change) {
        case Rebind: put<void*>(&menu, 0x588, nullptr); break;
        case Recycle: put(&clicked, 0x370, 57); break;
        case Detach:  slots[0] = nullptr; break;
        case PaidMode: put(&menu, 0x541, byte{1}); break;
        case Destroy: put(&menu, 8, 0x40000000u); break;
        case ReplaceComponent: component = nullptr; break;
        }
    }
};
static Fixture* active;
struct Spy {
    static void* itemOf(void*) { return active->component; }
    static void* conditionOf(void*) { return active->component; }
    static int availability(UObject* menu, void* model, int sid) {
        assert(menu == &active->menu && model == &active->model);
        return sid == -123 ? active->state : 0;
    }
    static void drawSlot(UObject* slot, int state) {
        assert(slot == &active->clicked && state == active->state);
        put(slot, 0x3d8, state);
        active->step(Fixture::Slot);
    }
    static void preview(UObject*, void*) { active->step(Fixture::Preview); }
    static void details(UObject* menu, void* model, int sid) {
        assert(menu==&active->menu && model==&active->model && sid==-123);
        active->step(Fixture::Details);
    }
    static bool isWeapon(void* model) { assert(model == &active->model); return active->weapon; }
    static void hideDamageIcon(UObject*) { active->step(Fixture::RepairIcon); }
    static void stats(UObject*, void*) { active->step(Fixture::Stats); }
    static void select(UObject*, UObject* slot) {
        assert(slot == &active->clicked);
        active->step(Fixture::Select);
    }
    static void sound(int event) {
        active->sound = event;
        active->step(Fixture::Sound);
    }
};
static void exercise(Fixture& f, bool module, int result) {
    active = &f;
    technician_feedback::present<Spy>({&f.menu, &f.clicked, &f.model, -123}, module, result);
}
int main() {
    // The actual retail entry points are disabled in the absence of the supported game image.
    bool changedModule = false;
    assert(change(nullptr, nullptr, changedModule) == -1);
    upgradeFeedback(nullptr, nullptr, nullptr, false, 1);
    repairFeedback(nullptr, nullptr, 3);
    std::array<byte, 0x200a8> pool{};
    std::array<byte, 0x80> chunk{};
    constexpr char16_t title[]=u"TestUpgrade";
    put(pool.data(),0x20090,chunk.data());
    put(pool.data(),0,chunk.data());
    put(chunk.data(),0x20,title);
    put(chunk.data(),0x28,static_cast<int>(sizeof(title)/sizeof(*title)));
    assert(technician_feedback::sidEntry(pool.data(),-2)==chunk.data()+0x20);
    assert(technician_feedback::sidEntry(pool.data(),1)==chunk.data()+0x20);
    assert(!technician_feedback::sidEntry(pool.data(),0));
    assert(!technician_feedback::sidEntry(pool.data(),0x400));
    assert(!technician_feedback::sidEntry(pool.data(),0x1000000));
    put(chunk.data(),0x28,257);
    assert(!technician_feedback::sidEntry(pool.data(),1));
    for (bool module : {false, true}) for (int result : {-3, 0, 1, 2, 3}) {
        Fixture f;
        f.state = !module ? 2 : result == 2 ? 7 : 6;
        exercise(f, module, result);
        if (result == 1 || (result == 2 && module)) {
            assert((f.steps == std::vector<Fixture::Step>{
                Fixture::Slot, Fixture::Preview, Fixture::Details, Fixture::Select, Fixture::Sound}));
            assert(f.sound == (result == 2 ? 26 : module ? 27 : 23));
        } else assert(f.steps.empty());
    }
    for (auto mutation : {Fixture::Rebind, Fixture::Recycle, Fixture::Detach, Fixture::PaidMode,
                          Fixture::Destroy, Fixture::ReplaceComponent}) {
        for (int step = 1; step <= 4; ++step) {
            Fixture f;
            f.change = mutation;
            f.interrupt = step;
            exercise(f, false, 1);
            assert(static_cast<int>(f.steps.size()) == step && f.sound == 0);
        }
    }
    for (int result : {-3, -2, 2, 3}) for (bool weapon : {false, true}) {
        Fixture f;
        active = &f;
        f.weapon = weapon;
        technician_feedback::presentRepair<Spy>(&f.menu, &f.model, result);
        if (result == 3) {
            assert((f.steps == std::vector<Fixture::Step>{Fixture::RepairIcon, Fixture::Stats, Fixture::Sound}));
            assert(f.sound == (weapon ? 25 : 24));
        } else assert(f.steps.empty());
    }
    for (auto mutation : {Fixture::Rebind, Fixture::PaidMode, Fixture::Destroy,
                          Fixture::ReplaceComponent}) for (int step : {1, 2}) {
        Fixture f;
        active = &f;
        f.change = mutation;
        f.interrupt = step;
        technician_feedback::presentRepair<Spy>(&f.menu, &f.model, 3);
        assert(static_cast<int>(f.steps.size()) == step && f.sound == 0);
    }
}
