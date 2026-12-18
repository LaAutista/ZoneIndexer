-- From the project directory: lua tests/inventory.lua
package.path = "runtime/?.lua;" .. package.path
local function object(fields)
    fields.IsValid = function() return true end
    fields.GetAddress = function(self) return self end
    return fields
end
local invalid = {IsValid = function() return false end}
local pcClass, event = object({}), object({})
local worldLocation, worldRotation = {}, {}
local player = object({
    IsA = function(_, class) return class == pcClass end,
    K2_GetActorLocation = function() return worldLocation end,
    K2_GetActorRotation = function() return worldRotation end
})
local controller = object({Pawn = player})
local count, delta, calls, sounds, reads
local throwAfterGrant, failReadback, playingId, expectedCommand
local typedCalls, hasManager
local manager = object({XCreateItemInInventoryByID = function(_, sid, uid, quantity, durability)
    typedCalls = typedCalls + 1
    assert(sid == "Bandage" and uid == 0 and quantity == 3 and durability == 0.42)
    count = count + delta
    if throwAfterGrant then error("ambiguous native return") end
end})
FindFirstOf = function(class)
    assert(class == "CustomConsoleManagerRK")
    return hasManager and manager or invalid
end
local mediator = object({GetItemsCountInInventory = function(_, owner, sid)
    assert(owner == player and sid == "Bandage")
    reads = reads + 1
    if failReadback and reads == 2 then error("lost world") end
    return count
end})
local kismet = object({ExecuteConsoleCommand = function(_, context, cmd, target)
    calls = calls + 1
    assert(context == player and target == controller and cmd == expectedCommand)
    count = count + delta
    if throwAfterGrant then error("ambiguous return") end
end})
local audio = object({PostEventAtLocation = function(_, input, loc, rot, context)
    assert(input == event and loc == worldLocation and rot == worldRotation and context == player)
    assert(reads == 2 and count > 7)
    sounds = sounds + 1
    return playingId
end})
local pickup = "/Game/_STALKER2/Audio/WwiseAudio/Events/Items/SFX_Item_Pickup.SFX_Item_Pickup"
local objects = {
    ["/Script/Stalker2.PC"] = pcClass, ["/Script/Stalker2.Default__CppMediator"] = mediator,
    ["/Script/AkAudio.Default__AkGameplayStatics"] = audio, [pickup] = event
}
local controllerReads, objectFinds = 0, 0
StaticFindObject = function(path) objectFinds=objectFinds+1; return objects[path] or invalid end
LoadAsset = function(path) assert(path == pickup:match("^(.+)%.")) objects[pickup] = event end
package.preload.UEHelpers = function() return {
    GetPlayerController = function() controllerReads=controllerReads+1; return controller end,
    GetKismetSystemLibrary = function() return kismet end
} end
local inventory = dofile("runtime/inventory.lua")

local function reset()
    count, delta, calls, sounds, reads = 7, 3, 0, 0, 0
    typedCalls, hasManager = 0, false
    throwAfterGrant, failReadback, playingId = false, false, 1234
    expectedCommand = "XCreateItemInInventoryByID Bandage 0 3 1.00"
