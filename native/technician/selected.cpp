// This module is called synchronously from the Zone Indexer PDA click callback.
extern "C" { int _fltused = 0; } // MSVC floating-point marker for a CRT-free DLL.
struct lua_State;
using byte = unsigned char;
using integer = long long;
#define IMPORT __declspec(dllimport)
#define EXPORT extern "C" __declspec(dllexport)
extern "C" IMPORT void* __stdcall GetModuleHandleW(const wchar_t*);
extern "C" IMPORT void* __stdcall GetCurrentProcess();
extern "C" IMPORT int __stdcall ReadProcessMemory(void*, const void*, void*, unsigned long long, unsigned long long*);
extern "C" IMPORT int __stdcall MultiByteToWideChar(unsigned, unsigned, const char*, int, wchar_t*, int);

// Only imported public methods. UE4SS constructs and owns every object of these types.
namespace RC {
namespace LuaMadeSimple {
class Lua {
public:
    class Registry {
    public:
        IMPORT int make_ref() const;
        IMPORT void get_function_ref(int) const;
    };
    IMPORT const Registry& registry() const;
    IMPORT Lua& new_thread() const;
    IMPORT lua_State* get_lua_state() const;
    IMPORT integer get_integer(int) const;
    IMPORT void set_integer(integer) const;
    IMPORT int get_stack_size() const;
    IMPORT bool is_function(int) const;
    IMPORT bool is_integer(int) const;
};
}
class LuaMod {
public:
    IMPORT const LuaMadeSimple::Lua& lua() const;
    IMPORT const LuaMadeSimple::Lua* main_lua() const;
};
class UE4SSProgram {
public:
    enum class IsInstalled { Yes, No };
    enum class IsStarted { Yes, No };
    static IMPORT LuaMod* find_lua_mod_by_lua_state(lua_State*, IsInstalled, IsStarted);
};
namespace Unreal {
class UClass;
class UObject;
// UE4SS's exported weak pointer. Get() validates the UObject array index/serial and liveness.
struct FWeakObjectPtr {
    int ObjectIndex, ObjectSerialNumber;
    FWeakObjectPtr() = default;
    IMPORT explicit FWeakObjectPtr(const UObject*);
    IMPORT UObject* Get() const;
};
static_assert(sizeof(FWeakObjectPtr) == 8);
class UObjectBase {
public:
    IMPORT bool IsA(UClass*) const;
    IMPORT int GetInternalIndex();
};
class FProperty {
public:
    IMPORT int& GetOffset_Internal();
};
class UObject : public UObjectBase {
public:
    IMPORT FProperty* GetPropertyByNameInChain(const wchar_t*);
};
struct FUObjectItem {
    IMPORT UObject* GetUObject() const;
};
class FUObjectArray {
public:
    static IMPORT FUObjectItem* IndexToObject(int);
    static IMPORT bool IsValid(FUObjectItem*, bool);
};
class FUObjectHashTables {
public:
    static IMPORT UObject* StaticFindObjectByPath(UClass*, const wchar_t*, bool, bool);
};
namespace UObjectGlobals {
    IMPORT UObject* StaticFindObject_InternalSlow(UClass*, UObject*, const wchar_t*, bool);
}
}
}
using namespace RC;
using namespace RC::Unreal;
using Lua = LuaMadeSimple::Lua;
static const Lua* worker;
static lua_State* workerState;
static FWeakObjectPtr lootView, upgradeMenu, upgradeMenuClass, upgradeSlotClass;
static void releaseDisposal();
static void releaseClick();
static byte* game;

template<class T> static T field(const void* object, unsigned offset) {
    return *reinterpret_cast<const T*>(static_cast<const byte*>(object) + offset);
}
#include "retail.hpp"
static bool supported() {
    auto base = static_cast<byte*>(GetModuleHandleW(L"Stalker2-Win64-Shipping.exe"));
    auto loader = static_cast<byte*>(GetModuleHandleW(L"UE4SS.dll"));
    technician_retail::active = technician_retail::select(base, loader);
    if (!technician_retail::active) return false;
    game = base;
    return true;
}

