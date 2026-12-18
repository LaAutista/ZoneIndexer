// Native, offline mock of the exact-instance transaction and both reflected widget arrays.
#include <array>
#include <cassert>
#include <cstring>
#include <cwchar>
#include <initializer_list>
using byte = unsigned char;
struct Property { int offset; int GetOffset_Internal() const { return offset; } };
struct UObject {
    std::array<byte, 0x590> storage{};
    Property* sections{};
    Property* slots{};
    Property* GetPropertyByNameInChain(const wchar_t* name) {
        if (std::wcscmp(name, L"SectionWidgetsArray")==0) return sections;
        if (std::wcscmp(name, L"Slots")==0) return slots;
        return nullptr;
    }
};
static byte* game = nullptr;
template<class T> static T field(const void* obj, unsigned offset) {
    T value;
    std::memcpy(&value, static_cast<const byte*>(obj)+offset, sizeof(T));
    return value;
}
template<class T> static void set(void* obj, unsigned offset, T value) {
    std::memcpy(static_cast<byte*>(obj)+offset, &value, sizeof(T));
}
#include "../native/technician/upgrade.hpp"

using technician_upgrade::Operations;
using technician_upgrade::Widgets;
struct Item { bool missing = true; };
struct Model { Item* item; };
// SID set fixture with a deliberately vacant slot before every allocated entry.
struct SidSet {
    alignas(8) std::array<byte, 80> header{};
    std::array<int, 3*140> entries{};
    std::array<unsigned,5> external{};
    void assign(std::initializer_list<int> values, int first=0) {
        header={}; external={}; entries={};
        int used=first;
        for (int sid: values) {
            ++used;
            entries[3*used]=sid;
            external[used/32] |= 1u << (used%32);
            ++used;
        }
        set(header.data(),0,entries.data());
        set(header.data(),8,used); set(header.data(),12,140);
        set(header.data(),0x28,used); set(header.data(),0x2c,used>128?160:128);
        set(header.data(),0x34,used-static_cast<int>(values.size()));
        if (used>128) set(header.data(),0x20,external.data());
        else std::memcpy(header.data()+0x10,external.data(),16);
    }
};
struct Fixture {
    UObject menu, section, slot, sibling;
    Property sectionsProperty{0x100}, slotsProperty{0x108};
    UObject* sections[2] = {nullptr, &section};
    UObject* slots[3] = {&sibling, nullptr, &slot};
    Item selected{}, duplicate{};
    Model model{&selected}, replacement{&duplicate};
    std::array<byte, 32> prototype{};
    std::array<byte, 32> dependent{};
    SidSet active, owned, requirements, dependentRequirements;
    int sid = 919, dependentSid = 99;
    bool dependentActive = false, missingDependent = false;

