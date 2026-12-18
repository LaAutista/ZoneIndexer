-- Skif's personal stash, opened directly in the native loot/transfer menu. Nothing is spawned.
--
-- The game keeps one personal container and addresses it by a container UID (class 0x38). We hand that
-- UID to the game's own UIManagerEx:OnOpenLootMenu, which opens the inventory view when needed and
-- shows the loot grid on that container (see evidence/stash-handoff.md). Success is reported only once
-- the native personal-stash loot screen is actually on screen.
--
-- Everything game-specific is read through technician_backend's read-only native helper, which this
-- build ships: the personal container's UID, the live UI manager, and the container the visible
-- transfer widget is bound to. Without that helper the module says so and does nothing.
local helpers = require("UEHelpers")
local onScreen = require("viewport").onScreen
local stash = {}
local registered = {}
local current

local OPEN_TICKS = 40 -- 75 ms each: three seconds for the inventory view to come up

local function valid(obj)
    return obj and obj:IsValid()
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local function localPawn()
    local pc = helpers.GetPlayerController()
    return valid(pc) and pc.Pawn or nil
end

local function matchesSession(token, pawn)
    return token and valid(pawn) and same(token.pawn, pawn) and same(token.world, pawn:GetWorld())
end

local function visibleLoot(world, only)
    for _, widget in ipairs(only and {only} or FindAllOf("W_Inventory_C") or {}) do
        if valid(widget) and same(widget:GetWorld(), world) and onScreen(widget.LootGridWidget, widget) then
            return widget
        end
    end
end

-- The native open toggles: called while the inventory view is already up, it closes it. Any on-screen
-- inventory, with or without a loot grid, therefore blocks a dispatch.
local function inventoryOpen(world)
    for _, widget in ipairs(FindAllOf("W_Inventory_C") or {}) do
        if valid(widget) and same(widget:GetWorld(), world) and onScreen(widget) then return true end
    end
    return false
end

-- OnOpenLootMenu uses only the pool index of what it is given, so anything but a well-formed
-- item-container UID is refused here.
local function containerUid(uid)
    return type(uid) == "number" and uid % 1 == 0 and uid >= 0 and uid <= 0x7fffffff
        and (uid & 0xf8000000) == 0x38000000
end

local function report(r, ok, reason, superseded)
    if r.result ~= nil then return end
    r.result, r.reason = ok, reason
    if r.callback and r.deferred then
        local delivered, err = pcall(r.callback, ok, reason, superseded)
        if not delivered then print("[ZoneIndexer] Stash callback failed: " .. tostring(err) .. "\n") end
    end
end

local function finish(r, reason, superseded)
    if current ~= r then return end
    current = nil
    report(r, false, reason, superseded)
end

-- The technician backend's read-only native helper, or nil. The module always exports its functions,
-- so their presence proves nothing: it must also report its worker available.
local function backend()
    local loaded, module = pcall(require, "technician_backend")
    if not loaded or type(module) ~= "table" then return nil end
    for _, name in ipairs({"personalStashUID", "visibleLootUID", "isActiveUIManager"}) do
        if type(module[name]) ~= "function" then return nil end
    end
    if type(module.available) == "function" then
        local called, ready = pcall(module.available)
        if not called or not ready then return nil end
    end
    return module
end

-- Which container the visible transfer widget is bound to, or nil while the binding is not readable.
local function shownUid(widget)
    local native = backend()
    if not native then return nil end
    local called, uid = pcall(native.visibleLootUID, widget)
    return called and containerUid(uid) and uid or nil
end

local function observe(r)
    if current ~= r then return end
    if not matchesSession(r, localPawn()) then
        finish(r, "The player session changed.", true)
        return
    end
    if r.widget then
        -- Escape and widget destruction need not route through PC:CloseLootMenu.
        if not visibleLoot(r.world, r.widget) then finish(r, "The stash closed.", true) end
        return
    end
    local widget = visibleLoot(r.world)
    if not widget then return end
    -- Exact identity. An unready binding reads as nil and simply waits for the next tick.
    local uid = shownUid(widget)
    if not uid then return end
    if uid ~= r.uid then
        finish(r, "A different loot screen opened.", true) -- not ours: left open, never closed
        return
    end
    r.widget = widget
    print(("[ZoneIndexer] Native personal stash visible, bound container 0x%08x.\n"):format(uid))
    report(r, true, "Native personal-stash loot screen observed.")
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
                    finish(r, "Stash observation failed. " .. tostring(err))
                    return
                end
                ticks = ticks + 1
                if current == r and not r.widget and ticks >= OPEN_TICKS then
                    -- An unidentified loot screen may be up: it keeps its own input and is not closed.
                    local inspected, shown = pcall(visibleLoot, r.world)
                    finish(r, "The game did not show the personal stash.", not inspected or shown ~= nil)
                end
            end)
            if not scheduled then queued = false end
        end
        return false
    end)