// new_thread leaves the new coroutine on the caller's Lua stack. Its function stays rooted for this mod state.
EXPORT int ZoneIndexerCreateWorker(lua_State* state) {
    releaseClick();
    releaseDisposal();
    lootView = {};
    upgradeMenu = {};
    worker=nullptr;
    workerState=nullptr;
    game=nullptr;
    if (!supported()) return 0;
    auto mod = UE4SSProgram::find_lua_mod_by_lua_state(state,UE4SSProgram::IsInstalled::No,UE4SSProgram::IsStarted::No);
    if (!mod) return 0;
    const Lua* owner = &mod->lua();
    if (owner->get_lua_state() != state) owner = mod->main_lua();
    if (!owner || owner->get_lua_state() != state || owner->get_stack_size()!=1 || !owner->is_function(1)) return 0;
    const int fn = owner->registry().make_ref();
    worker = &owner->new_thread();
    workerState=worker->get_lua_state();
    worker->registry().get_function_ref(fn);
    owner->set_integer(fn); // Lua releases our temporary registry reference once the worker is rooted.
    return 2;
}

static UObject* find(const wchar_t* path) {
    if (auto object=FUObjectHashTables::StaticFindObjectByPath(nullptr,path,false,true)) return object;
    return UObjectGlobals::StaticFindObject_InternalSlow(nullptr,nullptr,path,false);
}
static UClass* widgetClass(const wchar_t* path, FWeakObjectPtr* cache) {
    if (cache && cache->ObjectSerialNumber)
        if (auto klass=cache->Get()) return reinterpret_cast<UClass*>(klass);
    auto klass=find(path);
    if (klass && cache) *cache=FWeakObjectPtr(klass);
    return reinterpret_cast<UClass*>(klass);
}

// The legacy loot-view entry also accepts a path from callers without a widget address.
static UObject* readWidget(const Lua& lua, const wchar_t* type) {
    if (!lua.is_integer(-1)) return nullptr;
    integer length=lua.get_integer(-1);
    if (length<1 || length>768 || length>lua.get_stack_size()) return nullptr;
    char utf8[768];
    for (int i=0; i<length; ++i) {
        if (!lua.is_integer(-1)) return nullptr;
        auto c=lua.get_integer(-1);
        if (c<1 || c>255) return nullptr;
        utf8[i]=static_cast<char>(c);
    }
    if (utf8[0]!='/') return nullptr;
    wchar_t path[769];
    int n=MultiByteToWideChar(65001,8,utf8,static_cast<int>(length),path,768);
    if (n<=0) return nullptr;
    path[n]=0;
    auto object=find(path);
    auto klass=widgetClass(type,nullptr);
    return object && klass && object->IsA(klass) ? object : nullptr;
}

#include "upgrade.hpp"
#include "repair.hpp"
#include "feedback.hpp"
#include "stash.hpp"

static bool readStashField(unsigned long long address, void* out, unsigned size) {
    unsigned long long count = 0;
    return ReadProcessMemory(GetCurrentProcess(), reinterpret_cast<const void*>(address), out, size, &count) && count == size;
}

static int boundLootUID(UObject* view) {
    auto record = field<const void*>(view, 0x6e0);
    unsigned uid = 0;
    if (record && readStashField(reinterpret_cast<unsigned long long>(record) + 8, &uid, sizeof(uid)) &&
        (uid & 0xf8000000) == 0x38000000) return static_cast<int>(uid);
    return -1;
}

static unsigned personalStashUID() {
    auto manager = field<byte*>(game, technician_retail::active->storageManager);
    unsigned uid = 0;
    if (!manager || !readStashField(reinterpret_cast<unsigned long long>(manager) + 0x80, &uid, sizeof(uid)) ||
        (uid & 0xf8000000) != 0x38000000) return 0;
    using Store = const void* (*)();
    auto store = reinterpret_cast<Store>(game + technician_retail::active->store)();
    return personalStashRecord(uid, store, readStashField);
}

#define ZONE_INDEXER_DISPOSAL_GLUE
#include "disposal.hpp"
#include "disposal_lease.hpp"

static void releaseDisposal() {
    disposal_lease::reset();
    disposalReset();
}

