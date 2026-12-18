local helpers = require("UEHelpers")
local viewport = require("viewport")
local valid, same, shown = viewport.valid, viewport.same, viewport.onScreen
local controls = require("pda_controls")
local timing = require("technician_timing")
local measure = timing.measure
local tech = {}
local current, submitting, upgradeIndex, pdaClass, pageClass
local hooks = {}

local function report(r, ok, reason, superseded)
    if r.result ~= nil then return end
    r.result, r.reason = ok, reason
    if r.deferred then r.callback(ok, reason, superseded) end
end

local function finish(r, reason, superseded)
    if current ~= r then return end
    current = nil
    if r.backend then pcall(r.backend.clearClicks) end
    measure("controls.close",controls.close,r)
    report(r, false, reason, superseded)
end

local function pageInWorld(r, page)
    return valid(page) and same(page:GetWorld(), r.world) and same(page:GetOwningPlayer(), r.pc)
        and page.PDAPage == r.index and shown(page)
end

local function menuOnPage(r)
    -- The 3D PDA preserves this native binding even when the Slate parent walk ends at its surface.
    return same(r.menu,r.page.UpgradeMenu) and r.menu:IsVisible()
end

local function visiblePage(r)
    local views = valid(r.manager) and r.manager.OpenViews
    if not views then return end
    local first, ambiguous
    views:ForEach(function(_, ref)
        if ambiguous then return end
        local book=ref:get()
        if valid(book) and book:IsA(pdaClass) then
            local switcher=book.Switcher
            local page=valid(switcher) and switcher:GetActiveWidget()
            if valid(page) and page:IsA(pageClass) and pageInWorld(r,page) then
                if first then ambiguous=true else first=page end
            end
        end
    end)
    return not ambiguous and first or nil, ambiguous
end

local function findManager(world)
    local active, why=require("stash").activeUIManager()
    if valid(active) or why then return active,why end
    local found
    for _,manager in ipairs(FindAllOf("UIManagerEx") or {}) do
        if valid(manager) and same(manager:GetWorld(),world) then
            if found then return nil,"More than one UI manager belongs to this world." end
            found=manager
        end
    end
    return found
end

local function prepareClasses()
    if not valid(pdaClass) then pdaClass=StaticFindObject("/Script/Stalker2.PDAView") end
    if not valid(pageClass) then pageClass=StaticFindObject("/Script/Stalker2.PDAPage") end
    return valid(pdaClass) and valid(pageClass) and viewport.prepare()
end

local dispatchClicks

local function observe(r)
    if current ~= r then return end
    if not measure("page.owner",viewport.ownsPlayer,r) then finish(r, "Skif's session changed.", true) return end
    if r.page then
        if not measure("page.visible",pageInWorld,r,r.page) or not same(r.menu, r.page.UpgradeMenu) then
            finish(r, "The PDA upgrade page closed.", true)
        elseif r.backend then
            if #r.clicks>0 then measure("click.dispatch",dispatchClicks,r) end
            if current==r and menuOnPage(r) then measure("controls.update",controls.update,r) end
        end
        return
    end
    local page, ambiguous = measure("page.discover",visiblePage,r)
    if ambiguous then finish(r, "More than one PDA upgrade page is visible.", true) return end
    if page and valid(page.UpgradeMenu) and same(page.UpgradeMenu:GetWorld(), r.world) then
        r.page, r.menu = page, page.UpgradeMenu
        if r.backend and not r.backend.canEdit(r.menu) then r.backend=nil end
        if not r.backend then print("[ZoneIndexer] Native PDA open; free Technician backend unavailable.\n") end
        report(r, true, "Opened the native PDA Upgrades page.")
    end
end

local function readBackend()
    local ok, backend = pcall(require, "technician_backend")
    if ok and type(backend) == "table" and type(backend.apply) == "function"
        and type(backend.available) == "function" and backend.available() then return backend end
end

local function ownsSlot(r, menu, slot)
    return r and current == r and r.page and viewport.ownsPlayer(r) and same(r.menu, menu)
        and pageInWorld(r, r.page) and menuOnPage(r)
        and valid(slot) and same(slot:GetWorld(), r.world) and shown(slot, menu, true)
end

dispatchClicks = function(r)
    local pending=r.clicks
    r.clicks={}
    r.processing=true
    for _,click in ipairs(pending) do
        local slot=click.slot
        if ownsSlot(r,r.menu,slot) and slot:GetFullName()==click.path then
            local ok,reason=r.backend.apply(r.menu,slot,r.pawn,click.key,click.serial)
            if ok then r.slotScanIn=0
            else measure("click.refusal_log",print,"[ZoneIndexer] Technician: " .. tostring(reason) .. "\n") end
        end
        if current~=r then break end
    end
    r.processing=nil
end

local function listen(path, pre, post)
    if hooks[path] then return end
    local function safe(fn)
        return function(...)
            if not fn or not current then return end
            local ok, err = pcall(fn, ...)
            if not ok then
                print("[ZoneIndexer] Technician observer: " .. tostring(err) .. "\n")
                if current then finish(current, "The game could not confirm the PDA session.", true) end
            end
        end
    end
    RegisterHook("/Script/" .. path, safe(pre), safe(post))
    hooks[path] = true
end

