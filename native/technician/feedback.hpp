#pragma once

namespace technician_feedback {
using technician_upgrade::widgets;

static bool live(const void* object) {
    return object && !(field<unsigned>(object, 8) & 0x40018000u);
}

static bool sameModel(UObject* menu, void* model) {
    return model && live(menu) && !field<byte>(menu, 0x541) && field<void*>(menu, 0x588) == model;
}

static const void* sidEntry(const byte* pool, int sid) {
    if (!sid) return nullptr;
    const auto index=static_cast<unsigned>(sid<0 ? ~sid : sid);
    if (index>>10 >= 0x4000) return nullptr;
    const auto table=pool+(sid<0 ? 0x20090 : 0);
    const auto chunk=field<const byte*>(table,(index>>10)*8);
    if (!chunk) return nullptr;
    const auto entry=chunk+(index&0x3ff)*0x20;
    const auto length=field<int>(entry,8);
    return length>=2 && length<=256 && field<const void*>(entry,0) ? entry : nullptr;
}

struct Selection {
    UObject* menu;
    UObject* clicked;
    void* model;
    int sid;

    bool current() const {
        return sameModel(menu, model)
            && technician_upgrade::containsSlot(menu, clicked) && live(clicked) && field<int>(clicked, 0x370) == sid;
    }
};

struct Retail {
    static void* itemOf(void* model) {
        return reinterpret_cast<void* (*)(void*)>(game + technician_retail::active->itemOf)(model);
    }
    static void* conditionOf(void* model) {
        return reinterpret_cast<void* (*)(void*)>(game + technician_retail::active->componentOf)(model);
    }
    static int availability(UObject* menu, void* model, int sid) {
        using Retain = void (*)(void*, int);
        using Evaluate = int (*)(UObject*, int*, void*);
        auto retain = reinterpret_cast<Retain>(game + technician_retail::active->retainSid);
        retain(game + technician_retail::active->sidPool, sid);
        int owned = sid;
        // The PDA binding consumes its argument and distinguishes factory-installed parts (9).
        int value = reinterpret_cast<Evaluate>(game + technician_retail::active->evaluate)(menu, &owned, model);
        if (value != 2) return value;
        // The ordinary PDA represents purchased modules as Purchased. Show the technician's
        // on/off state using the same active-component query the transaction just verified.
        using Lookup = void* (*)(int*);
        using IsModule = bool (*)(void*);
        using Missing = bool (*)(void*, int*);
        retain(game + technician_retail::active->sidPool, sid);
        owned = sid;
        auto prototype = reinterpret_cast<Lookup>(game + technician_retail::active->prototype)(&owned);
        if (!prototype || !reinterpret_cast<IsModule>(game + technician_retail::active->isModule)(prototype)) return value;
        auto item = itemOf(model);
        if (!item) return value;
        retain(game + technician_retail::active->sidPool, sid);
        owned = sid;
        return reinterpret_cast<Missing>(game + technician_retail::active->missing)(item, &owned) ? 7 : 6;
    }