static int binAction(integer op, UObject* view) {
    if (op==13) return disposal(op);
    if (op==14) { releaseDisposal(); return 1; }
    auto record=reinterpret_cast<void*>(disposalBin.entry);
    if (record && !disposal_lease::current(record)) {
        releaseDisposal();
        record=nullptr;
    }
    if (op==10) {
        const int uid=disposal(op);
        if (uid<=0) return uid;
        auto created=reinterpret_cast<void*>(disposalBin.entry);
        if (record==created && disposal_lease::current(created)) return uid;
        if (disposal_lease::attach(created)) return uid;
        // Creation returned a freshly verified empty bin on this same game thread.
        if (disposal(11)==0) disposal(12);
        releaseDisposal();
        return -1;
    }
    if (!record) return -1;
    const int result=disposal(op,view);
    if (op==12 && !disposalBin.entry) releaseDisposal();
    return result;
}

// A deferred click carries only this opaque item-selection generation and the slot SID.
static disposal_lease::Lease<disposal_lease::RetailLease> selectedItem;
static void releaseClick() { selectedItem.reset(); }
static integer clickIdentity(UObject* menu, UObject* slot, bool capture) {
    static void* lastMenu;
    static unsigned generation;
    void* model=field<void*>(menu,0x588);
    const unsigned sid=field<unsigned>(slot,0x370);
    if (!model || !sid || field<byte>(menu,0x541)) return 0;
    if (lastMenu!=menu || !selectedItem.current(model)) {
        if (!capture || !selectedItem.attach(model)) return 0;
        lastMenu=menu;
        generation=generation%0x7ffffffeu+1u;
    }
    return (static_cast<integer>(generation)<<32) | sid;
}

static UObject* readBoundMenu(const Lua& lua) {
    if (!lua.is_integer(-1) || !upgradeMenu.ObjectSerialNumber) return nullptr;
    auto menu=upgradeMenu.Get();
    return reinterpret_cast<integer>(menu)==lua.get_integer(-1) ? menu : nullptr;
}

static UObject* bindMenu(const Lua& lua) {
    if (lua.get_stack_size()!=1 || !lua.is_integer(-1)) return nullptr;
    const auto address=lua.get_integer(-1);
    byte header[64];
    if (address<=0 || address%alignof(void*) || !readStashField(address,header,sizeof(header))) return nullptr;
    auto menu=reinterpret_cast<UObject*>(address);
    const auto index=menu->GetInternalIndex();
    const auto entry=index>=0 ? FUObjectArray::IndexToObject(index) : nullptr;
    if (!entry || entry->GetUObject()!=menu || !FUObjectArray::IsValid(entry,false)) return nullptr;
    auto klass=widgetClass(L"/Script/Stalker2.UpgradeMenuWidget",&upgradeMenuClass);
    if (!klass || !menu->IsA(klass)) return nullptr;
    upgradeMenu=FWeakObjectPtr(menu);
    return upgradeMenu.Get()==menu ? menu : nullptr;
}

static UObject* readOwnedSlot(const Lua& lua, UObject* menu) {
    if (!lua.is_integer(-1)) return nullptr;
    auto slot=reinterpret_cast<UObject*>(lua.get_integer(-1));
    // A Lua address is an equality key, never a source of a pointer to dereference.
    if (!slot || !technician_upgrade::containsSlot(menu,slot) || !technician_feedback::live(slot)) return nullptr;
    auto klass=upgradeSlotClass.ObjectSerialNumber ? reinterpret_cast<UClass*>(upgradeSlotClass.Get()) : nullptr;
    return klass && slot->IsA(klass) ? slot : nullptr;
}

