-- Run from the project root: lua tests/game_driver_test.lua
package.path = "runtime/?.lua;" .. package.path
local calls, present, hooked = {}, {}, nil
local function fake(class)
    return setmetatable({ IsValid = function() return true end }, { __index = function(_, fn)
        return function(_, ...)
            if fn == "XBoom" then error("bad") end
            calls[#calls + 1] = { class, fn, ... }
        end
    end })
end
function FindFirstOf(class) return present[class] and fake(class) or nil end
function RegisterHook(path, pre, post) hooked = {path, pre, post} end
local premap
function RegisterLoadMapPreHook(cb) premap = cb end
local driver = require("game_driver")
do local ok, why = driver.open_stash(); assert(not ok and why == "Skif's Stash unavailable") end -- no stash module packaged

-- a missing manager is a reported failure, not a crash
local ok, reason = driver.cheat_apply("god_mode", true)
assert(not ok and reason:find("CustomConsoleManagerBuild"))

-- god mode must not go back to XSetGodMode: retail ships it as an empty function
present.CustomConsoleManagerRK, present.CustomConsoleManagerBuild = true, true
assert(driver.cheat_apply("god_mode", true))
assert(calls[1][1] == "CustomConsoleManagerBuild" and calls[1][2] == "XSetFactionGodMode")
assert(calls[1][3] == "Player" and calls[1][4] == true)
assert(driver.cheat_apply("noclip", false))
assert(calls[2][2] == "XSetNoClipGSC" and calls[2][3] == false and calls[2][4] > 0)

-- the five effect cheats apply and remove their own SID through the reflected effect functions
present.CustomConsoleManagerMH = true
assert(driver.cheat_apply("no_hunger", true))
assert(calls[3][1] == "CustomConsoleManagerRK" and calls[3][2] == "XApplyEffectOnPlayer" and calls[3][3] == "ZoneIndexer_NoHunger")
assert(driver.cheat_apply("no_hunger", false))
assert(calls[4][1] == "CustomConsoleManagerMH" and calls[4][2] == "XRemoveEffectFromPlayer" and calls[4][3] == "ZoneIndexer_NoHunger")
local sids = {}
for _, id in ipairs({ "no_hunger", "no_thirst", "no_radiation", "no_recoil", "no_spread" }) do
    assert(driver.cheat_apply(id, true)); sids[calls[#calls][3]] = true
end
local n = 0; for _ in pairs(sids) do n = n + 1 end; assert(n == 5)
assert(driver.cheat_apply("fly", true) == false)

assert(not driver.weather_force("clear"))
present.CustomConsoleManagerDR = true
for preset, index in pairs({clear=0, cloudy=1, fog=2, rain=5}) do
    assert(driver.weather_force(preset))
    local call = calls[#calls]
    assert(#call==3 and call[1]=="CustomConsoleManagerDR" and call[2]=="XForceWeather" and call[3]==index)
end
assert(driver.weather_lock(true))
assert(calls[#calls][1]=="CustomConsoleManagerRK" and calls[#calls][2]=="XSetWeatherLocked" and calls[#calls][3]==true)
assert(driver.weather_lock(false) and calls[#calls][3]==false)
local beforeWeather=#calls
assert(not driver.weather_force("Emission") and not driver.weather_lock("false") and #calls==beforeWeather)

assert(not driver.time_set(12))
present.CustomConsoleManagerAA = true
for _, hour in ipairs({0, 12, 23}) do
    assert(driver.time_set(hour))
    local call = calls[#calls]
    assert(call[1]=="CustomConsoleManagerAA" and call[2]=="XSetWeatherTime" and call[3]==hour and call[4]==0 and call[5]==0)
end
local beforeTime=#calls
for _, bad in ipairs({-1, 24, 1.5, "12", false}) do assert(not driver.time_set(bad)) end
assert(not driver.time_set(nil) and #calls==beforeTime)

-- no readback is exposed, session hook is registered, probe reports presence
assert(driver.cheat_read("god_mode") == nil)
local fired = 0
driver.on_session_change(function() fired = fired + 1 end)
assert(hooked[1]:find("ClientRestart")); hooked[2](); assert(fired == 0)
hooked[3](); premap(); assert(fired == 2)
local seen = driver.probe()
assert(seen.CustomConsoleManagerRK == true and seen.PlayerStash == false)

-- native handoffs stay unavailable through this driver, and it plugs into both modules
local native, cheats = require("native"), require("cheats")
native.bind(driver); cheats.bind(driver)
package.loaded.disposal = nil; package.preload.disposal = function() error("not packaged") end
ok, reason = native.open("disposal"); assert(not ok and reason == "Disposal unavailable")
package.preload.disposal = nil
package.loaded.disposal = { open = function(cb) return nil, "pending" end }
ok, reason = native.open("disposal", function() end); assert(ok == nil and reason == "pending")
package.loaded.disposal = nil
ok, reason = cheats.set("god_mode", true); assert(ok and reason:find("unconfirmed"))

-- a stash module that appears later is picked up at call time; a broken one is unavailable, not an error
package.loaded.stash = { open = function() return true, "opened" end }
ok, reason = native.open("stash"); assert(ok and reason == "opened")
package.loaded.stash = { open = function(cb) cb(false, "not visible"); return nil, "pending" end }
local seen
ok, reason = native.open("stash", function(o, w) seen = w end); assert(ok == nil and reason == "pending" and seen == "not visible")
package.loaded.stash = { }
ok, reason = native.open("stash"); assert(not ok and reason == "Skif's Stash unavailable")

print("game_driver_test: ok")
