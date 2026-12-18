// Called on the game thread after the owning PDA page was verified.
#pragma once
#include "retail.hpp"

namespace technician_repair {
using ComponentOf = void* (*)(void*);
using ReadCondition = float (*)(void*);
using RestoreCondition = void (*)(void*);

static float normalizedCondition(void* component) {
    const void* methods = field<const void*>(component, 0);
    // This is the normalized getter used by the stock repair affordability/condition check.
    auto getter = methods ? field<ReadCondition>(methods, sizeof(void*)) : nullptr;
    return getter ? getter(component) : -1.0f;
}

static int run(UObject* menu, ComponentOf componentOf, ReadCondition read, RestoreCondition restore) {
    if (!menu || field<byte>(menu, 0x541) != 0) return -1;
    void* selected = field<void*>(menu, 0x588);
    if (!selected) return -1;
    void* component = componentOf(selected);
    if (!component) return -1;
    const float before = read(component);
    if (before == 1.0f) return -2;
    if (!(before >= 0.0f && before < 1.0f)) return -1;
    restore(component);
    if (field<byte>(menu, 0x541) != 0 || field<void*>(menu, 0x588) != selected
        || componentOf(selected) != component || read(component) != 1.0f) return -3;
    return 3;
}
}

static int repair(UObject* menu) {
    using namespace technician_repair;
    if (!game) return -1;
    // The stock paid repair and XRepairCurrentWeapon both obtain this component and use this
    // operation. Only the stock paid handler goes on to debit the owner after the operation.
    return run(menu, reinterpret_cast<ComponentOf>(game + technician_retail::active->componentOf), normalizedCondition,
               reinterpret_cast<RestoreCondition>(game + technician_retail::active->restoreCondition));
}
