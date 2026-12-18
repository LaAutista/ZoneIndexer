-- Zone Indexer UE4SS driver for cheats and native-menu dispatch.
-- It calls reflected UFunctions on the game's own console-manager objects through UE4SS's Lua API.
-- Dispatch gameplay work on the game thread (ExecuteInGameThread).
--
-- Signatures come from the public generated SDK headers (Source/Stalker2/Public). Whether the shipping
-- 2.1 build still instantiates these managers is UNVERIFIED until driver.probe() is run in game.
local driver = {}

-- XSetNoClipGSC writes Speed into Skif's movement component as the fly speed in cm/s (and Speed x 20 into the
-- next-but-one float), so 1.0 left him hovering in place (evidence/noclip.md). About twice a sprint.
local NOCLIP_SPEED = 1200.0

local function object(class)
    local found = FindFirstOf(class)
    if found and found:IsValid() then return found end
    return nil
end

local function call(class, fn, ...)
    local target = object(class)
    if not target then return false, class .. " is not present in this session" end
    local args = table.pack(...)
    local ok, err = pcall(function() return target[fn](target, table.unpack(args, 1, args.n)) end)
    if not ok then return false, fn .. " failed: " .. tostring(err) end
    return true
end

-- EWeather values from the game's reflected SDK.
local weatherPresets = {clear=0, cloudy=1, fog=2, rain=5}

function driver.weather_force(preset)
    local weather = weatherPresets[preset]
    if weather == nil then return false, "Unknown weather preset." end
    return call("CustomConsoleManagerDR", "XForceWeather", weather)
end

function driver.weather_lock(locked)
    if type(locked) ~= "boolean" then return false, "Invalid weather lock request." end
    return call("CustomConsoleManagerRK", "XSetWeatherLocked", locked)
end

-- Whole hours on the game's own clock, which always moves forward to the requested time.
function driver.time_set(hour)
    if math.type(hour) ~= "integer" or hour < 0 or hour > 23 then return false, "Invalid time of day." end
    return call("CustomConsoleManagerAA", "XSetWeatherTime", hour, 0, 0)
end

-- Named, non-saveable effects shipped in the Zone Indexer PAK (Codex). One SID per cheat keeps them independent.
local EFFECT = {
    no_recoil = "ZoneIndexer_NoRecoil",
    no_spread = "ZoneIndexer_NoSpread",
    no_hunger = "ZoneIndexer_NoHunger",
    no_thirst = "ZoneIndexer_NoThirst",
    no_radiation = "ZoneIndexer_NoRadiation",
}

function driver.cheat_apply(id, on)
    if id == "god_mode" then
        -- Retail ships XSetGodMode and XSetFullGodMode as empty functions (evidence/god-mode.md).
        -- The game's damage check reads the invulnerable flag of Skif's faction, and only Skif is in "Player".
        return call("CustomConsoleManagerBuild", "XSetFactionGodMode", "Player", on)
    elseif id == "noclip" then
        -- UCustomConsoleManagerBuild::XSetNoClipGSC(bool bNoClipGSC, float Speed)
        return call("CustomConsoleManagerBuild", "XSetNoClipGSC", on, NOCLIP_SPEED)
    elseif EFFECT[id] then
        -- UCustomConsoleManagerRK::XApplyEffectOnPlayer(FString) / UCustomConsoleManagerMH::XRemoveEffectFromPlayer(FString)
        if on then return call("CustomConsoleManagerRK", "XApplyEffectOnPlayer", EFFECT[id]) end
        return call("CustomConsoleManagerMH", "XRemoveEffectFromPlayer", EFFECT[id])
    end
    return false, "unsupported: unknown cheat"
end

-- The headers expose no getter for god mode, noclip or active player effects, so nothing can be
-- confirmed by readback. A missing effect SID is therefore indistinguishable from success here.
function driver.cheat_read(id)
    return nil
end

-- Before a map load the outgoing player still exists, so restores land on the session that owns them.
-- ClientRestart (new pawn) is the fallback for anything that could not be restored in time.
function driver.on_session_change(callback)
    if RegisterLoadMapPreHook then pcall(RegisterLoadMapPreHook, function() callback("leaving") end) end
    -- The native post-hook runs after the controller has accepted the new pawn.
    pcall(RegisterHook, "/Script/Engine.PlayerController:ClientRestart", function() end, function() callback("restart") end)
end

-- Which reflected objects this build actually has. Run once in game and record the output.
function driver.probe()
    local seen = {}
    for _, class in ipairs({ "CustomConsoleManagerRK", "CustomConsoleManagerBuild", "CustomConsoleManagerMH",
        "UIManagerEx", "CppMediator", "PlayerStash", "UpgradeMenuWidget", "InteractableItemContainer" }) do
        seen[class] = object(class) ~= nil
    end
    return seen
end

-- Skif's stash is Codex's runtime/stash.lua (APlayerStash interaction component route), resolved at
-- call time so load order does not matter. A missing or broken module is "unavailable", never an error.
-- Returns ok, reason, or nil, "pending" when stash.lua will report later through on_result(ok, reason).
function driver.open_stash(on_result)
    local loaded, stash = pcall(require, "stash")
    if not loaded or type(stash) ~= "table" or type(stash.open) ~= "function" then
        return false, "Skif's Stash unavailable"
    end
    return stash.open(on_result)
end

function driver.open_technician(on_result)
    return require("technician").open(on_result)
end

-- The Disposal module owns the temporary container through native-menu closure.
function driver.open_disposal(on_result)
    local loaded, disposal = pcall(require, "disposal")
    if not loaded or type(disposal) ~= "table" or type(disposal.open) ~= "function" then
        return false, "Disposal unavailable"
    end
    return disposal.open(on_result)
end

return driver
