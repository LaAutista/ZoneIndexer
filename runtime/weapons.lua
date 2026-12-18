-- Zone Indexer Tuning > Weapons & Ballistics: reload, aim, equip and holster speed in fixed steps.
--
-- Each step other than 1.0 is one named effect in the Zone Indexer PAK (non-saveable, permanent until
-- removed), applied with the game's own XApplyEffectOnPlayer and removed with
-- XRemoveEffectFromPlayer. Only this module's own SIDs are ever removed.
--
-- The game exposes no getter for active effects, so a row's value is this module's own record of
-- what it applied, never a readback. That record is the ownership: at most one step per setting, the
-- old step removed before the new one is applied, and everything forgotten when the session changes.
--
-- The four settings below are the release list: each was timed on retail at the original speed, at
-- its fastest step and again after Reset. A setting without that evidence gets no record here.
local helpers = require("UEHelpers")
local weapons = {}

local MIN, MAX, STEP = 0.5, 2, 0.25

-- The effect for one step is ZoneIndexer_WB_<id>_<percent>, e.g. ZoneIndexer_WB_reload_speed_150
-- for 1.5. There is no _100: the original speed is the absence of any step.
local SETTINGS = {
    {id = "reload_speed", label = "Reload Speed",
        description = "Reload speed. Higher is faster."},
    {id = "ads_time", label = "ADS Time",
        description = "Time to aim with standard sights. Lower is faster."},
    {id = "equip_speed", label = "Equip Speed",
        description = "Weapon draw speed. Higher is faster."},
    {id = "holster_speed", label = "Holster Speed",
        description = "Weapon holster speed. Higher is faster."},
}

local function valid(obj)
    return obj and obj:IsValid()
end

local function sid(setting, value)
    return ("ZoneIndexer_WB_%s_%d"):format(setting.id, math.floor(value * 100 + 0.5))
end

local function step(value)
    return type(value) == "number" and value >= MIN and value <= MAX and (value / STEP) % 1 == 0
end

-- One reflected console-manager call. Returns ok, reason.
local function console(class, fn, name)
    local called, reason = pcall(function()
        local manager = FindFirstOf(class)
        if not valid(manager) then error(class .. " is not present in this session", 0) end
        manager[fn](manager, name)
    end)
    return called, not called and tostring(reason) or nil
end

local function apply(name) return console("CustomConsoleManagerRK", "XApplyEffectOnPlayer", name) end
local function remove(name) return console("CustomConsoleManagerMH", "XRemoveEffectFromPlayer", name) end

-- {key, pawn, value = {id = step applied}, clean = {id = true while the record is trusted},
--  dirty = {id = true after a failed call: the step is unknown and needs the six-name sweep}}
local session

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

-- The console commands act on "the player", so they are only sent while that is provably Skif: the
-- local controller's own pawn of the game's player class, in the controller's world (the same test
-- as runtime/player.lua). That pawn identifies the session. A different pawn starts empty: nothing
-- of ours is assumed to be on it, and nothing is assumed to be absent.
local function live()
    local called, key, pawn = pcall(function()
        local pc = helpers.GetPlayerController()
        local pawn = valid(pc) and pc.Pawn or nil
        local class = StaticFindObject("/Script/Stalker2.PC")
        if not valid(pawn) or not valid(class) or not pawn:IsA(class) then return nil end
        if pc:IsLocalPlayerController() ~= true or not same(pawn:GetController(), pc) then return nil end
        local world = pawn:GetWorld()
        if not same(world, pc:GetWorld()) then return nil end
        return ("%x|%x|%x|%s"):format(pawn:GetAddress(), pc:GetAddress(), world:GetAddress(), pawn:GetFullName()), pawn
    end)
    if not called or not key then return false end
    -- Addresses and names can both be reused, so the old pawn object must also still be alive.
    if not session or session.key ~= key or not valid(session.pawn) then
        session = {key = key, pawn = pawn, value = {}, clean = {}, dirty = {}}
    end
    return true
end

local function setting(id)
    for _, s in ipairs(SETTINGS) do
        if s.id == id then return s end
    end
end

