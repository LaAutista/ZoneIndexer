package.path="runtime/?.lua;"..package.path
local rawLoad = package.loadlib
local wallet, result, invokes, charge = 0, 1, 0, 0
local pawn = {IsValid=function() return true end, GetMoney=function() return wallet end}
local function object(name)
    return {GetOwningPlayerPawn=function() return pawn end,GetFullName=function() return name end}
end
local menu,slot=object("W_UpgradeMenuNew_C /Game/P.Menu"),object("W_UpgradeSlot_C /Game/P.Slot")
local menuAddress, confirmedMenu, menuBinds=42,nil,0
local slotAddress, slotSerial=44,100
menu.GetAddress=function() return menuAddress end
menu.GetFullName=function() error("Unexpected menu path lookup") end
slot.GetAddress=function() return slotAddress end
local lootAddress, cached, pathReads = 12345, nil, 0
local function popPath(a)
    local n=table.remove(a)
    local text={}
    for i=1,n do text[i]=string.char(table.remove(a)) end
    return table.concat(text)
end
local function invoke(...)
    local a={...}; local op=table.remove(a)
    if op==9 then assert(#a==0); return 1 end
    if op==15 then assert(popPath(a)=="/Game/P.Loot" and #a==0); return op end
    if op>=10 and op<=14 then assert(#a==0); return op end
    if op==5 then assert(#a==0); return result end
    if op==16 then
        assert(#a==1 and a[1]==lootAddress)
        return cached==lootAddress and result or -2
    end
    if op==6 then
        assert(popPath(a)=="/Game/P.Loot")
        if #a>0 then assert(table.remove(a)==lootAddress and #a==0) end
        pathReads, cached = pathReads+1, lootAddress
        return result
    end
    if op==7 then
        assert(#a==1 and a[1]==99)
        return result
    end
    if op==17 or op==18 then
        assert(#a==1 and a[1]==menuAddress)
        if confirmedMenu~=menuAddress then return -2 end
        return op==17 and 5 or 4
    end
    if op==19 then
        assert(#a==1 and a[1]==menuAddress)
        if confirmedMenu==menuAddress then return 0x30000002 end
        return -1
    end
    if op==1 or op==2 or op==8 then
        if table.remove(a)~=confirmedMenu then return -1 end
        if op~=2 and table.remove(a)~=slotAddress then return -1 end
        if op==8 then assert(#a==0); return 0x1000001ab,slotSerial end
        if op==1 then
            local serial=table.remove(a)
            assert(table.remove(a)==0x1000001ab)
            if serial~=slotSerial then return -1 end
        end
        assert(#a==0)
        invokes=invokes+1; wallet=wallet+charge
        return result
    end
    assert(op==3 or op==4)
    assert(table.remove(a)==menuAddress)
    menuBinds,confirmedMenu=menuBinds+1,menuAddress
    assert(#a==0)
    if op==4 then return 5 elseif op==3 then return 4 end
end
package.loadlib=function(path,name)
    assert(path:find("ZoneIndexerSelected.dll",1,true))
    if name=="ZoneIndexerChangeSelected" then return invoke end
    return function(fn) return coroutine.create(fn) end
end
local b=require("technician_backend")
assert(not b.available() and b.start() and b.available() and b.canEdit(menu))
assert(b.selection(menu)==0x30000002)
local key,serial=b.clickKey(menu,slot); assert(key==0x1000001ab and serial==slotSerial)
assert(b.apply(menu,slot,pawn,key,serial) and invokes==1 and wallet==0)
slotSerial=101
assert(not b.apply(menu,slot,pawn,key,serial) and invokes==1)
key,serial=b.clickKey(menu,slot)
result=2; assert(b.apply(menu,slot,pawn,key,serial) and invokes==2)
result=3; assert(b.repair(menu) and invokes==3)
result=-3; assert(not b.repair(menu) and invokes==4)
charge=-1; wallet=10; result=1; assert(not b.apply(menu,slot,pawn,key,serial) and invokes==5 and wallet==9)
wallet=16777216; assert(not b.apply(menu,slot,pawn,key,serial) and invokes==5)
assert(b.refresh(menu) and invokes==5 and menuBinds==1)
menuAddress=43
assert(b.selection(menu)==nil)
assert(not b.apply(menu,slot,pawn,key,serial) and invokes==5 and menuBinds==1)
assert(b.canEdit(menu) and menuBinds==2)
assert(b.refresh(menu) and menuBinds==2)
assert(b.clearClicks())
wallet, charge = 0, 0
for code, reason in pairs({[-4]="required upgrade", [-5]="requires this part", [-6]="factory installed"}) do
    result=code
    local ok,message = b.apply(menu,slot,pawn,key,serial)
    assert(not ok and message:find(reason,1,true) and wallet==0)
end
for _, uid in ipairs({0, -1, 0x40000000, 2.5, 0x38000000, 0x38000017}) do
    result = uid
    assert(b.personalStashUID() == (uid >= 0x38000000 and uid < 0x40000000 and uid or nil))
end
local loot = object("W_Inventory_C /Game/P.Loot")
function loot:GetAddress() return lootAddress end
local manager = object("UIManagerEx /Game/P.Manager")
function manager:GetAddress() return 99 end
function manager:GetFullName() error("Unexpected manager path lookup") end
result = 0x38000801; assert(b.visibleLootUID(loot) == result)
result = 0x38000999; assert(b.visibleLootUID(loot)==result and pathReads==1) -- reread rebinding every time
result = -1; assert(b.visibleLootUID(loot) == nil and b.isActiveUIManager(manager) == nil)
assert(pathReads==1) -- same live widget, binding temporarily unreadable
cached = nil -- engine invalidates weak serial; object address could even be reused
result = 0x38000801; assert(b.visibleLootUID(loot)==result and pathReads==2)
lootAddress = 54321
assert(b.visibleLootUID(loot)==result and pathReads==3)
assert(b.visibleLootUID("/Game/P.Loot")==result and pathReads==4)
result = 0; assert(b.isActiveUIManager(manager) == false)
result = 1; assert(b.isActiveUIManager(manager))
assert(b.disposalBin()==10 and b.disposalCount()==11 and b.disposalDestroy()==12)
assert(b.disposalCapabilities()==13 and b.disposalReset()==14 and b.disposalReturn(loot)==15)
package.loadlib=rawLoad
print("technician_backend_test: path-free clicks, stale slot refusal, wallet checks and single dispatch passed")