end

local function safe(callback)
    return function(...)
        local ok, err = pcall(callback, ...)
        if not ok then print("[ZoneIndexer] Stash observation failed: " .. tostring(err) .. "\n") end
    end
end

local function registerOnce(key, registration, ...)
    if not registered[key] then
        local ok, err = pcall(registration, ...)
        if not ok then return false, tostring(err) end
        registered[key] = true
    end
    return true
end

local function reset()
    if current then finish(current, "The player session changed.", true) end
end

-- Only session resets are hooked. The stock camp stash raises its loot open through a native delegate
-- that bypasses reflection, so nothing about it can be observed from here, and nothing is.
function stash.install()
    local restart = "/Script/Engine.PlayerController:ClientRestart"
    local ok, err = registerOnce(restart, RegisterHook, restart, function() end, safe(reset))
    if not ok then return false, err end
    return registerOnce("map", RegisterLoadMapPreHook, safe(reset))
end

-- The live UI manager: the one instance the helper identifies as the game's own singleton.
-- More than one match is a refusal, never a pick.
local function uiManager(native)
    local found
    for _, manager in ipairs(FindAllOf("UIManagerEx") or {}) do
        if valid(manager) and not manager:GetFullName():find("Default__", 1, true) then
            local called, active = pcall(native.isActiveUIManager, manager)
            if called and active == true then
                if found then return nil, "More than one UI manager matched." end
                found = manager
            end
        end
    end
    if not found then return nil, "The game's UI manager is unavailable." end
    return found
end

function stash.activeUIManager()
    local native = backend()
    if native then return uiManager(native) end
end

local function open(callback)
    local hooked, err = stash.install()
    if not hooked then print("[ZoneIndexer] Stash hooks unavailable: " .. tostring(err) .. "\n") end
    local pawn = localPawn()
    local world = valid(pawn) and pawn:GetWorld()
    if not valid(world) then return false, "Skif is unavailable." end
    if current or pawn:IsInteractionInProgress() then
        return false, "Finish the current interaction first."
    end
    if inventoryOpen(world) then return false, "Close the inventory first." end
    local native = backend()
    if not native then return false, "This game build could not read Skif's personal stash." end
    local called, uid = pcall(native.personalStashUID)
    if not called or not containerUid(uid) then
        return false, "This game build could not read Skif's personal stash."
    end
    local manager, why = uiManager(native)
    if not manager then return false, why end
    local mediator = StaticFindObject("/Script/Stalker2.Default__CppMediator")
    if not valid(mediator) then return false, "Stash container interface unavailable." end
    local handle = mediator:MakeItemContainerUID(uid)
    if not handle or handle.UID ~= uid then return false, "Stash identity could not be formed." end

    local r = {pawn = pawn, world = world, callback = callback, uid = uid}
    current = r
    local sent, failure = pcall(function()
        watch(r)
        manager:OnOpenLootMenu(handle) -- exactly once per request: a second call would toggle it shut
        observe(r)
    end)
    if not sent then finish(r, "Stash handoff failed. " .. tostring(failure)) end
    if r.result ~= nil then return r.result, r.reason end
    if type(callback) == "function" then
        r.deferred = true
        return nil, "pending"
    end
    finish(r, "The game has not shown the personal stash yet.")
    return false, r.reason
end

function stash.isPending()
    return current ~= nil and not current.widget
end

-- Returns ok, reason, or nil, "pending" followed by one callback(ok, reason, superseded). Game thread only.
function stash.open(callback)
    local called, ok, reason = pcall(open, callback)
    if called then return ok, reason end
    return false, "Stash interface failed. " .. tostring(ok)
end

-- Shared with disposal.lua so both use one definition of "the native loot screen is on screen".
stash.visibleLoot = visibleLoot

return stash