local function install()
    listen("Stalker2.PC:StartUsePDA", function(ctx)
        if submitting ~= current and same(ctx:get(), current.pawn) then
            finish(current, "Another PDA action started.", true)
        end
    end)
    local function leaveBook(ctx)
        local r = current
        if r.page and shown(r.page, ctx:get()) then finish(r, "Left the Zone Indexer PDA page.", true) end
    end
    listen("Stalker2.BookViewBase:ClickMenuButton", leaveBook)
    listen("Stalker2.BookViewBase:ChangeSelectButton", leaveBook)
    listen("Stalker2.PDAView:HideAllWindows", leaveBook)
    listen("Engine.PlayerController:ClientRestart", function(ctx)
        if same(ctx:get(), current.pc) then current.endingWorld=true; finish(current, "Skif's session changed.", true) end
    end)
    if not hooks.map then
        RegisterLoadMapPreHook(function()
            if current then current.endingWorld=true; finish(current, "The world changed.", true) end
        end)
        hooks.map = true
    end
    local function capture(r, slot, isButton)
        if not r.backend or not valid(r.menu) or r.processing or not valid(slot) then return end
        local address=slot:GetAddress()
        if isButton then r.lastButton=address
        elseif r.lastButton==address then r.lastButton=nil; return end
        local key,serial=r.backend.clickKey(r.menu,slot)
        if not key then return end
        local selected=math.abs(key)
        if key>0 or (r.previewKey==selected and r.previewSerial==serial) then
            local path=slot:GetFullName()
            if type(path)=="string" and path~="" then
                r.clicks[#r.clicks+1]={slot=slot,path=path,key=selected,serial=serial}
            end
        end
        r.previewKey,r.previewSerial=selected,serial
    end
    listen("Stalker2.UpgradeSlot:OnUpgradeButtonClick", function(ctx)
        local r=current
        r.inButton=true
        measure("click.capture",capture,r,ctx:get(),true)
    end, function() current.inButton=nil end)
    listen("Stalker2.UpgradeMenuWidget:OnUpgradeClick", function(ctx, _, slotParam)
        local r=current
        if same(r.menu,ctx:get()) then
            if r.inButton then r.lastButton=nil
            else measure("click.capture",capture,r,slotParam:get(),false) end
        end
    end)
    -- The ordinary PDA collapses both stock repair controls. Only our own repair control dispatches a repair.
end

function tech.open(callback)
    local hooked, why = measure("open.hooks",pcall,install)
    if not hooked then print("[ZoneIndexer] PDA edit hooks unavailable: " .. tostring(why) .. "\n") end
    local pc = helpers.GetPlayerController()
    local pawn = valid(pc) and pc.Pawn
    if not valid(pawn) or not valid(pawn:GetWorld()) then return false, "Skif is unavailable." end
    if current then observe(current) end
    if current or pc.bShowMouseCursor then return false, "Finish the current menu first." end
    if upgradeIndex == nil then
        local enum = StaticFindObject("/Script/Stalker2.EPDAPageType")
        if not valid(enum) then return false, "The game did not expose the PDA page types." end
        enum:ForEachName(function(name, value)
            if name:ToString():match("([^:]+)$") == "Upgrades" then upgradeIndex = value end
        end)
        if upgradeIndex == nil then return false, "The PDA has no Upgrades page." end
    end
    local r = {clicks={}, pc=pc, pawn=pawn, world=pawn:GetWorld(), index=upgradeIndex, callback=callback, backend=hooked and readBackend() or nil}
    if not measure("page.classes",prepareClasses) then return false, "The game did not expose the PDA widget classes." end
    local manager, reason=measure("page.manager",findManager,r.world)
    if not valid(manager) then return false, reason or "The game's UI manager is unavailable." end
    r.manager=manager
    local visible, ambiguous = measure("page.preflight",visiblePage,r)
    if visible or ambiguous then return false, "The PDA is already open." end
    r.repairReady=r.backend and measure("controls.bind_repair",controls.prepare)
    current = r
    local dispatched, err = pcall(function()
        local queued, ticks = false, 0
        LoopAsync(75, function()
            timing.flush()
            if current ~= r then return true end
            if not queued then
                queued = true
                ExecuteInGameThread(function()
                    queued = false
                    if current ~= r then return end
                    r.lastButton=nil
                    local observed, reason = measure("observe.tick",pcall,observe,r)
                    if not observed then
                        print("[ZoneIndexer] Technician observer: " .. tostring(reason) .. "\n")
                        finish(r, "PDA observation failed.", true)
                        return
                    end
                    ticks = ticks + 1
                    if not r.page and ticks >= 40 then
                        finish(r, "The game did not display the PDA Upgrades page.", pc.bShowMouseCursor)
                    end
                end)
            end
            return false
        end)
        submitting = r
        measure("native.start_pda",pawn.StartUsePDA,pawn,upgradeIndex)
        submitting = nil
        observe(r)
    end)
    submitting = nil
    if not dispatched then finish(r, "Could not open the PDA. " .. tostring(err)) end
    if r.result ~= nil then return r.result, r.reason end
    if not callback then finish(r, "The game has not confirmed the PDA Upgrades page.") return false, r.reason end
    r.deferred = true
    return nil, "pending"
end

return tech
