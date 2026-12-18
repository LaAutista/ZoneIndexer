-- Zone Indexer cheats: seven independent toggles, all default off, restored on disable and on session change.
-- Game access goes through a driver so the state rules are testable outside the game.
--   driver.cheat_apply(id, on) -> ok, reason   switch one cheat in the game; must not affect any other id
--   driver.cheat_read(id) -> boolean | nil     the game's own state, nil when it exposes no readback
--   driver.on_session_change(callback)         optional; save load / level change / pawn restart
local cheats = {}

local IDS = { "god_mode", "noclip", "no_recoil", "no_spread", "no_hunger", "no_thirst", "no_radiation" }

local driver
local enabled = {} -- id -> true: on in the game, by us
local owed = {}    -- id -> true: an "off" that failed and still has to be sent

local function known(id)
    for _, v in ipairs(IDS) do
        if v == id then return true end
    end
    return false
end

-- Applies and, where the game exposes it, confirms by readback.
local function apply(id, on)
    local ok, reason = driver.cheat_apply(id, on)
    if not ok then return false, reason or "game call failed" end
    local seen
    if driver.cheat_read then seen = driver.cheat_read(id) end
    if seen == nil then return true, "applied, unconfirmed: the game exposes no readback" end
    if seen ~= on then return false, "the game did not take the change" end
    return true, "applied"
end

local function owed_list()
    local left = {}
    for _, id in ipairs(IDS) do
        if owed[id] then left[#left + 1] = id end
    end
    return left
end

-- Only ever sends "off", so a retry can never write a stale "on" into a new session.
local function settle_owed()
    for _, id in ipairs(owed_list()) do
        if apply(id, false) then owed[id] = nil end
    end
end

function cheats.ids()
    return { table.unpack(IDS) }
end

function cheats.get(id)
    return enabled[id] == true
end

-- Outstanding restores, for the UI and for tests.
cheats.owed = owed_list

-- Returns ok, reason. A failed game call leaves the recorded state unchanged.
-- resend calls the game even when the recorded state already matches: a loaded save can replace it.
function cheats.set(id, on, resend)
    if not known(id) then return false, "unknown cheat: " .. tostring(id) end
    if not driver then return false, "no game driver bound" end
    on = on == true
    settle_owed()
    if owed[id] then return false, "previous restore of " .. id .. " has not succeeded yet" end
    if cheats.get(id) == on and not resend then return true, "unchanged" end
    local ok, reason = apply(id, on)
    if not ok then return false, reason end
    enabled[id] = on or nil
    return true, reason
end

-- Turns every cheat off, including restores still owed from an earlier failure.
function cheats.reset()
    if not driver then return false, "no game driver bound" end
    for _, id in ipairs(IDS) do
        if enabled[id] then
            enabled[id] = nil
            owed[id] = true
        end
    end
    settle_owed()
    local left = owed_list()
    if #left > 0 then return false, "could not restore: " .. table.concat(left, ", ") end
    return true, "all off"
end

-- A session change restores what we switched on. What cannot be restored stays owed and is retried
-- before a later change. The preference owner handles replay once the new pawn is ready.
local binding
function cheats.bind(d, onChange)
    if driver then cheats.reset() end
    driver = d
    local token = {}
    binding = token
    if d then
        settle_owed()
        if d.on_session_change then
            d.on_session_change(function(phase)
                if binding ~= token then return end
                cheats.reset()
                if onChange then onChange(phase) end
            end)
        end
    end
end

return cheats