    bool module = false, missingPrototype = false;
    int retains = 0, consumes = 0, reads = 0, writes = 0, activations = 0, notifications = 0;
    enum Mutation { Normal, KeepState, ReplaceModel, ReplaceItem, SwitchMode } mutation = Normal;
    enum Action { NoAction, Revert, Module, Upgrade } action = NoAction;
    void initialize() {
        menu.sections=&sectionsProperty; section.slots=&slotsProperty;
        set(&menu,0x588,&model); set(&menu,0x100,Widgets{sections,2,2});
        set(&section,0x108,Widgets{slots,3,3});
        set(&slot,0x370,sid); set(prototype.data(),0x0c,sid); set(dependent.data(),0xc,dependentSid);
        active.assign({}); owned.assign({}); requirements.assign({}); dependentRequirements.assign({});
    }
    void consume(int* owned) {
        assert(*owned != 0 && retains == consumes + 1);
        *owned=0; ++consumes;
    }
    void apply(void* target, int* owned, Action choice) {
        assert(target==&selected); if (owned) consume(owned); ++writes; action=choice;
        if (mutation!=KeepState) selected.missing=choice==Revert;
        if (mutation==ReplaceModel) set(&menu,0x588,&replacement);
        if (mutation==ReplaceItem) model.item=&duplicate;
        if (mutation==SwitchMode) set(&menu,0x541,byte{1});
    }
};
static Fixture* fixture;
static Operations ops{
    nullptr,
    [](void*, int sid) { assert(sid!=0); ++fixture->retains; },
    [](void* model)->void* { return static_cast<Model*>(model)->item; },
    [](int* owned)->void* {
        int id=*owned; fixture->consume(owned);
        if (id==fixture->dependentSid) return fixture->missingDependent ? nullptr : fixture->dependent.data();
        return id==fixture->sid && !fixture->missingPrototype ? fixture->prototype.data() : nullptr;
    },
    [](void* proto) { assert(proto==fixture->prototype.data()); return fixture->module; },
    [](void* target, int* owned) {
        assert(target==&fixture->selected); int id=*owned; fixture->consume(owned); ++fixture->reads;
        if (id==fixture->sid) return fixture->selected.missing;
        return !(id==fixture->dependentSid && fixture->dependentActive);
    },
    [](void* target,void* prototype,bool active) {
        assert(prototype==fixture->prototype.data());
        if (active) {
            ++fixture->activations;
            if (fixture->mutation!=Fixture::KeepState) fixture->selected.missing=false;
        } else fixture->apply(target,nullptr,Fixture::Revert);
    },
    [](void* target)->const void* { assert(target==&fixture->selected); return fixture->active.header.data(); },
    [](void* target)->const void* { assert(target==&fixture->selected); return fixture->owned.header.data(); },
    [](void* prototype)->const void* {
        if (prototype==fixture->dependent.data()) return fixture->dependentRequirements.header.data();
        assert(prototype==fixture->prototype.data()); return fixture->requirements.header.data();
    },
    [](const void* set, int hash, const int* key) {
        assert(hash==*key); int match=-1;
        assert(technician_upgrade::eachSid(set, [&](int sid){ if (sid==*key) match=0; return true; }));
        return match;
    },
    [](void* target,int* sid,bool active) {
        assert(active!=fixture->module);
        fixture->apply(target,sid,active ? Fixture::Upgrade : Fixture::Module);
        if (fixture->dependentActive) fixture->owned.assign({fixture->dependentSid,fixture->sid});
        else fixture->owned.assign({fixture->sid});
        if (!active) fixture->selected.missing=true;
    },
    [](int sid) { assert(sid==fixture->sid); ++fixture->notifications; }
};
static int attempt(Fixture& f) {
    fixture=&f;
    bool reportedModule=!f.module;
    const int code=technician_upgrade::run(ops, &f.menu, &f.slot, reportedModule);
    assert(reportedModule==(code > 0 ? f.module : !f.module));
    assert(f.consumes==f.retains && f.duplicate.missing);
    return code;
}
int main() {
    { Fixture f; f.initialize(); bool module=false; assert(change(&f.menu,&f.slot,module)==-1); }
    for (bool isModule : {false,true}) {
        Fixture f; f.sid=-103; f.module=isModule; f.initialize();
        assert(attempt(f)==1 && f.writes==1 && f.reads==2 && f.retains==4);
        assert(f.action==(isModule?Fixture::Module:Fixture::Upgrade) && field<int>(&f.slot,0x370)==f.sid);
        assert(f.activations==static_cast<int>(isModule) && f.notifications==1);
        if (isModule) {
            // Reopened PDA collapses an owned part to Purchased even when it is switchable.
            set(&f.slot,0x3d8,byte{2}); f.active.assign({f.sid});
            assert(attempt(f)==2 && f.writes==2 && f.selected.missing && f.action==Fixture::Revert);
            assert(attempt(f)==1 && f.writes==2 && f.activations==2 && f.notifications==1);
        } else assert(attempt(f)==-2 && f.writes==1 && !f.selected.missing);
    }
    for (bool active : {false,true}) {
        Fixture f; f.module=true; f.selected.missing=!active; f.initialize(); set(&f.slot,0x3d8,byte{9});
        assert(attempt(f)==-6 && f.reads==0 && f.writes==0);
    }
    {
        Fixture f; f.module=true; f.selected.missing=false; f.initialize(); set(&f.slot,0x3d8,byte{6});
        f.owned.assign({f.sid});
        f.active.assign({f.sid,f.dependentSid},128); f.dependentRequirements.assign({f.sid});
        assert(attempt(f)==-5 && f.writes==0);
        f.missingDependent=true; assert(attempt(f)==-1 && f.writes==0);
        f.missingDependent=false; f.dependentRequirements.assign({});
        assert(attempt(f)==2 && f.writes==1);
    }
    {
        Fixture f; f.initialize(); f.requirements.assign({f.dependentSid,101});
        assert(attempt(f)==-4 && f.writes==0); // A new installation accepts either active predecessor.
        f.dependentActive=true; assert(attempt(f)==1 && f.writes==1);
    }
    {
        Fixture f; f.initialize(); f.module=true; f.owned.assign({f.sid}); set(&f.slot,0x3d8,byte{2});
        f.requirements.assign({f.dependentSid,101}); f.dependentActive=true;
        assert(attempt(f)==-4 && f.writes==0); // A purchased off-module must satisfy every predecessor.
        f.requirements.assign({f.dependentSid}); assert(attempt(f)==1 && f.writes==0 && f.activations==1);
    }
    {
        Fixture f; f.initialize(); f.module=true; f.selected.missing=false; set(&f.slot,0x3d8,byte{6});
        f.owned.assign({f.sid});
        f.active.assign({f.sid}); set(f.active.header.data(),0x34,0);
        assert(attempt(f)==-1 && f.writes==0); // Incoherent sparse set fails before mutation.
    }
    {
        // Stock interchangeable siblings can both be active in this remote session. The
        // selected item receives only its chosen SID and the peer never receives an off event.
        Fixture f; f.initialize(); f.module=true; f.dependentActive=true;
        f.owned.assign({f.dependentSid}); f.active.assign({f.dependentSid});
        set(&f.slot,0x3d8,byte{3});
        assert(attempt(f)==1 && f.dependentActive && f.activations==1 && f.notifications==1);
        assert(ops.findSid(f.owned.header.data(),f.dependentSid,&f.dependentSid)!=-1);
    }
    {
        Fixture f; f.initialize(); f.module=true; f.selected.missing=false;
        set(&f.slot,0x3d8,byte{2}); assert(attempt(f)==-1 && f.writes==0);
    }
    for (auto mutation : {Fixture::KeepState,Fixture::ReplaceModel,Fixture::ReplaceItem,Fixture::SwitchMode}) {
        Fixture f; f.initialize(); f.mutation=mutation;
        assert(attempt(f)==-3 && f.writes==1);
        assert(f.reads==(mutation==Fixture::KeepState?2:1));
    }
    for (int invalid=0; invalid<11; ++invalid) {
        Fixture f; f.initialize();
        switch (invalid) {
        case 0: set(&f.menu,0x541,byte{1}); break;
        case 1: f.sectionsProperty.offset=4097; break;
        case 2: f.slotsProperty.offset=0x109; break;
        case 3: f.menu.sections=nullptr; break;
        case 4: f.sections[1]=nullptr; break;
        case 5: set(&f.section,0x108,Widgets{f.slots,3,2}); break;
        case 6: f.slots[2]=&f.sibling; break;
        case 7: f.model.item=nullptr; break;
        case 8: f.missingPrototype=true; break;
        case 9: set(f.prototype.data(),0xc,55); break;
        case 10: set(&f.slot,0x370,0); break;
        }
        assert(attempt(f)==-1 && f.writes==0);
    }
}
