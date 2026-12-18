-- Run from the project root: lua tests/cheats_test.lua
package.path = "runtime/?.lua;" .. package.path
local cheats = require("cheats")

local log, fail, game, readback, session_cb
local driver = {
    cheat_apply = function(id, on)
        if id == "no_recoil" then return false, "unsupported" end
        if fail then return false, "boom" end
        log[#log + 1] = id .. (on and "+" or "-")
        game[id] = on
        return true
    end,
    cheat_read = function(id)
        if readback == "none" then return nil end
        if readback == "stuck" then return false end
        return game[id] == true
    end,
    on_session_change = function(cb) session_cb = cb end,
}
local function fresh() log, fail, game, readback = {}, false, {}, nil; cheats.bind(driver); log = {} end

-- all seven exist and default off
fresh()
assert(#cheats.ids() == 7)
for _, id in ipairs(cheats.ids()) do assert(cheats.get(id) == false, id) end

-- unknown id and no driver
assert(cheats.set("fly", true) == false)
cheats.bind(nil); assert(cheats.set("god_mode", true) == false); assert(cheats.reset() == false); fresh()

-- on then off runs one call each, repeat is a no-op, readback confirms
local ok, reason = cheats.set("god_mode", true); assert(ok and reason == "applied" and cheats.get("god_mode"))
assert(cheats.set("god_mode", true)); assert(#log == 1)
assert(cheats.set("god_mode", true, true)); assert(#log == 2 and table.remove(log) == "god_mode+") -- resend reaches the game
assert(cheats.set("god_mode", false)); assert(not cheats.get("god_mode") and log[2] == "god_mode-")

-- hunger and thirst are independent
fresh()
assert(cheats.set("no_hunger", true)); assert(not cheats.get("no_thirst") and game.no_thirst == nil)
assert(cheats.set("no_thirst", true)); assert(cheats.set("no_hunger", false))
assert(cheats.get("no_thirst") and game.no_thirst == true and game.no_hunger == false)

-- readback: none is reported as unconfirmed, a refused change fails and stays off
fresh(); readback = "none"
ok, reason = cheats.set("noclip", true); assert(ok and reason:find("unconfirmed") and cheats.get("noclip"))
fresh(); readback = "stuck"
ok, reason = cheats.set("noclip", true); assert(not ok and not cheats.get("noclip"))

-- unsupported and failed game calls leave state unchanged
fresh()
ok, reason = cheats.set("no_recoil", true); assert(not ok and reason == "unsupported" and not cheats.get("no_recoil"))
fail = true; assert(cheats.set("noclip", true) == false and not cheats.get("noclip"))

-- reset restores everything
fresh()
cheats.set("god_mode", true); cheats.set("noclip", true); cheats.set("no_hunger", true)
assert(cheats.reset()); for _, id in ipairs(cheats.ids()) do assert(not cheats.get(id)) end
assert(game.god_mode == false and game.noclip == false and game.no_hunger == false)

-- a failed restore is owed, reported, never re-enabled, and retried before the next change
fresh(); cheats.set("god_mode", true); fail = true
ok, reason = cheats.reset(); assert(not ok and reason:find("god_mode"))
assert(not cheats.get("god_mode") and cheats.owed()[1] == "god_mode")
assert(cheats.set("god_mode", true) == false) -- cannot enable over an outstanding restore
assert(cheats.set("god_mode", false) == false) -- "unchanged" would incorrectly confirm the failed restore
fail = false; log = {}
assert(cheats.set("noclip", true)); assert(log[1] == "god_mode-" and #cheats.owed() == 0)

-- a session change restores, keeps failures owed, and only ever sends "off" afterwards
fresh(); cheats.set("god_mode", true); cheats.set("no_thirst", true); log = {}
session_cb(); assert(#log == 2 and not cheats.get("god_mode") and not cheats.get("no_thirst"))
fresh(); cheats.set("god_mode", true); fail = true; session_cb()
assert(cheats.owed()[1] == "god_mode"); fail = false; log = {}
session_cb(); assert(#log == 1 and log[1] == "god_mode-" and #cheats.owed() == 0)

-- Outstanding restores survive a detached driver. An old session listener cannot reset its successor.
fresh(); assert(cheats.set("god_mode", true))
local outgoing = session_cb
fail = true; cheats.bind(nil)
assert(#cheats.owed() == 1 and game.god_mode)
fail = false; cheats.bind(driver)
assert(#cheats.owed() == 0 and game.god_mode == false)
assert(cheats.set("noclip", true))
outgoing(); assert(game.noclip and cheats.get("noclip"))
session_cb(); assert(not game.noclip and not cheats.get("noclip"))

-- a restore that fails on the outgoing driver stays owed across a rebind and is settled by the new one
local function mk(name)
    local d = { log = {}, fail = false }
    d.cheat_apply = function(id, on)
        if d.fail then return false, "boom" end
        d.log[#d.log + 1] = name .. ":" .. id .. (on and "+" or "-"); return true
    end
    d.on_session_change = function(cb) d.cb = cb end
    return d
end
local a, b = mk("a"), mk("b")
cheats.bind(a); assert(cheats.set("god_mode", true))
a.fail = true; cheats.bind(b)
assert(#cheats.owed() == 0 and b.log[1] == "b:god_mode-")

-- a hook registered by a replaced binding does nothing
assert(cheats.set("noclip", true)); local before = #b.log
a.cb(); assert(#b.log == before and cheats.get("noclip"))

-- while a restore is owed, "off" is reported as not done instead of "unchanged"
b.fail = true; assert(cheats.reset() == false)
ok, reason = cheats.set("noclip", false); assert(ok == false and reason:find("restore"))
b.fail = false; assert(cheats.reset())

print("cheats_test: ok")