end
local function request() return inventory.spawn("Bandage", 3) end
reset()
objects[pickup] = nil -- cold package load uses the package name, then resolves the event export
assert(request() and count == 10 and calls == 1 and sounds == 1)
local grantPath = "/Script/Stalker2.CustomConsoleManagerRK:XCreateItemInInventoryByID"
reset()
hasManager = true
assert(request() and calls == 1 and typedCalls == 0)
reset()
hasManager, objects[grantPath] = true, object({})
local direct, _, added = inventory.spawn("Bandage", 3, 42)
assert(direct and added == 3 and calls == 0 and typedCalls == 1 and sounds == 1)
reset()
hasManager, throwAfterGrant = true, true
assert(inventory.spawn("Bandage", 3, 42) and count == 10 and calls == 0 and typedCalls == 1)
reset()
hasManager, throwAfterGrant, delta = true, true, 0
local failed, _, zero = inventory.spawn("Bandage", 3, 42)
assert(not failed and zero == 0 and calls == 0 and typedCalls == 1 and sounds == 0)
reset()
objects[pickup] = nil
expectedCommand = "XCreateItemInInventoryByID Bandage 0 3 0.42"
assert(inventory.spawn("Bandage", 3, 42) and calls == 1 and sounds == 1)
reset()
delta = 1
local ok, reason, partial = request()
assert(not ok and partial == 1 and reason:find("increased by 1", 1, true) and calls == 1 and sounds == 1)
reset()
delta = 0
assert(not request() and calls == 1 and sounds == 0)
reset()
throwAfterGrant = true
assert(request() and calls == 1 and sounds == 1)
reset()
failReadback = true
assert(not request() and count == 10 and calls == 1 and sounds == 0)
reset()
playingId = 0
assert(request() and count == 10 and calls == 1 and sounds == 1)
reset()
assert(inventory.spawn("Bandage", 3, 100, nil, true) and count == 10 and calls == 1 and sounds == 0)

reset()
local beforeControllers=controllerReads
local batch=inventory.batchSpawner()
local beforeFinds=objectFinds
assert(batch("Bandage",3,100,nil,true) and batch("Bandage",3,100,nil,true))
assert(count==13 and calls==2 and reads==4 and sounds==0)
assert(controllerReads==beforeControllers+1 and objectFinds==beforeFinds)
controller.Pawn=object({})
assert(not batch("Bandage",3,100,nil,true) and count==13 and calls==2)
controller.Pawn=player

-- Wwise switches are local to this one-shot component. A post of uncertain outcome is never repeated.
local switchPath = "/Game/Example/Switch.Switch"
local switch = object({})
objects[switchPath] = switch
local setupFails, postThrows, reject, creations, posts, destroys
local component = object({
    SetSwitch = function(_, value, group, state)
        assert(value == switch and group == "" and state == "")
        if setupFails then error("missing switch") end
    end,
    PostAssociatedAkEvent = function(_, mask, delegate)
        assert(mask == 0 and delegate == nil)
        posts = posts + 1
        if postThrows then error("uncertain outcome") end
        return reject and 0 or 1234
    end,
    K2_DestroyComponent = function() destroys = destroys + 1 end,
})
audio.SpawnAkComponentAtLocation = function(_, owner, audioEvent, loc, rot, autoPost, name, autoDestroy)
    assert(owner == player and audioEvent == event and loc == worldLocation and rot == worldRotation)
    assert(reads == 2 and not autoPost and name == "" and autoDestroy)
    creations = creations + 1
    return component
end
local function switched(setupError, ambiguous, rejected)
    reset()
    setupFails, postThrows, reject = setupError, ambiguous, rejected
    creations, posts, destroys = 0, 0, 0
    assert(inventory.spawn("Bandage", 3, nil, switchPath) and count == 10 and calls == 1)
end
switched(false, false, false); assert(creations == 1 and posts == 1 and destroys == 0 and sounds == 0)
switched(true, false, false); assert(posts == 0 and destroys == 1 and sounds == 1)
switched(false, true, false); assert(posts == 1 and destroys == 1 and sounds == 0)
switched(false, false, true); assert(posts == 1 and destroys == 1 and sounds == 1)
reset()
controller.Pawn = invalid
assert(not request() and calls == 0 and sounds == 0)
controller.Pawn = player
for _, value in ipairs({0, -1, 1.2, 1000, "1", math.huge, 0/0}) do
    assert(not inventory.spawn("Bandage", value))
end
for _, value in ipairs({0, 1.5, 101, "10", math.huge, 0/0}) do
    assert(not inventory.spawn("Bandage", 1, value))
end
for _, value in ipairs({"", "Bandage|Other", "Bandage 0 1 1", "A\nB"}) do
    assert(not inventory.spawn(value, 1))
end
assert(calls == 0 and sounds == 0)
print("Inventory checks passed")