EXPORT int ZoneIndexerChangeSelected(lua_State* state) {
    // A fresh handshake replaces the previous worker. Other callers cannot enter its game operation.
    if (workerState!=state || !worker || !game || !worker->is_integer(-1)) return 0;
    integer op=worker->get_integer(-1);
    if (op==9 && worker->get_stack_size()==0) {
        releaseClick();
        worker->set_integer(1);
        return 1;
    }
    if (op>=10 && op<=15) {
        auto view=op==15 ? readWidget(*worker,L"/Script/Stalker2.InventoryNew") : nullptr;
        int result=worker->get_stack_size()==0 && (op!=15 || view) ? binAction(op,view) : -1;
        worker->set_integer(result);
        return 1;
    }
    if (op == 5) {
        worker->set_integer(worker->get_stack_size() == 0 ? personalStashUID() : 0);
        return 1;
    }
    if (op == 16) {
        // The caller's address is only an equality check; the engine supplies the live object.
        // A dead/recycled view or a different widget must go through typed path lookup again.
        int result = -2;
        if (worker->get_stack_size() == 1 && worker->is_integer(-1)) {
            const auto address = worker->get_integer(-1);
            auto view = lootView.ObjectSerialNumber ? lootView.Get() : nullptr;
            if (view && reinterpret_cast<integer>(view) == address) result = boundLootUID(view);
        }
        worker->set_integer(result);
        return 1;
    }
    if (op == 7) {
        const auto manager=field<UObject*>(game,technician_retail::active->uiManager);
        int result=-1;
        if (manager && worker->get_stack_size()==1 && worker->is_integer(-1))
            result=reinterpret_cast<integer>(manager)==worker->get_integer(-1) ? 1 : 0;
        worker->set_integer(result);
        return 1;
    }
    if (op == 6) {
        auto object = readWidget(*worker,L"/Script/Stalker2.InventoryNew");
        if (worker->get_stack_size()==1 && worker->is_integer(-1)) {
            if (reinterpret_cast<integer>(object) != worker->get_integer(-1)) object = nullptr;
        }
        int result = -1;
        if (object && worker->get_stack_size() == 0) {
            lootView = FWeakObjectPtr(object);
            result = boundLootUID(object);
        }
        worker->set_integer(result);
        return 1;
    }
    UObject* menu = nullptr;
    if (op == 1 || op == 2 || op == 8 || op == 17 || op == 18 || op == 19) {
        menu=readBoundMenu(*worker);
        if (op == 17 || op == 18) {
            if (!menu || worker->get_stack_size()!=0) { worker->set_integer(-2); return 1; }
            op = op == 17 ? 4 : 3;
        }
    } else if (op == 3 || op == 4) menu=bindMenu(*worker);
    int result=-1;
    if ((op==1 || op==8) && menu) {
        auto slot=readOwnedSlot(*worker,menu);
        const auto slotRef=slot ? FWeakObjectPtr(slot) : FWeakObjectPtr{};
        const auto serial=slotRef.ObjectSerialNumber;
        if (slot && (!serial || slotRef.Get()!=slot)) slot=nullptr;
        if (op==8) {
            integer key=0;
            if (slot && worker->get_stack_size()==0) {
                key=clickIdentity(menu,slot,true);
                if (field<byte>(menu,0x4f8) && field<UObject*>(menu,0x430)!=slot) key=-key;
            }
            worker->set_integer(key);
            worker->set_integer(key ? serial : 0);
            return 2;
        }
        const auto expectedSerial=worker->get_stack_size()==2 && worker->is_integer(-1) ? worker->get_integer(-1) : 0;
        const auto expected=worker->get_stack_size()==1 && worker->is_integer(-1) ? worker->get_integer(-1) : 0;
        if (slot && serial==expectedSerial && expected>0 && clickIdentity(menu,slot,false)==expected) {
            void* model = field<void*>(menu,0x588);
            const int sid = field<int>(slot,0x370);
            bool module = false;
            result=change(menu,slot,module);
            if ((result==1 || result==2) && field<void*>(menu,0x588)==model &&
                technician_upgrade::containsSlot(menu,slot) && field<int>(slot,0x370)==sid)
                upgradeFeedback(menu,slot,model,module,result);
        }
    }
    if (menu && worker->get_stack_size()==0) {
        if (op==19 && !field<byte>(menu,0x541)) {
            // Retail's selected model is the item record. Its instance UID also distinguishes copies of one SID.
            if (auto model=field<void*>(menu,0x588)) {
                const auto uid=field<unsigned>(model,8);
                if ((uid&0xf8000000u)==0x30000000u) result=static_cast<int>(uid);
            }
        }
        if (op==2) {
            void* model=field<void*>(menu,0x588);
            result=repair(menu);
            if (result==3) repairFeedback(menu,model,result);
        }
        if (op==4 && !field<byte>(menu,0x541) && widgetClass(L"/Script/Stalker2.UpgradeSlot",&upgradeSlotClass))
            result=5;
        if (op==3 && !field<byte>(menu,0x541)) {
            if (void* model=field<void*>(menu,0x588)) {
                using Refresh=void(*)(void*,void*,bool);
                reinterpret_cast<Refresh>(game+technician_retail::active->refresh)(menu,model,true);
                result=4;
            }
        }
    }
    worker->set_integer(result);
    return 1;
}