    static void drawSlot(UObject* slot, int state) {
        // Bound children consumed by the stock slot's state/brush update.
        if (!live(field<void*>(slot, 0x320)) || !live(field<void*>(slot, 0x330)) ||
            !live(field<void*>(slot, 0x340)) || !live(field<void*>(slot, 0x348)) ||
            !live(field<void*>(slot, 0x358))) return;
        using Update = void (*)(UObject*, int, bool);
        reinterpret_cast<Update>(game + technician_retail::active->updateSlot)(slot, state, false);
    }
    static void preview(UObject* menu, void* model) {
        auto image = field<void*>(menu, 0x450);
        if (live(image))
            reinterpret_cast<void (*)(void*, void*)>(game + technician_retail::active->preview)(image, model);
    }
    static void stats(UObject* menu, void* model) {
        auto tooltip = field<void*>(menu, 0x460);
        if (live(tooltip))
            reinterpret_cast<void (*)(void*, void*, void*)>(game + technician_retail::active->stats)(
                tooltip, model, reinterpret_cast<byte*>(menu) + 0x568);
    }
    static void details(UObject* menu, void* model, int sid) {
        auto property=menu->GetPropertyByNameInChain(L"UpgradeTooltipWidget");
        if (!property || property->GetOffset_Internal()!=0x470 || !live(field<void*>(menu,0x470)))
            return stats(menu,model);
        const auto entry=sidEntry(game+technician_retail::active->sidPool,sid);
        if (!entry) return stats(menu,model);
        // Stock confirmation 0x146cb380c passes this pooled SID string to refresh details and stats.
        constexpr byte signature[]={0x41,0x57,0x41,0x56,0x56,0x57,0x53,0x48,0x83,0xec,0x40,0x48,0x89,0xd7,0x48,0x89,0xce};
        const auto code=game+technician_retail::active->details;
        for (unsigned i=0;i<sizeof(signature);++i)
            if (code[i]!=signature[i]) return stats(menu,model);
        reinterpret_cast<void (*)(UObject*, const void*)>(code)(menu,entry);
    }
    static bool isWeapon(void* model) {
        return reinterpret_cast<bool (*)(void*, int)>(game + technician_retail::active->isWeapon)(model, 0);
    }
    static void hideDamageIcon(UObject* menu) {
        auto icon = field<UObject*>(menu, 0x488);
        if (!live(icon)) return;
        auto methods = field<void*>(icon, 0);
        using Visibility = void (*)(UObject*, byte);
        auto setVisibility = methods ? field<Visibility>(methods, 0x2d8) : nullptr;
        // The successful repair branch collapses IconDurability after restoring condition.
        if (setVisibility) setVisibility(icon, 1);
    }
    static void select(UObject* menu, UObject* slot) {
        auto old = field<UObject*>(menu, 0x430);
        if (!live(field<void*>(menu, 0x438)) || !live(field<void*>(slot, 0x360)) ||
            !live(field<void*>(slot, 0x340)) || !live(field<void*>(slot, 0x368))) return;
        if (old && (!live(old) || !technician_upgrade::containsSlot(menu, old) ||
                    !live(field<void*>(old, 0x360)))) return;
        reinterpret_cast<void (*)(UObject*, UObject*)>(game + technician_retail::active->selectSlot)(menu, slot);
    }
    static void sound(int event) {
        auto context = field<void*>(game, technician_retail::active->uiManager);
        if (context)
            reinterpret_cast<void (*)(void*, int, void*)>(game + technician_retail::active->sound)(context, event, game + technician_retail::active->soundId);
    }
};

template<class Presentation>
static void present(const Selection& selected, bool module, int result) {
    if ((result != 1 && !(module && result == 2)) || !selected.sid || !selected.current()) return;
    auto menu = selected.menu;
    void* item = Presentation::itemOf(selected.model);
    if (!item) return; // The stock PDA availability evaluator needs the item's upgrade component.
    auto current = [&] { return selected.current() && Presentation::itemOf(selected.model) == item; };
    // All lookups below use the existing widgets. Rebinding the item here collapses its section.
    // Re-read the arrays after UMG callbacks, which can recycle children inside the same page.
    for (int i = 0; ; ++i) {
        auto sections = widgets(menu, L"SectionWidgetsArray", 64);
        if (i >= sections.count) break;
        auto section = sections.data[i];
        if (!live(section)) continue;
        for (int j = 0; ; ++j) {
            sections = widgets(menu, L"SectionWidgetsArray", 64);
            if (i >= sections.count || sections.data[i] != section || !live(section)) return;
            auto slots = widgets(section, L"Slots", 256);
            if (j >= slots.count) break;
            auto slot = slots.data[j];
            if (!live(slot)) continue;
            int sid = field<int>(slot, 0x370);
            if (!sid) continue;
            int state = Presentation::availability(menu, selected.model, sid);
            if (state < 0 || state > 9 || state == field<int>(slot, 0x3d8)) continue;
            Presentation::drawSlot(slot, state);
            if (!current()) return;
        }
    }
    Presentation::preview(menu, selected.model);
    if (!current()) return;
    Presentation::details(menu, selected.model, selected.sid);
    if (!current()) return;
    Presentation::select(menu, selected.clicked);
    if (!current()) return;
    // EUISound values from the successful install and purchased-module toggle branches.
    Presentation::sound(result == 2 ? 26 : (module ? 27 : 23));
}

template<class Presentation>
static void presentRepair(UObject* menu, void* model, int result) {
    if (result != 3 || !sameModel(menu, model)) return;
    void* condition = Presentation::conditionOf(model);
    if (!condition) return;
    auto current = [&] { return sameModel(menu, model) && Presentation::conditionOf(model) == condition; };
    const bool weapon = Presentation::isWeapon(model);
    Presentation::hideDamageIcon(menu);
    if (!current()) return;
    Presentation::stats(menu, model);
    if (!current()) return;
    Presentation::sound(weapon ? 25 : 24);
}
}

static void upgradeFeedback(UObject* menu, UObject* slot, void* expectedModel, bool module, int result) {
    using namespace technician_feedback;
    if (!game || !live(menu) || !slot || !technician_upgrade::containsSlot(menu, slot) || !live(slot)) return;
    present<Retail>({menu, slot, expectedModel, field<int>(slot, 0x370)}, module, result);
}

static void repairFeedback(UObject* menu, void* expectedModel, int result) {
    if (game) technician_feedback::presentRepair<technician_feedback::Retail>(menu, expectedModel, result);
}
