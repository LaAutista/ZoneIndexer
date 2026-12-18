local function valid(obj)
    return obj and obj:IsValid()
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

local gameplay, userClass, treeClass, switcherClass
local prepared

local function prepare()
    prepared=true
    if not valid(userClass) then userClass = StaticFindObject("/Script/UMG.UserWidget") end
    if not valid(treeClass) then treeClass = StaticFindObject("/Script/UMG.WidgetTree") end
    if not valid(switcherClass) then switcherClass = StaticFindObject("/Script/UMG.WidgetSwitcher") end
    return valid(userClass) and valid(treeClass) and valid(switcherClass)
end

local function ownsPlayer(r)
    if not valid(r.pc) or not same(r.pc.Pawn, r.pawn) or not same(r.pawn:GetWorld(), r.world) then return false end
    -- UEHelpers.GetPlayerController enumerates all controller objects. Ask this session's world directly.
    if not valid(gameplay) then gameplay = require("UEHelpers").GetGameplayStatics() end
    return valid(gameplay) and same(gameplay:GetPlayerController(r.world, 0), r.pc)
end

-- Walk panel parents and WidgetTree owners to an attached viewport widget.
-- IsVisible alone can also be true for a detached inventory or a child of a hidden panel.
-- An observed ancestor lets a caller check only the path below that already-visible widget.
local function onScreen(widget, ancestor, ancestorShown)
    if not prepared then prepare() end
    if not valid(userClass) or not valid(treeClass) or not valid(switcherClass) then return false end
    if ancestor and not valid(ancestor) then return false end
    local address = ancestor and ancestor:GetAddress()
    for _ = 1, 128 do
        if not valid(widget) or not widget:IsVisible() then return false end
        if address and widget:GetAddress() == address then
            if ancestorShown then return true end
            address = nil
        end
        if widget:IsA(userClass) and widget:IsInViewport() then return address == nil end
        local parent = widget:GetParent()
        if valid(parent) then
            if parent:IsA(switcherClass) and not same(parent:GetActiveWidget(), widget) then
                return false
            end
        else
            local tree = widget:GetOuter()
            if not valid(tree) or not tree:IsA(treeClass) or not same(tree.RootWidget, widget) then return false end
            parent = tree:GetOuter()
            if not valid(parent) or not parent:IsA(userClass) then return false end
        end
        widget = parent
    end
    return false
end

return {onScreen=onScreen, same=same, valid=valid, ownsPlayer=ownsPlayer, prepare=prepare}
