-- Run from the project root: lua tests/stash_test.lua
package.path = "runtime/?.lua;" .. package.path
local nextAddress = 0
local function obj()
    nextAddress = nextAddress + 1
    local address = nextAddress
    return {IsValid=function(self) return not self.dead end, GetAddress=function() return address end,
        GetFullName=function(self) return self.fullName or ("Object /Game/Live." .. address) end}
end
local world, otherWorld, pc, pawn = obj(), obj(), obj(), obj()
local stashClass, userClass, treeClass, switcherClass, mediator = obj(), obj(), obj(), obj(), obj()
pc.Pawn = pawn
local hooks, widgets, managers, loops, map = {}, {}, {}, {}, nil
local function param(v) return {get=function() return v end} end
function RegisterHook(path, pre, post)
    assert(not hooks[path] and path == "/Script/Engine.PlayerController:ClientRestart", "only the session reset may be hooked: " .. path)
    hooks[path] = {pre, post}
end
function RegisterLoadMapPreHook(callback) map = callback end
function FindAllOf(name)
    if name == "W_Inventory_C" then return widgets end
    if name == "UIManagerEx" then return managers end
    error("unscoped or unexpected lookup: " .. name)
end
function FindFirstOf(name) error("FindFirstOf must not be used: " .. name) end
local umgClassLookups = 0
function StaticFindObject(path)
    if path:find("/Script/UMG.",1,true) then umgClassLookups=umgClassLookups+1 end
    return ({["/Script/Stalker2.PlayerStash"]=stashClass, ["/Script/Stalker2.Default__CppMediator"]=mediator,
        ["/Script/UMG.UserWidget"]=userClass, ["/Script/UMG.WidgetTree"]=treeClass,
        ["/Script/UMG.WidgetSwitcher"]=switcherClass})[path]
