-- Run from the project root: lua tests/weapons_test.lua
package.path = "runtime/?.lua;" .. package.path

-- Effects on the fake Skif, every console call, names the game refuses outright, and names whose
-- call takes effect and then throws (an error raised after the command already ran).
local on, log, refuse, late = {}, {}, {}, {}
local function manager(fn, change)
    return {IsValid = function() return true end, [fn] = function(_, name)
        log[#log + 1] = fn .. " " .. name
        if refuse[name] or refuse[fn] then error("refused") end
        on[name] = change
        if late[name] then error("threw after running") end
    end}
end
local managers = {
    CustomConsoleManagerRK = manager("XApplyEffectOnPlayer", true),
    CustomConsoleManagerMH = manager("XRemoveEffectFromPlayer", nil),
}
function FindFirstOf(class) return managers[class] end

local playerClass = {IsValid = function() return true end}
function StaticFindObject(path) return path == "/Script/Stalker2.PC" and playerClass or nil end
local function object(address)
    return {IsValid = function() return true end, GetAddress = function() return address end}
end
local world, pc = object(100), object(200)
function pc:GetWorld() return world end
function pc:IsLocalPlayerController() return not self.remote end
local function pawn(address, name)
    local p = object(address)
    function p:GetFullName() return name end
    function p:IsA(class) return class == playerClass and not self.npc end
    function p:GetController() return self.controller or pc end
    function p:GetWorld() return self.world or world end
    return p
end
pc.Pawn = pawn(1, "PC first")
package.preload.UEHelpers = function() return {GetPlayerController = function() return pc end} end
local weapons = require("weapons")

local IDS = {"reload_speed", "ads_time", "equip_speed", "holster_speed"}
local function active()
    local names = {}
    for name in pairs(on) do names[#names + 1] = name end
    table.sort(names)
    return table.concat(names, ",")
end
local function row(id)
    for _, r in ipairs(weapons.snapshot()) do if r.id == id then return r end end
end
local function calls(pattern)
    local n = 0
    for _, line in ipairs(log) do if line:find(pattern, 1, true) then n = n + 1 end end
    return n
end

-- Loading the module and resetting an untouched session call nothing.
assert(weapons.reset() and #log == 0)

-- The first snapshot of a session removes our own names for the shown settings (a step left by an
-- earlier script instance cannot be seen), and nobody else's. Later snapshots call nothing.
on.ZoneIndexer_WB_reload_speed_200 = true -- stale, from before a Lua restart
on.SomeOtherMod_ReloadFast = true
local rows = weapons.snapshot()
assert(#rows == 4 and active() == "SomeOtherMod_ReloadFast")
assert(#log == 24 and calls("XApplyEffectOnPlayer") == 0 and calls("SomeOtherMod") == 0 and calls("_100") == 0)
log = {}
weapons.snapshot()
assert(#log == 0)
-- Four rows in the agreed order and shape; the default is the original speed.
for i, id in ipairs(IDS) do
    local r = rows[i]
    assert(r.id == id and r.kind == "slider" and r.min == 0.5 and r.max == 2 and r.step == 0.25
        and r.value == 1 and r.default == 1 and r.ready == true and r.status == nil
        and r.unit == "\195\151" and r.group == "Weapon Handling")
end
assert(rows[2].description:find("standard sights") and rows[2].description:find("Lower is faster"))
for _, i in ipairs({1, 3, 4}) do assert(rows[i].description:find("Higher is faster"))
end

-- Only exact 0.25 steps from 0.5 to 2 are accepted; nothing else reaches the game.
for _, bad in ipairs({0.25, 2.25, 1.1, 0.6, 0 / 0, "1.5", -1}) do assert(not weapons.set("reload_speed", bad)) end
assert(not weapons.set("nope", 1.5) and #log == 0)

-- With the setting known clean, a first step is a single apply.
assert(weapons.set("reload_speed", 1.5) and #log == 1)
assert(active() == "SomeOtherMod_ReloadFast,ZoneIndexer_WB_reload_speed_150")
assert(row("reload_speed").value == 1.5)

-- Afterwards one step is swapped for another: remove the old, then apply the new. Never two at once.
log = {}
assert(weapons.set("reload_speed", 0.5))
assert(log[1] == "XRemoveEffectFromPlayer ZoneIndexer_WB_reload_speed_150"
    and log[2] == "XApplyEffectOnPlayer ZoneIndexer_WB_reload_speed_50" and #log == 2)
assert(active() == "SomeOtherMod_ReloadFast,ZoneIndexer_WB_reload_speed_50")
-- The same value again does nothing.
log = {}
assert(weapons.set("reload_speed", 0.5) and #log == 0)

-- Settings are independent.
assert(weapons.set("ads_time", 0.75) and weapons.set("equip_speed", 2) and weapons.set("holster_speed", 1.25))
assert(active() == "SomeOtherMod_ReloadFast,ZoneIndexer_WB_ads_time_75,ZoneIndexer_WB_equip_speed_200,"
    .. "ZoneIndexer_WB_holster_speed_125,ZoneIndexer_WB_reload_speed_50")
-- Exactly the six agreed names per setting exist; 100 is never a name.
for _, id in ipairs(IDS) do
    for _, percent in ipairs({50, 75, 125, 150, 175, 200}) do
        log = {}
        assert(weapons.set(id, 1) and weapons.set(id, percent / 100))
        assert(log[#log] == ("XApplyEffectOnPlayer ZoneIndexer_WB_%s_%d"):format(id, percent), id .. percent)
    end
    assert(weapons.set(id, 1))
end
assert(calls("_100") == 0)
assert(weapons.set("reload_speed", 0.5) and weapons.set("ads_time", 0.75) and weapons.set("equip_speed", 2)
    and weapons.set("holster_speed", 1.25))

-- 1 and resetSetting remove the step and apply nothing.
log = {}
assert(weapons.set("ads_time", 1) and row("ads_time").value == 1 and not on.ZoneIndexer_WB_ads_time_75)
assert(weapons.resetSetting("equip_speed") and not on.ZoneIndexer_WB_equip_speed_200)
assert(calls("XApplyEffectOnPlayer") == 0)

-- A failed call has an unknown outcome, so the setting becomes dirty: not ready, Reset enabled, and
-- only a clean six-name sweep makes it known again.
local function unknownRow(id)
    local r = row(id)
    return r.ready == false and r.resetReady == true and r.status:find("unknown") ~= nil
end

-- Removing the old step fails outright: the step is still there, the row is unknown, nothing applied.
refuse.ZoneIndexer_WB_reload_speed_50 = true
local ok, why = weapons.set("reload_speed", 1.75)
assert(not ok and why:find("unknown") and unknownRow("reload_speed"))
assert(on.ZoneIndexer_WB_reload_speed_50 and not on.ZoneIndexer_WB_reload_speed_175)
log = {}
weapons.snapshot()
assert(#log == 0) -- a dirty row is not swept again by drawing it
local good, failed = weapons.reset()
assert(not good and failed[1] == "reload_speed" and #failed == 1 and not on.ZoneIndexer_WB_holster_speed_125)
refuse = {}
assert(weapons.resetSetting("reload_speed") and row("reload_speed").ready == true and active() == "SomeOtherMod_ReloadFast")

-- Removing the old step takes effect and then throws: the step is gone but that cannot be known.
assert(weapons.set("reload_speed", 0.5))
late.ZoneIndexer_WB_reload_speed_50 = true
ok, why = weapons.set("reload_speed", 1.75)
assert(not ok and why:find("unknown") and unknownRow("reload_speed"))
assert(not on.ZoneIndexer_WB_reload_speed_50 and not on.ZoneIndexer_WB_reload_speed_175)
late = {}
log = {}
assert(weapons.resetSetting("reload_speed") and calls("XRemoveEffectFromPlayer ZoneIndexer_WB_reload_speed_") == 6)
assert(row("reload_speed").ready == true and row("reload_speed").value == 1)

-- Applying the new step fails outright: nothing of ours is on Skif, but that cannot be known either.
refuse.ZoneIndexer_WB_reload_speed_175 = true
ok, why = weapons.set("reload_speed", 1.75)
assert(not ok and why:find("unknown") and unknownRow("reload_speed") and not on.ZoneIndexer_WB_reload_speed_175)
refuse = {}
assert(weapons.resetSetting("reload_speed") and row("reload_speed").ready == true)

-- Applying the new step takes effect and then throws: the step IS live while the record has none.
-- Reset must not short-circuit on "nothing recorded"; it sweeps the six names and removes it.
late.ZoneIndexer_WB_reload_speed_175 = true
ok, why = weapons.set("reload_speed", 1.75)
assert(not ok and why:find("unknown") and on.ZoneIndexer_WB_reload_speed_175 and unknownRow("reload_speed"))
late = {}
log = {}
assert(weapons.resetSetting("reload_speed") and not on.ZoneIndexer_WB_reload_speed_175)
assert(calls("XRemoveEffectFromPlayer ZoneIndexer_WB_reload_speed_") == 6 and calls("SomeOtherMod") == 0)
-- The same through reset(): the dirty setting is cleaned up although no value is recorded.
late.ZoneIndexer_WB_reload_speed_175 = true
assert(not weapons.set("reload_speed", 1.75) and on.ZoneIndexer_WB_reload_speed_175)
late = {}
good, failed = weapons.reset()
assert(good and #failed == 0 and not on.ZoneIndexer_WB_reload_speed_175 and row("reload_speed").ready == true)
-- A dirty setting can also go straight to a new step: sweep, then apply.
late.ZoneIndexer_WB_reload_speed_175 = true
assert(not weapons.set("reload_speed", 1.75))
late = {}
assert(weapons.set("reload_speed", 1.25) and active() == "SomeOtherMod_ReloadFast,ZoneIndexer_WB_reload_speed_125")
assert(weapons.resetSetting("reload_speed"))

-- reset removes every step of ours and nothing else; a second reset calls nothing.
assert(weapons.set("reload_speed", 2) and weapons.set("ads_time", 0.5))
assert(weapons.reset() and active() == "SomeOtherMod_ReloadFast")
log = {}
assert(weapons.reset() and #log == 0)

-- Without a snapshot first (hot reload, then a direct set): the sweep runs inside set. A sweep that
-- fails applies nothing, shows the row as not ready, and is repeated in full next time.
weapons.invalidate()
refuse.ZoneIndexer_WB_ads_time_175 = true
log = {}
assert(not weapons.set("ads_time", 1.5) and calls("XApplyEffectOnPlayer") == 0)
local unknown = row("ads_time")
assert(unknown.ready == false and unknown.status:find("unknown") and row("reload_speed").ready == true)
-- The row tells the player to Reset, so Reset stays enabled. While the game still refuses, Reset
-- fails, applies nothing and leaves the row unknown; once it can remove the names, it clears the row.
assert(unknown.resetReady == true and row("reload_speed").resetReady == true)
log = {}
assert(not weapons.resetSetting("ads_time") and calls("XApplyEffectOnPlayer") == 0)
assert(row("ads_time").ready == false and row("ads_time").resetReady == true)
on.ZoneIndexer_WB_ads_time_125 = true -- the stale step the failed sweep could not rule out
refuse = {}
log = {}
assert(weapons.resetSetting("ads_time") and calls("XRemoveEffectFromPlayer ZoneIndexer_WB_ads_time_") == 6)
assert(calls("XApplyEffectOnPlayer") == 0 and calls("SomeOtherMod") == 0 and not on.ZoneIndexer_WB_ads_time_125)
local cleared = row("ads_time")
assert(cleared.ready == true and cleared.status == nil and cleared.value == 1 and on.SomeOtherMod_ReloadFast)
assert(weapons.set("ads_time", 1.5) and #log == 7)

-- A new pawn is a new session: the record is forgotten, nothing is called until the next change,
-- and that change sweeps again.
-- reset() without the pawn the steps were put on cannot remove them: it reports them, calls nothing.
local first = pc.Pawn
pc.Pawn = nil
log = {}
good, failed = weapons.reset()
assert(not good and #failed == 1 and failed[1] == "ads_time" and #log == 0)
pc.Pawn = pawn(1, "PC second") -- same address, different object
good, failed = weapons.reset()
assert(not good and failed[1] == "ads_time" and #log == 0)
assert(weapons.reset() and #log == 0) -- reported once; the new pawn's session has nothing pending
assert(weapons.set("ads_time", 1.25) and calls("XRemoveEffectFromPlayer ZoneIndexer_WB_ads_time_") == 6)

-- Same address, same name, same controller, but the old pawn object has died (world and name
-- reuse): still a new session. What was owed is reported, and nothing is removed from the new pawn.
local second = pc.Pawn
second.IsValid = function() return false end
local twin = pawn(1, "PC second")
pc.Pawn = twin
log = {}
good, failed = weapons.reset()
assert(not good and failed[1] == "ads_time" and #log == 0)
-- A different world with everything else equal is a new session too.
assert(weapons.set("ads_time", 1.5))
local otherWorld = object(101)
twin.world = otherWorld
pc.GetWorld = function() return otherWorld end
log = {}
good, failed = weapons.reset()
assert(not good and failed[1] == "ads_time" and #log == 0)
twin.world = nil
pc.GetWorld = function() return world end

-- invalidate forgets without calling the game.
log = {}
weapons.invalidate()
assert(#log == 0 and weapons.reset() and #log == 0)

-- Commands that target "the player" are only sent while that is provably Skif.
for _, flag in ipairs({"npc", "controller", "world"}) do
    pc.Pawn[flag] = flag == "npc" or object(300)
    log = {}
    assert(#weapons.snapshot() == 0 and not weapons.set("ads_time", 1.5) and #log == 0, flag)
    pc.Pawn[flag] = nil
end
pc.remote = true
assert(#weapons.snapshot() == 0 and not weapons.set("ads_time", 1.5))
pc.remote = nil

-- No pawn, or no console manager: refused, nothing recorded.
pc.Pawn = nil
assert(#weapons.snapshot() == 0 and not weapons.set("ads_time", 1.5) and weapons.reset())
pc.Pawn = pawn(2, "PC third")
local rk = managers.CustomConsoleManagerMH
managers.CustomConsoleManagerMH = nil
ok, why = weapons.set("ads_time", 1.5)
assert(not ok and why:find("not present") and row("ads_time").value == 1)
managers.CustomConsoleManagerMH = rk

-- Exactly the four release settings exist; any other id is refused by every entry point.
for _, id in ipairs({"recoil", "spread", "fire_rate", "ads_speed", "reload_time", ""}) do
    log = {}
    assert(not weapons.set(id, 1.5) and not weapons.resetSetting(id) and #log == 0, id)
end
assert(#weapons.snapshot() == 4)

print("weapons_test: ok")
