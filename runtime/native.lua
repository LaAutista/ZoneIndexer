-- Zone Indexer native handoffs: Skif's stash, remote Technician, private Disposal.
-- Game access goes through a driver so the session rules are testable outside the game.
--   driver.open_stash(on_result) -> ok, reason | nil, "pending" then on_result(ok, reason) once
--   driver.open_technician(on_result) -> same contract as open_stash
--   driver.disposal_create() -> container | nil, reason     fresh empty temporary container
--   driver.disposal_open(container, on_closed) -> ok, reason on_closed(genuine) fires once when the screen ends
--   driver.disposal_items(container) -> list | nil, reason  what is still inside
--   driver.disposal_delete(container, items) -> ok, reason  delete exactly these, then the container; false = nothing deleted
--   driver.disposal_discard(container)                      non-destructive: return any contents to the player,
--                                                            then remove the bin; return false if that failed
local native = {}

local driver
local disposal -- the one open disposal session: { container = ... }
local stuck    -- a closed session whose bin could not be cleaned up yet

-- Non-destructive cleanup. A bin that cannot be cleaned stays owned as `stuck`: its items are still
-- in it, nothing is deleted later, and Disposal stays closed until a retry succeeds.
local function discard(session)
    local ok = driver.disposal_discard(session.container)
    if ok == false then stuck = session end
    return ok ~= false
end

local function recover()
    if not stuck then return true end
    local session = stuck
    stuck = nil
    return discard(session)
end

-- Deletes only what is still in this session's bin, once, and only after a genuine close of a screen
-- whose open was confirmed. Every other path, including a failed delete, keeps the items.
local function disposal_closed(session, genuine)
    if disposal ~= session then return end -- stale or repeated close
    if not session.opened then
        session.closed_early = true -- closed before the open was confirmed: never a deletion
        return
    end
    disposal = nil
    local items = genuine and driver.disposal_items(session.container) or nil
    if items and driver.disposal_delete(session.container, items) ~= false then return end
    discard(session) -- interruption, unreadable contents or failed delete
end

local function open_disposal()
    if disposal then return false, "Disposal is already open" end
    if not recover() then return false, "Disposal unavailable: the previous bin still holds items and could not be emptied back" end
    local container, reason = driver.disposal_create()
    if not container then return false, reason or "Disposal unavailable" end
    local session = { container = container }
    disposal = session
    local ok, why = driver.disposal_open(container, function(genuine) disposal_closed(session, genuine) end)
    if not ok or session.closed_early then
        disposal = nil
        discard(session)
        return false, why or "Disposal failed to open"
    end
    session.opened = true
    return true, "opened"
end

-- True while a bin that could not be cleaned up is still owned. For the UI and tests.
function native.disposal_stuck()
    return stuck ~= nil
end

-- action: "stash" | "technician" | "disposal". Returns ok, reason.
-- A handoff the game confirms later returns nil, "pending" and reports once through on_result(ok, reason).
-- The PDA and stash can both present their native screen on a later game tick.
function native.open(action, on_result)
    if not driver then return false, "no game driver bound" end
    if action == "stash" then
        if not driver.open_stash then return false, "Skif's Stash unavailable" end
        return driver.open_stash(on_result)
    elseif action == "technician" then
        if not driver.open_technician then return false, "Technician unavailable" end
        return driver.open_technician(on_result)
    elseif action == "disposal" then
        -- runtime/disposal.lua owns the whole lifecycle when the driver offers it; it may defer like stash.
        if driver.open_disposal then return driver.open_disposal(on_result) end
        if not driver.disposal_create then return false, "Disposal unavailable" end
        return open_disposal()
    end
    return false, "unknown action: " .. tostring(action)
end

function native.bind(d)
    driver = d
    disposal = nil -- `stuck` survives a rebind: it is still owned
    -- A session change never deletes: the bin is discarded (contents returned) and forgotten.
    if d and d.on_session_change then
        d.on_session_change(function()
            local session = disposal
            disposal = nil
            if session then discard(session) end
        end)
    end
end

return native
