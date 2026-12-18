local UEHelpers = require("UEHelpers")
local asset = require("cooked_asset")
local inventory = {}
local pickupPath = "/Game/_STALKER2/Audio/WwiseAudio/Events/Items/SFX_Item_Pickup.SFX_Item_Pickup"
local playerClass, mediator, grantFunction

local function valid(object)
    return object and object:IsValid()
end

-- nil allows the vanilla default sound when the switched event never started.
local function switchedPickup(audio, event, player, loc, rot, switch)
    local created, component = pcall(function()
        return audio:SpawnAkComponentAtLocation(player, event, loc, rot, false, "", true)
    end)
    if not created or not valid(component) then return nil end
    local configured = pcall(function() component:SetSwitch(switch, "", "") end)
    if configured then
        local ok, id = pcall(function() return component:PostAssociatedAkEvent(0, nil) end)
        if ok and type(id) == "number" and id ~= 0 then return true end
        pcall(function() component:K2_DestroyComponent(component) end)
        if not ok or id ~= 0 then return false end -- ambiguous dispatch, never post twice
    else
        pcall(function() component:K2_DestroyComponent(component) end)
    end
    return nil
end

local function playPickup(player, switchPath)
    local event = asset(pickupPath)
    local audio = StaticFindObject("/Script/AkAudio.Default__AkGameplayStatics")
    if not valid(event) or not valid(audio) then return false end
    local loc, rot = player:K2_GetActorLocation(), player:K2_GetActorRotation()
    if switchPath then
        local loaded, switch = pcall(asset, switchPath)
        if loaded and valid(switch) then
            local played = switchedPickup(audio, event, player, loc, rot, switch)
            if played ~= nil then return played end
        end
    end
    local playingId = audio:PostEventAtLocation(event, loc, rot, player)
    return type(playingId) == "number" and playingId ~= 0
end

local function grantContext()
    local controller = UEHelpers.GetPlayerController()
    local player = valid(controller) and controller.Pawn
    if not valid(playerClass) then playerClass = StaticFindObject("/Script/Stalker2.PC") end
    if not valid(player) or not valid(playerClass) or not player:IsA(playerClass) then
        return {error="Skif’s inventory is unavailable."}
    end
    if not valid(mediator) then mediator = StaticFindObject("/Script/Stalker2.Default__CppMediator") end
    if not valid(mediator) then
        return {error="The inventory interface is unavailable."}
    end
    local manager = FindFirstOf("CustomConsoleManagerRK")
    if valid(manager) and not valid(grantFunction) then
        grantFunction = StaticFindObject("/Script/Stalker2.CustomConsoleManagerRK:XCreateItemInInventoryByID")
    end
    if valid(manager) and valid(grantFunction) then
        return {controller=controller, player=player, mediator=mediator, manager=manager}
    end
    local kismet = UEHelpers.GetKismetSystemLibrary()
    if not valid(kismet) then return {error="The item grant interface is unavailable."} end
    return {controller=controller, player=player, mediator=mediator, kismet=kismet}
end

local function grant(context, sid, quantity, percent, switchPath, silent)
    context = context or grantContext()
    if context.error then return false, context.error, 0 end
    local controller, player = context.controller, context.player
    local pawn = valid(controller) and controller.Pawn
    if not valid(pawn) or not valid(player) or pawn:GetAddress()~=player:GetAddress() then
        return false, "Skif’s inventory changed.", 0
    end
    local before = context.mediator:GetItemsCountInInventory(player, sid)
    if type(before) ~= "number" or before < 0 then return false, "Cannot read the item count.", 0 end

    -- A dispatch error can happen after the grant. Read back once and never retry.
    local durability = percent / 100
    local dispatched, dispatchError
    if valid(context.manager) then
        dispatched, dispatchError = pcall(function() context.manager:XCreateItemInInventoryByID(sid, 0, quantity, durability) end)
    else
        local kismet = context.kismet
        if not valid(kismet) then return false, "The item grant interface is unavailable.", 0 end
        local command = ("XCreateItemInInventoryByID %s 0 %d %.2f"):format(sid, quantity, durability)
        dispatched, dispatchError = pcall(function() kismet:ExecuteConsoleCommand(player, command, controller) end)
    end
    local read, after = pcall(function() return context.mediator:GetItemsCountInInventory(player, sid) end)
    if not read or type(after) ~= "number" or after < before then
        return false, "Item count unavailable after spawn. Check Skif’s inventory."
    end
    local added = after - before
    print(("[ZoneIndexer] Spawn %s requested=%d before=%d after=%d\n"):format(sid, quantity, before, after))
    if added == 0 then
        if not dispatched then print("[ZoneIndexer] Spawn dispatch: " .. tostring(dispatchError) .. "\n") end
        return false, "No increase in Skif’s inventory was observed.", 0
    end
    if not silent then
        local played, result = pcall(playPickup, player, switchPath)
        if not played or not result then print("[ZoneIndexer] Pickup sound unavailable.\n") end
    end
    if added ~= quantity then
        return false, ("Inventory increased by %d. Requested %d."):format(added, quantity), added
    end
    return true, nil, added
end

-- Call on the game thread with the SID from the selected catalogue row.
local function spawn(context, sid, quantity, conditionPercent, switchPath, silent)
    if type(sid) ~= "string" or not sid:match("^[%w_.-]+$") then return false, "Invalid item SID." end
    if type(quantity) ~= "number" or quantity % 1 ~= 0 then
        return false, "Quantity must be a whole number."
    end
    if quantity < 1 or quantity > 999 then return false, "Quantity must be between 1 and 999." end
    if conditionPercent == nil then conditionPercent = 100 end
    if type(conditionPercent) ~= "number" or conditionPercent % 1 ~= 0
        or conditionPercent < 1 or conditionPercent > 100 then
        return false, "Condition must be a whole percentage between 1 and 100."
    end
    local called, result, reason, added = pcall(grant, context, sid, quantity, conditionPercent, switchPath, silent)
    if not called then
        print("[ZoneIndexer] Inventory error: " .. tostring(result) .. "\n")
        return false, "Inventory access failed. Check Skif’s inventory."
    end
    return result, reason, added
end

function inventory.spawn(...) return spawn(nil,...) end

-- One player and one grant binding for the synchronous filtered batch.
function inventory.batchSpawner()
    local context=grantContext()
    return function(...) return spawn(context,...) end
end

return inventory
