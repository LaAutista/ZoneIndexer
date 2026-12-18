-- Run from the project root: lua tests/disposal_test.lua
package.path = "runtime/?.lua;" .. package.path
local n = 0
local function obj()
    n = n + 1
    local address = n
    return { IsValid = function(self) return not self.dead end, GetAddress = function() return address end }
end
local world, pc, pawn, manager, mediator = obj(), obj(), obj(), obj(), obj()
pc.Pawn = pawn
function pawn:GetWorld() return world end
function pawn:IsInteractionInProgress() return self.busy end
function world:SpawnActor() error("nothing may be spawned") end

local PERSONAL, BIN, OTHER = 0x38000000 + 5, 0x38000000 + 9, 0x38000000 + 30
local loops, opened, hooks, mapHook = {}, {}, {}, nil
-- The screen: `viewUp` is the inventory view being on screen, `shown` the container its loot panel shows.
local viewUp, shown = false, nil
local game            -- the helper's side: the bin, its contents, and what happened to it
local widget, other = obj(), obj()
function widget:GetWorld() return world end
function widget:GetOwningPlayer() return game.foreignView and obj() or pc end
function other:GetWorld() return world end
function other:GetOwningPlayer() return pc end
local function close() viewUp, shown = false, nil end       -- the view is torn down: a genuine close
function manager:OnOpenLootMenu(uid)
    if game.throw then error("no menu") end
    opened[#opened + 1] = uid.UID
    if game.show then viewUp, shown = true, game.showUid or uid.UID end
end
function mediator:MakeItemContainerUID(id) return { UID = game.badHandle and 0 or id } end
function FindAllOf(name) assert(name == "W_Inventory_C"); return { widget } end
function FindFirstOf(name) error("FindFirstOf must not be used: " .. name) end
function StaticFindObject() return mediator end
function LoopAsync(_, fn) loops[#loops + 1] = fn end
function ExecuteInGameThread(fn) fn() end
local hookFails = false
function RegisterLoadMapPreHook(fn) if hookFails then error("no hook") end mapHook = fn end
function RegisterHook(path, pre, post)
    if hookFails then error("no hook") end
    assert(path == "/Script/Engine.PlayerController:ClientRestart")
    hooks[path] = post
end
local function pump(times)
    for _ = 1, times or 1 do
        for i = #loops, 1, -1 do if loops[i]() then table.remove(loops, i) end end
    end
end
local activePC, controllerSearches = pc, 0
local statics = obj()
function statics:GetPlayerController(w, index) assert(w == world and index == 0); return activePC end
package.preload.UEHelpers = function()
    return {GetPlayerController=function() controllerSearches=controllerSearches+1; return pc end,
        GetGameplayStatics=function() return statics end}
end
require("viewport").onScreen = function(w) return (w == widget and viewUp) or (w == other and game.otherUp == true) end
package.preload.stash = function()
    return {
        visibleLoot = function(w, only)
            if only then return only == widget and viewUp and shown and widget or nil end
            if viewUp and shown then return widget end
            if game.otherUp then return other end
        end,
        activeUIManager = function() if game.noManager then return nil, "The game's UI manager is unavailable." end return manager end,
    }
end
local native = {}
package.preload.technician_backend = function() return native end
local disposal = require("disposal")

-- Without session-invalidation hooks there is no Disposal at all.
hookFails = true
native.available = function() return true end
for _, name in ipairs({ "disposalCapabilities", "disposalBin", "disposalCount", "disposalDestroy", "disposalReset",
    "disposalReturn", "personalStashUID", "visibleLootUID" }) do native[name] = function() return 3 end end
do local ok, why = disposal.open(); assert(ok == false and why == "Disposal unavailable") end
hookFails = false

local function reset(o)
    loops, opened = {}, {}
    viewUp, shown = false, nil
    game = { caps = 3, nextBin = BIN, bin = nil, count = 0, show = true, destroyed = {}, destroyCalls = 0,
        binCalls = 0, resets = 0, returns = 0 }
    for k, v in pairs(o or {}) do game[k] = v end
    pawn.busy, pc.Pawn = false, pawn
    native.available = function() return true end
    native.disposalCapabilities = function() return game.caps end
    native.disposalBin = function()
        game.binCalls = game.binCalls + 1
        assert(game.bin == nil, "a new open must not continue with an earlier handle")
        game.bin, game.count = game.nextBin, 0
        return game.bin
    end
    native.disposalCount = function() if not game.bin or game.lost then return -1 end return game.count end
    native.disposalDestroy = function(...)
        assert(select("#", ...) == 0, "Lua must never choose what is destroyed")
        game.destroyCalls = game.destroyCalls + 1
        if not game.bin then return -1 end
        if game.destroyFails then return -6 end
        game.destroyed[#game.destroyed + 1] = game.count
        game.bin, game.count = nil, 0
        return 1
    end
    native.disposalReset = function() game.resets = game.resets + 1; game.bin = nil; return 0 end
    native.disposalReturn = function(w)
        assert(w == widget or w == other, "give-back needs a visible inventory view")
        game.returnedThrough = w
        game.returns = game.returns + 1
        if game.returnFails then return game.count end
        game.count = 0
        return 0
    end
    native.personalStashUID = function() return PERSONAL end
    native.visibleLootUID = function(w) assert(w == widget); if game.unreadable then return nil end return shown end
end
local function drain() close(); pump(3) end
local got
local function request() got = {}; return disposal.open(function(a, b, c) got[#got + 1] = { a, b, c } end) end
local function total() local sum = 0; for _, c in ipairs(game.destroyed) do sum = sum + c end return sum end

-- Without both capabilities, or with an incomplete or unavailable helper, the game is not touched.
for _, caps in ipairs({ 0, 1, 2, "x" }) do
    reset({ caps = caps })
    local ok, why = disposal.open()
    assert(ok == false and why == "Disposal unavailable" and game.binCalls == 0 and #opened == 0)
    assert(disposal.available() == false)
end
reset(); assert(disposal.available() == true)

-- Idle polling resolves the owner through this world's player list. A controller switch leaves the bin alone.
reset(); assert(disposal.open()); game.count=2
local searchesAtOpen=controllerSearches
pump(40); assert(controllerSearches==searchesAtOpen and disposal.isOpen())
activePC=obj(); pump(); assert(not disposal.isOpen() and game.destroyCalls==0 and game.count==2)
activePC=pc
for name, breakIt in pairs({
    unavailable = function() native.available = function() return false end end,
    noBin = function() native.disposalBin = nil end,
    noDestroy = function() native.disposalDestroy = nil end,
    noCount = function() native.disposalCount = nil end,
    noReset = function() native.disposalReset = nil end,
    noReturn = function() native.disposalReturn = nil end,
    noShown = function() native.visibleLootUID = nil end,
}) do
    reset(); breakIt()
    local ok, why = disposal.open()
    assert(ok == false and why == "Disposal unavailable" and game.binCalls == 0 and #opened == 0, name)
end

-- Open on the helper's fresh bin; a genuine close destroys the bin with its leftovers, once.
reset()
local ok, why = disposal.open()
assert(ok == true and opened[1] == BIN and #opened == 1 and disposal.isOpen() and game.binCalls == 1, why)
game.count = 3; pump()
assert(game.destroyCalls == 0)                              -- still open: nothing destroyed
close(); pump(2)
assert(game.destroyCalls == 1 and total() == 3 and not disposal.isOpen())
pump(3); assert(game.destroyCalls == 1)
-- A single frame without the view is not a close: nothing is destroyed, and the session carries on.
reset(); assert(disposal.open()); game.count = 3; pump()
close(); pump(); assert(game.destroyCalls == 0 and disposal.isOpen())
viewUp, shown = true, BIN; pump(3); assert(game.destroyCalls == 0 and disposal.isOpen())
close(); pump(); viewUp, shown = true, BIN; pump(); close(); pump()   -- misses must be consecutive
assert(game.destroyCalls == 0 and disposal.isOpen())
pump(); assert(game.destroyCalls == 1 and total() == 3)
-- Hidden loot panel with the inventory still on screen is an interruption, not a close: after two
-- observations the contents go back to Skif and only the emptied bin is retired.
reset(); assert(disposal.open()); game.count = 2; pump()
shown = nil; pump(); assert(game.returns == 0 and game.destroyCalls == 0 and disposal.isOpen())
pump(); assert(game.returns == 1 and game.returnedThrough == widget and total() == 0 and not disposal.isOpen())
-- One hidden-panel frame followed by the panel coming back changes nothing.
reset(); assert(disposal.open()); game.count = 2; pump()
shown = nil; pump(); shown = BIN; pump(2); assert(game.returns == 0 and disposal.isOpen())
close(); pump(2); assert(total() == 2)
-- The same view coming back on another container: contents returned, not destroyed.
reset(); assert(disposal.open()); game.count = 4; pump()
shown = nil; pump(); shown = OTHER; pump()
assert(game.returns == 1 and total() == 0 and not disposal.isOpen())
-- Our view torn down while a different view shows loot: also an interruption, returned through that view.
reset(); assert(disposal.open()); game.count = 4; pump()
viewUp, shown = false, nil; game.otherUp = true; pump(2)
assert(game.returns == 1 and game.returnedThrough == other and total() == 0 and not disposal.isOpen())
-- Give-back only goes through a view owned by the player who opened the bin; otherwise the bin is left alone.
reset({ foreignView = true }); assert(disposal.open()); game.count = 4; pump()
shown = OTHER; pump()
assert(game.returns == 0 and game.destroyCalls == 0 and game.count == 4 and not disposal.isOpen())
-- A genuine close retires an empty bin too.
reset(); assert(disposal.open()); close(); pump(2)
assert(game.destroyCalls == 1 and total() == 0 and game.bin == nil)
-- Items taken back out are simply not in the bin any more.
reset(); assert(disposal.open()); game.count = 5; pump(); game.count = 2; close(); pump(2)
assert(total() == 2)
-- A refused destroy is reported once, the handle is dropped, and nothing is retried.
reset({ destroyFails = true }); assert(disposal.open()); game.count = 4; close(); pump(4)
assert(game.destroyCalls == 1 and #game.destroyed == 0 and game.resets >= 2 and not disposal.isOpen())

-- Every open starts from a new bin.
reset(); assert(disposal.open()); drain(); assert(disposal.open() and game.binCalls == 2); drain()

-- The bin must be a real container and can never be Skif's stash.
for _, bad in ipairs({ 9, 0x30000009, -1, 1.5 }) do
    reset({ nextBin = bad })
    ok, why = disposal.open()
    assert(ok == false and #opened == 0 and game.destroyCalls == 0, tostring(bad))
end
reset({ nextBin = PERSONAL }); ok, why = disposal.open()
assert(ok == false and why:find("Skif's stash") and #opened == 0 and game.destroyCalls == 0 and game.bin == nil)
-- Failures after the bin exists retire the empty bin and never open anything.
reset({ badHandle = true }); assert(disposal.open() == false and #opened == 0 and game.destroyCalls == 1 and total() == 0)
reset({ noManager = true }); ok, why = disposal.open()
assert(ok == false and why:find("UI manager") and #opened == 0 and game.destroyCalls == 1)

-- Guards: busy player, any inventory already up (the native open toggles), one session at a time.
reset(); pawn.busy = true; assert(disposal.open() == false and game.binCalls == 0)
reset(); viewUp = true; ok, why = disposal.open(); assert(ok == false and why == "Close the inventory first." and game.binCalls == 0)
reset(); assert(disposal.open()); assert(disposal.open() == false and #opened == 1 and game.binCalls == 1); drain()

-- Deferred view: pending, one callback, exactly one native open, and the close still destroys.
reset({ show = false })
ok, why = request(); assert(ok == nil and why == "pending" and #got == 0)
pump(3); assert(#got == 0)
viewUp, shown = true, BIN; pump(); assert(#got == 1 and got[1][1] == true and #opened == 1)
game.count = 1; close(); pump(2); assert(total() == 1)
-- A binding that is not readable yet waits; it is not a denial.
reset({ unreadable = true }); ok, why = request(); assert(ok == nil); pump(3); assert(#got == 0)
game.unreadable = false; pump(); assert(got[1][1] == true); drain()

-- Never shown: the empty bin is retired, nothing else happens.
reset({ show = false }); request(); pump(60)
assert(#got == 1 and got[1][1] == false and game.destroyCalls == 1 and total() == 0 and not disposal.isOpen())
-- Another container's screen appears instead: ours is retired empty, theirs is left alone.
reset({ showUid = PERSONAL })
ok, why = request(); assert(ok == false and why:find("different loot screen") and total() == 0 and game.bin == nil)
close(); pump(3); assert(game.destroyCalls == 1)       -- the stash closing later is none of our business
reset({ throw = true }); ok, why = disposal.open(); assert(ok == false and why:find("handoff failed") and total() == 0)

-- While open the binding is re-read every time. The view switching to another container is not a
-- disposal: the contents go back through the game's Take All and only the emptied bin is retired.
reset(); assert(disposal.open()); game.count = 6; pump()
shown = OTHER; pump()
assert(game.returns == 1 and total() == 0 and #game.destroyed == 1 and game.bin == nil and not disposal.isOpen())
close(); pump(3); assert(game.destroyCalls == 1)       -- the other container closing destroys nothing
-- If the contents cannot be returned the bin is left untouched, not destroyed.
reset({ returnFails = true }); assert(disposal.open()); game.count = 6; pump()
shown = OTHER; pump()
assert(game.returns == 1 and game.destroyCalls == 0 and game.count == 6 and not disposal.isOpen())

-- The helper losing the bin (slot gone or reused) ends the session without any destroy.
reset(); assert(disposal.open()); game.count = 2; game.lost = true; pump()
assert(game.destroyCalls == 0 and not disposal.isOpen()); close(); pump(2); assert(game.destroyCalls == 0)

-- Session changes never destroy: a new pawn, a map load, a pawn restart.
reset(); assert(disposal.open()); game.count = 7
pc.Pawn = obj(); pump()
assert(game.destroyCalls == 0 and game.bin == nil and not disposal.isOpen())
close(); pump(3); assert(game.destroyCalls == 0)
for _, fire in ipairs({ function() mapHook() end, function() hooks["/Script/Engine.PlayerController:ClientRestart"]() end }) do
    reset(); assert(disposal.open()); game.count = 7
    fire()
    assert(game.destroyCalls == 0 and game.bin == nil and not disposal.isOpen())
    close(); pump(3); assert(game.destroyCalls == 0)
    reset({ show = false }); request(); fire()
    assert(#got == 1 and got[1][1] == false and got[1][3] == true and game.destroyCalls == 0)
end
-- With nothing open the hooks still drop any helper handle.
reset(); mapHook(); assert(game.resets == 1 and game.destroyCalls == 0)
print("disposal_test: ok")
