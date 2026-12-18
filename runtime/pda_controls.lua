local viewport = require("viewport")
local valid, shown = viewport.valid, viewport.onScreen
local measure = require("technician_timing").measure
local controls = {}
local checkBoxClass, textBlockClass, zeroText

local function each(array, fn)
    if array then array:ForEach(function(_, value) fn(value:get()) end) end
end

local function enable(r, widget)
    if valid(widget) and not widget:GetIsEnabled() then
        r.enabled[widget:GetAddress()] = widget
        widget:SetIsEnabled(true)
    end
end

function controls.prepare()
    if not valid(checkBoxClass) then checkBoxClass=StaticFindObject("/Script/UMG.CheckBox") end
    if not valid(textBlockClass) then textBlockClass=StaticFindObject("/Script/UMG.TextBlock") end
    return valid(checkBoxClass) and valid(textBlockClass)
end

local function repairButton(r, canvas)
    local tree = r.menu.WidgetTree
    if not valid(tree) or not valid(canvas) then return end
    if not valid(checkBoxClass) or not valid(textBlockClass) then return end
    local button = StaticConstructObject(checkBoxClass,tree)
    if not valid(button) then return end
    local text = StaticConstructObject(textBlockClass,tree)
    if not valid(text) then return end
    local pricePanel = r.menu.PriceWidget
    if valid(pricePanel) and valid(pricePanel.Price) then text:SetFont(pricePanel.Price.Font) end
    text:SetText(FText("Repair  ·  0"))
    text:SetColorAndOpacity({SpecifiedColor={R=1,G=.73,B=.27,A=1},ColorUseRule=0})
    button.WidgetStyle.CheckBoxType = 1
    button:SetContent(text)
    local placement = canvas:AddChildToCanvas(button)
    -- The native item title occupies the left of the header. The part tray uses the bottom right.
    local anchor = {X=.975,Y=.05}
    placement:SetAnchors({Minimum=anchor,Maximum=anchor})
    placement:SetAlignment({X=1,Y=.5})
    placement:SetPosition({X=0,Y=0})
    placement:SetAutoSize(true)
    placement:SetZOrder(30)
    r.repair, r.readRepairChecked = button, button.IsChecked
end

local function scanSection(r, section)
    if not valid(section) then return end
    each(section.Slots,function(slot)
        if valid(slot) then enable(r,slot); enable(r,slot.UpgradeButton) end
    end)
end

local function scanTree(r)
    each(r.menu.SectionWidgetsArray,function(section) scanSection(r,section) end)
end

local function fitRepairButton(r)
    local canvas=r.menu.CanvasPanel
    if valid(r.repair) then
        if viewport.same(r.repair:GetParent(),canvas) then return end
        r.repair:RemoveFromParent()
        r.repair=nil
    end
    if valid(canvas) then repairButton(r,canvas) end
end

local function updatePrice(r, menuShown)
    local panel = r.menu.PriceWidget
    local price = valid(panel) and panel.Price
    if valid(price) and shown(price,r.menu,menuShown) then
        local text = price:GetText():ToString()
        if text ~= "0" then
            r.price, r.originalPrice = price,text
            zeroText = zeroText or FText("0")
            price:SetText(zeroText)
        end
    end
end

function controls.update(r)
    if not r.backend or not valid(r.menu) or not r.menu:IsVisible() or not viewport.same(r.menu,r.page.UpgradeMenu) then return end
    r.enabled = r.enabled or {}
    local section = r.menu.LastActiveSection
    local sectionId = valid(section) and section:GetAddress() or nil
    local uid = r.backend.selection(r.menu)
    if not uid then r.slotScanIn=0; return end
    -- A silent native rebuild can leave the selected item and active section unchanged.
    local fullScan=(r.slotScanIn or 0) <= 0 or r.itemUID ~= uid
    if fullScan then
        measure("controls.scan_tree",scanTree,r)
        r.slotScanIn=12
    elseif r.sectionId ~= sectionId and sectionId then
        measure("controls.scan_section",scanSection,r,section)
    end
    r.sectionId, r.itemUID = sectionId,uid
    r.slotScanIn = r.slotScanIn - 1
    if r.repairReady and (fullScan or not valid(r.repair)) then measure("controls.repair_button",fitRepairButton,r) end
    local repair = valid(r.repair) and r.readRepairChecked(r.repair)
    if repair then
        r.repair:SetIsChecked(false)
        local ok,reason = r.backend.repair(r.menu,r.pawn)
        if not ok then print("[ZoneIndexer] Repair: " .. tostring(reason) .. "\n") end
    end
    measure("controls.price",updatePrice,r,not repair)
end

function controls.close(r)
    if valid(r.repair) then pcall(function() r.repair:RemoveFromParent() end) end
    for _,widget in pairs(r.enabled or {}) do
        if valid(widget) then pcall(function() widget:SetIsEnabled(false) end) end
    end
    if valid(r.price) then pcall(function()
        if r.price:GetText():ToString()=="0" then r.price:SetText(FText(r.originalPrice)) end
    end) end
    -- Recompute the native enabled states after undoing our edits, including slots unlocked by the purchase.
    if r.enabled and not r.endingWorld and valid(r.menu) and valid(r.pawn) and
        viewport.same(r.pawn:GetWorld(),r.world) and r.backend then pcall(r.backend.refresh,r.menu) end
end

return controls
