-- Preferences are global. Only the current pawn owns live effects and the values used by Reset.
local store = require("tuning_store")
local player = require("player")
local weapons = require("weapons")
local cheats = require("cheats")
local tuning = {}
local desired, loadError = store.load()
local function log(message) print("[ZoneIndexer] " .. message .. "\n") end
if loadError then log("Could not load Tuning preferences: " .. loadError) end

local batch
function tuning.pause()
    batch = nil -- a queued callback for the departing world can no longer apply anything
end

function tuning.pendingCheat(id)
    return batch and batch.pending[id] == true
end

-- Called only after a successful manual edit, including an explicit Reset.
function tuning.remember(id, value)
    desired[id] = value
    if batch then batch.pending[id] = nil end
    local ok, err = store.save(desired)
    if not ok then return false, "Applied for this session. Could not save Tuning preferences: " .. tostring(err) end
    return true
end

local function restore(id, value)
    if id == "god_mode" then return cheats.set(id, value, true) end
    if value == true then return cheats.set(id, true) end
    if id == "jump_height" then return player.set(id, value) end
    return weapons.set(id, value)
end

function tuning.resume()
    tuning.pause()
    local work = {pending={}, retry={}, reported={}}
    local missedGround = 0
    for id, value in pairs(desired) do work.pending[id] = value end
    -- The game stores god mode in saves, so a loaded save can bring it back on. Always send our state.
    work.pending.god_mode = desired.god_mode == true
    batch = work
    -- Sleep entirely once restored. During loading, only look for a possessed Skif once a second.
    local queued, waitTicks = false, 0
    LoopAsync(150, function()
        if batch ~= work or not next(work.pending) then return true end
        if queued then return false end
        if waitTicks > 0 then waitTicks = waitTicks - 1; return false end
        queued = true
        local scheduled, scheduleError = pcall(ExecuteInGameThread, function()
            if batch ~= work then return end
            queued = false
            if not player.available() then waitTicks = 7; return end
            for id, value in pairs(work.pending) do
                if (work.retry[id] or 0) > 0 then
                    work.retry[id] = work.retry[id] - 1
                elseif id ~= "noclip" or not work.pending.jump_height then
                    -- Jump needs three grounded samples before enabling flight. Other settings are independent.
                    local called, ok, reason = pcall(restore, id, value)
                    if called and ok and id == "god_mode" and not work.resent then
                        work.resent, work.retry[id] = true, 33 -- again in about 5 s, in case the save was still loading
                    elseif called and ok then
                        work.pending[id] = nil
                    elseif called and reason == "Land and release Jump to edit." then
                        -- An airborne save can stay airborne. Probe in short bursts until landing.
                        missedGround = missedGround + 1
                        if missedGround % 4 == 0 then work.retry[id] = 6 end
                    elseif id == "jump_height" and called and reason == "out of range" then
                        log("Saved jump height is outside this pawn's range; leaving its original speed.")
                        work.pending[id] = nil
                    else
                        local detail = tostring(called and reason or ok)
                        if work.reported[id] ~= detail then log("Restoring " .. id .. ": " .. detail) end
                        work.reported[id], work.retry[id] = detail, 33
                    end
                end
            end
        end)
        if not scheduled then
            queued, waitTicks = false, 7
            if not work.reported.queue then log("Could not schedule Tuning restore: " .. tostring(scheduleError)) end
            work.reported.queue = true
        end
        return false
    end)
end

return tuning
