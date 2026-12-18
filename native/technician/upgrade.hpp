#pragma once
#include "retail.hpp"

namespace technician_upgrade {
struct Widgets { UObject** data; int count; int capacity; };
static_assert(sizeof(Widgets) == 16);

static Widgets widgets(UObject* object, const wchar_t* name, int limit) {
    auto property = object->GetPropertyByNameInChain(name);
    if (!property) return {};
    const int offset = property->GetOffset_Internal();
    if (offset < 0 || offset > 4096 || offset % alignof(void*) != 0) return {};
    const Widgets list = field<Widgets>(object, static_cast<unsigned>(offset));
    if (!list.data || list.count < 0 || list.count > limit || list.capacity < list.count) return {};
    return list;
}

static bool containsSlot(UObject* menu, UObject* slot) {
    const Widgets sections = widgets(menu, L"SectionWidgetsArray", 64);
    for (int i = 0; i < sections.count; ++i) {
        if (!sections.data[i]) continue;
        const Widgets slots = widgets(sections.data[i], L"Slots", 256);
        for (int j = 0; j < slots.count; ++j) if (slots.data[j] == slot) return true;
    }
    return false;
}

struct Operations {
    void* pool;
    void (*retain)(void*, int);
    void* (*itemOf)(void*);
    void* (*prototype)(int*);
    bool (*isModule)(void*);
    bool (*missing)(void*, int*);
    void (*setActive)(void*, void*, bool);
    const void* (*activeSet)(void*);
    const void* (*ownedSet)(void*);
    const void* (*requiredSet)(void*);
    int (*findSid)(const void*, int, const int*);
    void (*installUpgrade)(void*, int*, bool);
    void (*notifyInstalled)(int);
};

static int copySid(const Operations& op, int sid) {
    op.retain(op.pool, sid);
    return sid;
}
static bool isMissing(const Operations& op, void* item, int sid) {
    int owned = copySid(op, sid);
    return op.missing(item, &owned);
}

// Retail's upgrade handler visits live FSetElement<SID> records (12 bytes). Its sparse
// allocation flags have four inline words and a heap pointer for larger allocations.
template<class Visitor> static bool eachSid(const void* set, Visitor see) {
    if (!set) return false;
    const int count = field<int>(set, 8), capacity = field<int>(set, 12);
    const int bits = field<int>(set, 0x28), bitCapacity = field<int>(set, 0x2c);
    const int freeCount = field<int>(set, 0x34);
    if (count < 0 || count > capacity || bits != count || bits > bitCapacity ||
        freeCount < 0 || freeCount > count) return false;
    const auto entries = field<const int*>(set, 0);
    auto words = field<const unsigned*>(set, 0x20);
    if (!words) {
        if (bits > 128) return false;
        words = reinterpret_cast<const unsigned*>(static_cast<const byte*>(set) + 0x10);
    }
    if (count && !entries) return false;
    int visits = 0;
    for (int i = 0; i < count; ++i) {
        if (!(words[i / 32] & (1u << (i % 32)))) continue;
        const int sid = entries[3ull * static_cast<unsigned>(i)];
        if (!sid || !see(sid)) return false;
        ++visits;
    }
    return visits == count - freeCount;
}

static const void* itemSet(void* item, unsigned offset) {
    using GetSet = const void* (*)(void*);
    auto table = field<const void*>(item, 0);
    auto get = table ? field<GetSet>(table, offset) : nullptr;
    return get ? get(item) : nullptr;
}
static const void* activeSet(void* item) { return itemSet(item, 0x10); }
static const void* ownedSet(void* item) { return itemSet(item, 0x08); }

static int checkDependencies(const Operations& op, void* item, void* prototype, int sid, bool installing, bool reactivating) {
    if (installing) {
        bool hasRequirements = false, anyActive = false, allActive = true;
        const bool valid = eachSid(op.requiredSet(prototype), [&](int required) {
            hasRequirements = true;
            const bool active = !isMissing(op, item, required);
            anyActive |= active;
            allActive &= active;
            return true;
        });
        if (!valid) return -1;
        return !hasRequirements || (reactivating ? allActive : anyActive) ? 0 : -4;
    }
    // Stock rejects switching off a module if any active upgrade lists it as a prerequisite.
    bool needed = false, includesSelf = false;
    const void* active = op.activeSet(item);
    const bool valid = eachSid(active, [&](int installed) {
        int owned = copySid(op, installed);
        void* other = op.prototype(&owned);
        if (!other || field<int>(other, 0xc) != installed) return false;
        if (installed == sid) includesSelf = true;
        const void* required = op.requiredSet(other);
        if (!required) return false;
        if (op.findSid(required, sid, &sid) != -1) needed = true;
        return true;
    });
    if (!valid || !includesSelf) return -1;
    return needed ? -5 : 0;
}

static int run(const Operations& op, UObject* menu, UObject* slot, bool& changedModule) {
    if (!menu || !slot || field<byte>(menu, 0x541) || !containsSlot(menu, slot)) return -1;
    const byte availability = field<byte>(slot, 0x3d8);
    if (availability == 9) return -6; // EUpgradeAvailability::PreInstalled on this retail build.
    void* model = field<void*>(menu, 0x588);
    const int sid = field<int>(slot, 0x370); // Signed pooled SID. Only zero denotes no selection.
    if (!model || !sid) return -1;
    void* item = op.itemOf(model);
    if (!item) return -1;
    int owned = copySid(op, sid);
    void* prototype = op.prototype(&owned);
    if (!prototype || field<int>(prototype, 0xc) != sid) return -1;
    const bool module = op.isModule(prototype);
    const bool absent = isMissing(op, item, sid);
    if (!absent && !module) return -2;
    // The PDA can draw both active and inactive owned parts as Purchased. Its displayed
    // state cannot distinguish a first installation from reactivating an owned part.
    bool ownedModule = false;
    if (module) {
        const void* ownedParts = op.ownedSet(item);
        if (!ownedParts) return -1;
        ownedModule = op.findSid(ownedParts, sid, &sid) != -1;
        if (!absent && !ownedModule) return -1;
    }
    const int dependency = checkDependencies(op, item, prototype, sid, absent, ownedModule);
    if (dependency != 0) return dependency;
    if (!absent) {
        // Stock disables a purchased part and retains ownership; the console revert also removes ownership.
        op.setActive(item, prototype, false);
    } else {
        // Follow retail's empty InterchangeableUpgradePrototypeSIDs branch on the exact
        // selected item. Walking the original list here would disable another installed part.
        if (!ownedModule) {
            owned = copySid(op, sid);
            op.installUpgrade(item, &owned, !module);
        }
        if (module) op.setActive(item, prototype, true);
        if (!ownedModule) op.notifyInstalled(sid);
    }
    // Native events may rebind or rebuild the page. Do not inspect the previous slot here.
    if (field<byte>(menu, 0x541) || field<void*>(menu, 0x588) != model || op.itemOf(model) != item
        || isMissing(op, item, sid) == absent) return -3;
    changedModule = module;
    return absent ? 1 : 2;
}
}

