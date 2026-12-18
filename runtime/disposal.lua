-- Zone Indexer Disposal: a private, model-only container opened in the native transfer menu. Items
-- still in it when the menu genuinely closes are destroyed with it; items taken back stay with Skif.
--
-- The bin is created by technician_backend's native helper the way the game creates Skif's stash and
-- the trade carts: a pooled Stash-type container with no world actor. It is destroyed with the game's
-- own container destructor (evidence/disposal.md). The helper keeps the bin's identity: Lua gets the
-- UID only to open and recognise the native screen and never chooses what is destroyed.
--
-- One bin lives for exactly one open. Every ending either destroys it (a genuine close, or a bin that
-- was never shown and is empty), hands its contents back first (the screen was switched to another
-- container), or forgets it without destroying anything (session change).
local helpers = require("UEHelpers")
local viewport = require("viewport")
local stash = require("stash")
local disposal = {}
local current
local hooked = {}

local OPEN_TICKS = 40    -- 75 ms each: three seconds for the inventory view to come up
local CLOSE_TICKS = 2    -- consecutive observations before a missing screen counts as closed or replaced
local CAN_CREATE, CAN_DESTROY = 1, 2

local function valid(obj)
    return obj and obj:IsValid()
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function containerUid(uid)
    return type(uid) == "number" and uid % 1 == 0 and uid >= 0 and uid <= 0x7fffffff
        and (uid & 0xf8000000) == 0x38000000
end

-- The native helper with every Disposal entry point, or nil. Function presence alone proves nothing:
-- the helper must report its worker available.
local function backend()
    local loaded, module = pcall(require, "technician_backend")
    if not loaded or type(module) ~= "table" then return nil end
    for _, name in ipairs({"disposalCapabilities", "disposalBin", "disposalCount", "disposalDestroy",
        "disposalReset", "disposalReturn", "personalStashUID", "visibleLootUID"}) do
        if type(module[name]) ~= "function" then return nil end
    end
    if type(module.available) == "function" then
        local called, ready = pcall(module.available)
        if not called or not ready then return nil end
    end
    return module
end

local function integer(fn, ...)
    local called, value = pcall(fn, ...)
    return called and math.type(value) == "integer" and value or nil
end

local function capable(native)
    local bits = integer(native.disposalCapabilities)
    return bits ~= nil and bits & (CAN_CREATE | CAN_DESTROY) == (CAN_CREATE | CAN_DESTROY)
end

function disposal.available()
    local native = backend()
    return native ~= nil and capable(native)
end

local function inventoryOpen(world)
    local onScreen = require("viewport").onScreen
    for _, widget in ipairs(FindAllOf("W_Inventory_C") or {}) do
        if valid(widget) and same(widget:GetWorld(), world) and onScreen(widget) then return true end
    end
    return false
end

local function say(text)
    print("[ZoneIndexer] Disposal: " .. text .. "\n")
end

local function report(r, ok, reason, superseded)
    if r.result ~= nil then return end
    r.result, r.reason = ok, reason
    if r.callback and r.deferred then
        local delivered, err = pcall(r.callback, ok, reason, superseded)
        if not delivered then say("callback failed: " .. tostring(err)) end
    end
end

-- Drops the helper's handle without destroying anything.
local function forget(r)
    pcall(r.native.disposalReset)
end

-- Destroys the helper's bin, whatever it holds. Only called for a genuine close, or for a bin this
-- module has just read as empty.
local function destroy(r, items)
    local result = integer(r.native.disposalDestroy)
    if result == 1 then
        if items > 0 then say(("destroyed %d item stack(s)."):format(items)) end
        return true
    end
    say("the game did not confirm the bin's destruction (code " .. tostring(result) .. ").")
    forget(r)
    return false
end

-- Retires a bin that never held anything; leaves any other bin alone.
local function retire(r)
    if integer(r.native.disposalCount) == 0 then destroy(r, 0) else forget(r) end
end

-- Ends a request whose bin was never shown.
local function finish(r, reason, superseded)
    if current ~= r then return end
    current = nil
    retire(r)
    report(r, false, reason, superseded)
end

-- An inventory view that is on screen and belongs to the player who opened the bin, or nil.
local function playerView(r, view)
    local onScreen = require("viewport").onScreen
    if not valid(view) or not same(view:GetWorld(), r.world) or not onScreen(view) then return nil end
    local read, owner = pcall(function() return view:GetOwningPlayer() end)
    return read and same(owner, r.pc) and view or nil
end

-- The bin's screen was interrupted without the view being torn down: the loot panel was hidden, the
-- view was pointed at another container, or another view took over. That is not a disposal:
-- everything in the bin goes back to Skif through the game's own Take All, and only an emptied bin
-- is retired. With no inventory view of the same player to give back through, the bin is left alone.
local function released(r, view, what)
    current = nil
    view = playerView(r, view)
    if view and integer(r.native.disposalReturn, view) == 0 then
        destroy(r, 0)
        say(what .. "; the bin's contents were returned.")
    else
        forget(r)
        say(what .. " and the bin could not be emptied back; it was left untouched.")
    end
end

