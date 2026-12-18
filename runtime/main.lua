local helpers = require("UEHelpers")
local Browser = require("browser")
local catalog = require("catalog")
local inventory = require("inventory")
local native = require("native")
local cheats = require("cheats")
local player = require("player")
local weapons = require("weapons")
local tuning = require("tuning")
local view = require("view")
local driver = require("game_driver")
local controls = {
    weaponControls=weapons.snapshot, weapon_set=weapons.set, weapon_reset=weapons.resetSetting,
    remember=tuning.remember, pendingCheat=tuning.pendingCheat,
    weather_force=driver.weather_force, weather_lock=driver.weather_lock,
    time_set=driver.time_set,
}
cheats.bind(driver, function(phase)
    if phase == "restart" then tuning.resume() else tuning.pause() end
end)
native.bind(driver)
require("stash").install()
local started, ready = pcall(function() return require("technician_backend").start() end)
if not started or not ready then print("[ZoneIndexer] Selected-item helper unavailable on this host.\n") end
local browser
local visible = false
local handoff

local function log(message)
    print("[ZoneIndexer] " .. tostring(message) .. "\n")
end
local function close()
    visible = false
    view.close()
end
local function openView(dispatch)
    browser.quantity = 1
    local ok, reason = view.open(function() return browser:snapshot() end, dispatch, player.observe)
    visible = ok == true
    if visible then log("Opened " .. browser.page) end
    if not visible then
        view.close()
        log(reason or "Menu could not open.")
    end
end
local function dispatch(action, value)
    if not visible then return end
    if action == "close" then
        close()
    elseif action == "tab" and (value == "stash" or value == "technician" or value == "disposal") then
        close()
        local token = {}
        handoff = token
        local function finish(ok, reason, superseded)
            if handoff ~= token then return end
            handoff = nil
            if ok or superseded then return end
            browser.error = tostring(reason or "Native menu unavailable.")
            log(browser.error)
            local pc = helpers:GetPlayerController()
            if pc and pc:IsValid() and not pc.bShowMouseCursor and pc.Pawn and pc.Pawn:IsValid() then
                openView(dispatch)
            end
        end
        local called, ok, reason = pcall(native.open, value, finish)
        if not called then
            finish(false, ok)
        elseif ok ~= nil or reason ~= "pending" then
            finish(ok, reason)
        end
    else
        local ok, reason = pcall(browser.act, browser, action, value)
        if not ok then browser.error = tostring(reason) end
        if browser.error then log(browser.error) end
        view.refresh()
    end
end
local function guarded(fn, entry)
    return function()
        if entry then log(entry) end
        local queued, err = pcall(ExecuteInGameThread, function()
            local ok, reason = pcall(fn)
            if not ok then
                log(reason)
                pcall(close)
            end
        end)
        if not queued then log("Could not queue menu input on the game thread: " .. tostring(err)) end
    end
end
RegisterKeyBind(Key.Z, {ModifierKey.SHIFT}, guarded(function()
    if handoff then return end
    if visible then close() return end
    local pc = helpers:GetPlayerController()
    if not pc or not pc:IsValid() or pc.bShowMouseCursor then
        log("Waiting for gameplay input.")
        return
    end
    local pawn = pc.Pawn
    if not pawn or not pawn:IsValid() then log("Waiting for a player pawn.") return end
    browser = browser or Browser.new(catalog, inventory, cheats, player, controls)
    browser.error = nil
    openView(dispatch)
end, "Shift+Z received"))
local closeMenu = guarded(function()
    if visible then close() end
end)
RegisterKeyBind(Key.ESCAPE, closeMenu)
RegisterKeyBind(Key.TAB, closeMenu)
RegisterLoadMapPreHook(function()
    handoff = nil
    local restored, ok, failed = pcall(player.reset)
    if not restored then log(ok)
    elseif not ok then log("Player settings could not be restored: " .. table.concat(failed, ", ")) end
    player.invalidate()
    local called, cleared, pending = pcall(weapons.reset)
    if not called then log(cleared)
    elseif not cleared then log("Weapon settings could not be restored: " .. table.concat(pending, ", ")) end
    weapons.invalidate()
    if visible then pcall(close) end
    browser = nil
end)
if RegisterLoadMapPostHook then RegisterLoadMapPostHook(function() tuning.resume() end) end
tuning.resume()
log("Ready")