end
function LoopAsync(_, callback) loops[#loops + 1] = callback end
function ExecuteInGameThread(callback) callback() end
local function tick(n)
    for _ = 1, n or 1 do
        for i = #loops, 1, -1 do if loops[i]() then table.remove(loops, i) end end
    end
end
package.preload.UEHelpers = function() return {GetPlayerController=function() return pc end} end

-- Stock shape: HUD (in viewport) > panel > W_Inventory_C with a loot grid and the personal-stash hint.
local function widget(user, parent)
    local w = obj()
    w.shown, w.parent = true, parent
    function w:IsVisible() return self.shown end
    function w:GetParent() return self.parent end
    function w:GetWorld() return world end
    function w:IsA(c) return user and c == userClass end
    function w:IsInViewport() return self.attached end
    return w
end
local hud = widget(true); hud.attached = true
local inventory = widget(true, hud)
inventory.LootGridWidget = widget(false, inventory)
inventory.HintLootTakeAllPlayerStash = widget(false, inventory)
widgets = {inventory}

local PERSONAL = 0x38000000 + 41
local function manager(itsWorld)
    local m = obj()
    m.calls = {}
    function m:GetWorld() return itsWorld end
    function m:OnOpenLootMenu(uid)
        self.calls[#self.calls + 1] = uid.UID
        if self.show then inventory.shown = true end
        if self.fail then error("native refused") end
    end
    return m
end
function mediator:MakeItemContainerUID(uid) return {UID = uid} end
function world:SpawnActor() error("nothing may ever be spawned") end
function pawn:GetWorld() return world end
function pawn:IsInteractionInProgress() return self.busy end
function pawn:GetInteractionTarget() return self.target end
function pawn:GetInteractedActor() return self.target and self.target:GetOwner() end
function pawn:SetInteractionTarget() error("the interaction target must never be changed") end
function pawn:CloseLootMenu() self.closes = (self.closes or 0) + 1 end

local backend = {}
local nativeModule = {}
package.preload.technician_backend = function() return nativeModule end
local stash = require("stash")
assert(stash.install() and stash.install())

local ui
local function fresh(o)
    if map then map() end
    tick()
    loops = {}
    ui = manager(world); ui.show = true
    managers = {ui}
    inventory.shown, inventory.dead = false, false
    inventory.LootGridWidget.shown, inventory.HintLootTakeAllPlayerStash.shown = true, false -- the hint is never needed
    hud.attached, pawn.busy, pawn.target, pawn.closes, pc.Pawn = true, false, nil, nil, pawn
    backend.uid, backend.shown, backend.reads, backend.active = PERSONAL, PERSONAL, 0, nil
    nativeModule.available = function() return true end
    nativeModule.personalStashUID = function() return backend.uid end
    nativeModule.visibleLootUID = function(w)
        assert(w == inventory, "only the visible world-matched transfer widget may be read")
        backend.reads = backend.reads + 1
        return backend.shown
    end
    nativeModule.isActiveUIManager = function(m) if backend.active then return backend.active(m) end return m == ui end
    for k, v in pairs(o or {}) do ui[k] = v end
end
local got
local function request()
    got = {}
    return stash.open(function(a, b, c) got[#got + 1] = {a, b, c} end)
end

-- direct handoff: the game's UID goes to the live manager once and the bound container is confirmed
fresh()
assert(stash.activeUIManager() == ui)
local ok, why = stash.open()
assert(ok == true and ui.calls[1] == PERSONAL and #ui.calls == 1, why)
local lookups=umgClassLookups
assert(lookups==3)
tick(40); assert(umgClassLookups==lookups)
inventory.LootGridWidget.parent=hud
assert(not stash.visibleLoot(world, inventory))
inventory.LootGridWidget.parent=inventory
assert(stash.visibleLoot(world, inventory)==inventory)
assert(not stash.isPending() and stash.open() == false)   -- already up
inventory.shown = false; tick()                           -- Escape ends the session by itself
fresh(); assert(stash.open())
-- no camp stash, interaction target or controller interaction is involved
fresh(); pawn.target = nil; assert(stash.open() and pawn.closes == nil)

-- the inventory view comes up a moment later: pending, then one confirmed callback
fresh({show = false})
ok, why = request()
assert(ok == nil and why == "pending" and stash.isPending() and #got == 0)
tick(3); assert(#got == 0)
inventory.shown = true; tick()
assert(#got == 1 and got[1][1] == true and not stash.isPending())
tick(5); assert(#got == 1)

-- A temporarily unavailable game-thread queue does not strand the handoff or resend the open.
fresh({show = false}); request()
local scheduler = ExecuteInGameThread
ExecuteInGameThread = function() error("queue unavailable") end
tick()
ExecuteInGameThread = scheduler
inventory.shown = true; tick()
assert(#got == 1 and got[1][1] == true and #ui.calls == 1)

-- the widget is up but its binding is not readable yet: no early denial, then accepted
fresh(); backend.shown = nil
ok, why = request()
assert(ok == nil and why == "pending"); tick(4); assert(#got == 0 and backend.reads >= 4)
backend.shown = PERSONAL; tick(); assert(#got == 1 and got[1][1] == true)

-- another container's loot screen: refused, left open, never closed
fresh(); backend.shown = 0x38000000 + 7
ok, why = request()
assert(ok == false and why:find("different loot screen") and inventory.shown == true and #ui.calls == 1)
assert(pawn.closes == nil)

-- it never appears, or never becomes readable: one failure at the deadline, exactly one native call
fresh({show = false}); request(); tick(60)
assert(#got == 1 and got[1][1] == false and not stash.isPending() and #ui.calls == 1)
fresh(); backend.shown = nil; request(); tick(60)
assert(#got == 1 and got[1][1] == false and got[1][3] == true and inventory.shown == true)
fresh({show = false}); assert(stash.open() == false)      -- without a callback the same case fails at once
fresh(); inventory.LootGridWidget.shown = false           -- plain inventory without a loot grid
ok, why = stash.open(); assert(ok == false)

-- the helper is the only source: missing, unavailable, incomplete or failing means a clear refusal
local cannot = "This game build could not read Skif's personal stash."
for name, breakIt in pairs({
    unavailable = function() nativeModule.available = function() return false end end,
    availableThrows = function() nativeModule.available = function() error("x") end end,
    noUidFunction = function() nativeModule.personalStashUID = nil end,
    noShownFunction = function() nativeModule.visibleLootUID = nil end,
    noManagerFunction = function() nativeModule.isActiveUIManager = nil end,
    uidThrows = function() nativeModule.personalStashUID = function() error("op failed") end end,
}) do
    fresh(); breakIt()
    ok, why = stash.open(); assert(ok == false and why == cannot and #ui.calls == 0, name)
end
for _, bad in ipairs({false, 41, 0x30000000 + 41, -1, 1.5, "x"}) do
    fresh(); backend.uid = bad or nil
    ok, why = stash.open(); assert(ok == false and why == cannot and #ui.calls == 0, tostring(bad))
end

-- manager: only the instance the helper confirms; the class default is skipped; two matches refuse
fresh()
local live, stale, default = manager(nil), manager(world), manager(world)
default.fullName = "UIManagerEx /Script/Stalker2.Default__UIManagerEx"
live.show = true
managers = {stale, default, live}
backend.active = function(m) return m == live or m == default end
assert(stash.open() and #live.calls == 1 and #stale.calls == 0 and #default.calls == 0)
fresh(); backend.active = function() return nil end
ok, why = stash.open(); assert(ok == false and why:find("unavailable") and #ui.calls == 0)
fresh(); local twin = manager(world); managers = {ui, twin}; backend.active = function() return true end
ok, why = stash.open(); assert(ok == false and why:find("More than one") and #ui.calls + #twin.calls == 0)
fresh(); backend.active = function() error("op failed") end
assert(stash.open() == false and #ui.calls == 0)

-- busy player, or any inventory already on screen (the native open toggles): nothing is dispatched
fresh(); pawn.busy = true; assert(stash.open() == false and #ui.calls == 0)
fresh(); inventory.shown = true
ok, why = stash.open(); assert(ok == false and why == "Close the inventory first." and #ui.calls == 0)
fresh(); inventory.shown = true; inventory.LootGridWidget.shown = false
ok, why = stash.open(); assert(ok == false and why == "Close the inventory first." and #ui.calls == 0)
fresh({fail = true, show = false}); ok, why = stash.open(); assert(ok == false and why:find("handoff failed"))

-- a session change while pending ends the request without success; the reset hooks are the only hooks
fresh({show = false}); request()
pc.Pawn = obj(); tick()
assert(#got == 1 and got[1][1] == false and got[1][3] == true and not stash.isPending())
fresh({show = false}); request(); map()
assert(#got == 1 and got[1][1] == false)
local count = 0; for _ in pairs(hooks) do count = count + 1 end
assert(count == 1 and map)

print("stash: helper-only direct handoff, exact shown UID, single call, reset hooks only, no spawn passed")