local function observe(r)
    if current ~= r then return end
    if not viewport.ownsPlayer(r) then
        current = nil -- never a deletion, whether or not the bin was showing
        forget(r)
        report(r, false, "The player session changed.", true)
        return
    end
    -- The bin must still be the helper's own live container on every observation.
    local items = integer(r.native.disposalCount)
    if not items or items < 0 then
        current = nil
        forget(r)
        report(r, false, "The Disposal bin is no longer available.", true)
        return
    end
    if r.widget then
        local onScreen = require("viewport").onScreen
        if stash.visibleLoot(r.world, r.widget) then
            r.missing, r.hidden = nil, nil
            -- Re-read the binding every time: the same view can be pointed at another container.
            local called, uid = pcall(r.native.visibleLootUID, r.widget)
            if called and containerUid(uid) and uid ~= r.uid then
                released(r, r.widget, "the transfer screen switched to another container")
            end
            return
        end
        local replacement = stash.visibleLoot(r.world)
        if valid(r.widget) and onScreen(r.widget) or replacement then
            -- The inventory is still up without the bin's loot panel, or another view shows loot.
            r.missing = nil
            r.hidden = (r.hidden or 0) + 1
            if r.hidden >= CLOSE_TICKS then
                released(r, valid(r.widget) and onScreen(r.widget) and r.widget or replacement,
                    "the bin's panel was replaced while the inventory stayed open")
            end
            return
        end
        -- The view itself is gone. Two observations in a row make it a genuine close.
        r.hidden = nil
        r.missing = (r.missing or 0) + 1
        if r.missing >= CLOSE_TICKS then
            current = nil
            destroy(r, items) -- empty or not
        end
        return
    end
    local widget = stash.visibleLoot(r.world)
    if not widget then return end
    local called, uid = pcall(r.native.visibleLootUID, widget)
    if not called or not containerUid(uid) then return end     -- binding not readable yet
    if uid ~= r.uid then
        finish(r, "A different loot screen opened.", true)     -- not ours: that screen is left open
        return
    end
    r.widget = widget
    report(r, true, "Disposal opened.")
end

local function watch(r)
    local queued, ticks = false, 0
    LoopAsync(75, function()
        if current ~= r then return true end
        if not queued then
            queued = true
            local scheduled = pcall(ExecuteInGameThread, function()
                queued = false
                if current ~= r then return end
                local ok, err = pcall(observe, r)
                if not ok then
                    if r.widget then
                        current = nil
                        forget(r)
                        say("observation failed while open; nothing was destroyed. " .. tostring(err))
                    else
                        finish(r, "Disposal observation failed. " .. tostring(err))
                    end
                    return
                end
                ticks = ticks + 1
                if current == r and not r.widget and ticks >= OPEN_TICKS then
                    local inspected, shown = pcall(stash.visibleLoot, r.world)
                    finish(r, "The game did not show the Disposal bin.", not inspected or shown ~= nil)
                end
            end)
            if not scheduled then queued = false end
        end
        return false
    end)
end

-- World teardown and pawn restart end any session without destroying anything.
local function invalidate()
    local r = current
    current = nil
    if r then
        forget(r)
        report(r, false, "The player session changed.", true)
    else
        local native = backend()
        if native then pcall(native.disposalReset) end
    end
end

function disposal.install()
    local function guarded() pcall(invalidate) end
    if not hooked.map and pcall(RegisterLoadMapPreHook, guarded) then hooked.map = true end
    local restart = "/Script/Engine.PlayerController:ClientRestart"
    if not hooked.restart and pcall(RegisterHook, restart, function() end, guarded) then hooked.restart = true end
    return hooked.map == true and hooked.restart == true
end

local function open(callback)
    local native = backend()
    if not native or not capable(native) then return false, "Disposal unavailable" end
    if not disposal.install() then return false, "Disposal unavailable" end -- no session invalidation, no Disposal
    if current then return false, "Disposal is already open" end
    local pc = helpers.GetPlayerController()
    local pawn = valid(pc) and pc.Pawn or nil
    local world = valid(pawn) and pawn:GetWorld()
    if not valid(world) then return false, "Skif is unavailable." end
    if pawn:IsInteractionInProgress() then return false, "Finish the current interaction first." end
    if inventoryOpen(world) then return false, "Close the inventory first." end
    local personal = integer(native.personalStashUID)
    if not containerUid(personal) then return false, "Disposal unavailable" end

    pcall(native.disposalReset) -- one bin per open: never continue with a handle from an earlier open
    local uid = integer(native.disposalBin)
    if not containerUid(uid) then return false, "Disposal bin could not be created." end
    local r = {pc = pc, pawn = pawn, world = world, callback = callback, uid = uid, native = native}
    if uid == personal then
        forget(r)
        return false, "Disposal refused: the bin is Skif's stash."
    end
    local manager, why = stash.activeUIManager()
    local mediator = StaticFindObject("/Script/Stalker2.Default__CppMediator")
    local handle = manager and valid(mediator) and mediator:MakeItemContainerUID(uid)
    if not handle or handle.UID ~= uid then
        retire(r)
        return false, not manager and (why or "The game's UI manager is unavailable.")
            or "Disposal bin identity could not be formed."
    end

    current = r
    local sent, failure = pcall(function()
        watch(r)
        manager:OnOpenLootMenu(handle) -- exactly once: a second call would toggle the view shut
        observe(r)
    end)
    if not sent then finish(r, "Disposal handoff failed. " .. tostring(failure)) end
    if r.result ~= nil then return r.result, r.reason end
    if type(callback) == "function" then
        r.deferred = true
        return nil, "pending"
    end
    finish(r, "The game has not shown the Disposal bin yet.")
    return false, r.reason
end

-- Returns ok, reason, or nil, "pending" followed by one callback(ok, reason, superseded). Game thread only.
function disposal.open(callback)
    local called, ok, reason = pcall(open, callback)
    if called then return ok, reason end
    return false, "Disposal interface failed. " .. tostring(ok)
end

function disposal.isOpen()
    return current ~= nil
end

return disposal