-- A console call that throws may still have changed the game (the error can come from a hook that
-- runs after the command), so its outcome is unknown, never "nothing happened". The setting is then
-- dirty: its step is unknown until all six of its names have been removed without an error.
local function dirty(s)
    session.clean[s.id], session.dirty[s.id] = nil, true
end

-- Phase one: take off whatever step of this setting is ours. With a trusted record that is the one
-- recorded step; otherwise (first touch in this session, or dirty) every step of this setting is
-- removed by name. Returns ok, reason. Any failed call leaves the setting dirty.
local function clear(s)
    if session.clean[s.id] then
        local current = session.value[s.id]
        if current then
            local ok, reason = remove(sid(s, current))
            if not ok then dirty(s) return false, reason end
            session.value[s.id] = nil
        end
        return true
    end
    for value = MIN, MAX, STEP do
        if value ~= 1 then
            local ok, reason = remove(sid(s, value))
            if not ok then dirty(s) return false, reason end
        end
    end
    session.value[s.id], session.clean[s.id], session.dirty[s.id] = nil, true, nil
    return true
end

-- Settings of the given session that may still have a step of ours on Skif.
local function pending(state)
    local ids = {}
    for _, s in ipairs(SETTINGS) do
        if state.value[s.id] or state.dirty[s.id] then ids[#ids + 1] = s.id end
    end
    return ids
end

-- Rows for the menu, shaped like player.snapshot(): {id, group, label, description, kind, unit, min,
-- max, step, value, default, ready, resetReady, status}. value is this module's record, not a
-- readback. resetReady stays true when ready is false: Reset is the way out of an unknown step.
--
-- The first snapshot of a session removes this module's own names for each shown setting, so a
-- step left on the same pawn by an earlier script instance (hot reload) cannot hide behind a row
-- that reads 1. A dirty setting is shown not ready and is not swept again until Reset or a change.
function weapons.snapshot()
    local rows = {}
    if not live() then return rows end
    for _, s in ipairs(SETTINGS) do
        local known = session.clean[s.id] or (not session.dirty[s.id] and clear(s)) or false
        rows[#rows + 1] = {id = s.id, group = "Weapon Handling", label = s.label, description = s.description,
            kind = "slider", unit = "\195\151", min = MIN, max = MAX, step = STEP,
            value = session.value[s.id] or 1, default = 1, ready = known,
            resetReady = true, -- Reset only removes our own names, and repeats the sweep
            status = not known and "Current step unknown. Reset to clear it." or nil}
    end
    return rows
end

-- Returns ok, reason. 1 means the original speed: the step is removed and nothing is applied.
function weapons.set(id, value)
    local s = setting(id)
    if not s then return false, "unknown setting: " .. tostring(id) end
    if not step(value) then return false, "not one of the 0.25 steps from 0.5 to 2" end
    if not live() then return false, "Skif is unavailable." end
    if session.clean[id] and (session.value[id] or 1) == value then return true, "unchanged" end
    local ok, reason = clear(s)
    if not ok then return false, "current step unknown; removing it failed: " .. tostring(reason) end
    if value == 1 then return true, "original speed" end
    ok, reason = apply(sid(s, value))
    if not ok then
        dirty(s) -- the new step may or may not be on Skif
        return false, "current step unknown; applying it failed: " .. tostring(reason)
    end
    session.value[id] = value
    return true, "applied, unconfirmed: the game exposes no readback"
end

function weapons.resetSetting(id)
    return weapons.set(id, 1)
end

-- Removes every step this module has applied or may have applied in this session. Returns ok and
-- the ids that may still be applied. Without the pawn those steps were put on, nothing can be
-- removed: that is a failure naming them, not a success.
function weapons.reset()
    local before = session
    if not before then return true, {} end
    if not live() or session ~= before then
        local left = pending(before)
        return #left == 0, left
    end
    local failed = {}
    for _, s in ipairs(SETTINGS) do
        if (session.value[s.id] or session.dirty[s.id]) and not clear(s) then failed[#failed + 1] = s.id end
    end
    return #failed == 0, failed
end

-- For map-load and pawn-restart hooks: forgets everything and calls nothing.
function weapons.invalidate()
    session = nil
end

return weapons