// The stock install tail publishes the same SID variant for new upgrades and new parts.
// Use the retail publisher and its variant destructor, including moved-from variants.
static void notifyTechnicianInstall(int sid) {
    struct InstallEvent {
        int sid;
        byte payload[28];
        byte tag;
        byte padding[7];
        int kind;
        int tail;
    };
    static_assert(sizeof(InstallEvent) == 48);
    using Dispatch = void (*)(void*, InstallEvent*);
    using Destroy = void (*)(InstallEvent*);
    using Retain = void (*)(void*, int);
    auto bus = field<void*>(game, technician_retail::active->eventBus);
    if (!bus) return;
    InstallEvent event{sid, {}, 0x1d, {}, 0x49, 0};
    reinterpret_cast<Retain>(game + technician_retail::active->retainSid)(game + technician_retail::active->sidPool, sid);
    reinterpret_cast<Dispatch>(game + technician_retail::active->publish)(bus, &event);
    field<Destroy>(game + technician_retail::active->eventDestructors, event.tag * sizeof(void*))(&event);
}

static int change(UObject* menu, UObject* slot, bool& changedModule) {
    using namespace technician_upgrade;
    if (!game) return -1;
    const Operations op{
        game + technician_retail::active->sidPool,
        reinterpret_cast<decltype(Operations::retain)>(game + technician_retail::active->retainSid),
        reinterpret_cast<decltype(Operations::itemOf)>(game + technician_retail::active->itemOf),
        reinterpret_cast<decltype(Operations::prototype)>(game + technician_retail::active->prototype),
        reinterpret_cast<decltype(Operations::isModule)>(game + technician_retail::active->isModule),
        reinterpret_cast<decltype(Operations::missing)>(game + technician_retail::active->missing),
        reinterpret_cast<decltype(Operations::setActive)>(game + technician_retail::active->setActive),
        activeSet,
        ownedSet,
        reinterpret_cast<decltype(Operations::requiredSet)>(game + technician_retail::active->requiredSet),
        reinterpret_cast<decltype(Operations::findSid)>(game + technician_retail::active->findSid),
        reinterpret_cast<decltype(Operations::installUpgrade)>(game + technician_retail::active->installUpgrade),
        notifyTechnicianInstall
    };
    return run(op, menu, slot, changedModule);
}
