-- Run from the project root: lua tests/player_test.lua
package.path = "runtime/?.lua;tools/?.lua;" .. package.path

local playerClass = {IsValid = function() return true end}
function StaticFindObject(path) return path == "/Script/Stalker2.PC" and playerClass or nil end
local function object(address)
    return {IsValid = function() return true end, GetAddress = function() return address end}
end
local world, pc = object(1000), object(2000)
function pc:GetWorld() return self.world or world end
function pc:IsLocalPlayerController() return not self.remote end

local nextAddress, serial = 0, 0
local function newPawn(address)
    if not address then nextAddress = nextAddress + 1; address = nextAddress end
    serial = serial + 1
    local name = "PC /Game/Map.BP_Stalker2Character_C_" .. serial
    local s = {maxHP = 100, hp = 40, maxSP = 80, sp = 10, rad = 5, bleed = 2, speed = 1}
    local p = {s = s, calls = {}, bPressedJump = false, time = 10,
        CharacterMovement = {JumpZVelocity = 420, IsValid = function() return true end}}
    function p.CharacterMovement:IsFalling() return p.falling == true end
    function p.CharacterMovement:IsMovingOnGround() return not p.falling and not p.flying end
    -- Each read is a new game frame unless the test freezes time.
    function p:GetGameTimeSinceCreation()
        if not self.frozen then self.time = self.time + 0.016 end
        return self.time
    end
    function p:IsValid() return not self.dead end
    function p:GetAddress() return address end
    function p:GetFullName() return name end
    function p:IsA(class) return class == playerClass and not self.npc end
    function p:GetController() return self.controller or pc end
    function p:GetWorld() return self.world or world end
    function p:GetMaxHP() return s.maxHP end
    function p:SetMaxHP(v) self.calls[#self.calls + 1] = "SetMaxHP"; if not self.deaf then s.maxHP = self.clamp or v end end
    function p:GetHP() return s.hp end
    -- Retail 2.1: whole points only. `clamps` models an engine that caps a forced value.
    local function whole(v) assert(math.type(v) == "integer", "ForceSet takes an IntProperty") return v end
    function p:ForceSetHP(v) if not self.deaf then s.hp = self.clamps and math.min(whole(v), s.maxHP) or whole(v) end end
    function p:GetMaxSP() return s.maxSP end
    function p:SetMaxSP(v) s.maxSP = v end
    function p:GetSP() return s.sp end
    function p:ForceSetSP(v) s.sp = self.clamps and math.min(whole(v), s.maxSP) or whole(v) end
    function p:GetRadiation() return s.rad end
    function p:ForceSetRadiation(v) s.rad = v end
    function p:GetBleeding() return s.bleed end
    function p:ForceSetBleeding(v) s.bleed = v end
    function p:GetSpeedMultiplier() return s.speed end
    function p:SetSpeedMultiplier(v) s.speed = v end
    return p
end

local pawn = newPawn()
pc.Pawn = pawn
local viewport, gameplay = object(1100), object(1200)
viewport.world = world
local controllers = {[world] = pc}
function gameplay:GetPlayerController(context, index)
    assert(context == viewport and index == 0)
    return controllers[context.world]
end
package.preload.UEHelpers = function() return {
    GetPlayerController = function() return pc end,
    GetGameViewportClient = function() return viewport end,
    GetGameplayStatics = function() return gameplay end,
} end
local player = require("player")

assert(player.available())
-- A valid local Skif still belongs to the old world while the viewport switches.
viewport.world = object(1001)
assert(not player.available())
viewport.world = world
-- The current world's controller has changed before UEHelpers' global lookup catches up.
controllers[world] = object(2001)
assert(not player.available())
controllers[world] = pc
viewport.world = nil
assert(not player.available())
viewport.world = world
assert(player.available())

-- Three calm frames, as the menu's poll would have sampled them.
local function settle() for _ = 1, 3 do player.observe() end end
local function row(rows, id)
    for _, r in ipairs(rows) do if r.id == id then return r end end
end

-- The reviewed allowlist: exactly the five controls with durable live proof, in menu order.
local function shippedIds()
    local ids = {}
    for _, r in ipairs(player.snapshot()) do ids[#ids + 1] = r.id end
    return table.concat(ids, ",")
end
local SHIPPED = "jump_height,full_heal,clear_radiation,clear_bleeding,refill_stamina"
assert(shippedIds() == SHIPPED)
-- Withheld candidates are refused without a game call, by every entry point.
local jump = pawn.CharacterMovement.JumpZVelocity
-- The withheld candidate and ids that were never candidates: all the same refusal.
-- The caps are QA candidates only: the game undoes them a frame later.
for _, id in ipairs({"max_health", "stamina_capacity", "move_speed", "health_regen", "stamina_regen", "hunger_rate", "thirst_rate",
    "radiation_resistance", "bleed_resistance", "carry_weight", "sprint_multiplier", "fall_damage"}) do
    assert(not player.set(id, 1) and not player.set(id, 500) and not player.act(id) and not player.resetOne(id), id)
end
assert(pawn.CharacterMovement.JumpZVelocity == jump and pawn.s.speed == 1 and #pawn.calls == 0)
assert(pawn.s.maxHP == 100 and pawn.s.maxSP == 80)

-- The shipped module has no bypass; the QA opener reaches the allowlist from outside.
assert(player.qa == nil)
local closeQa = require("player_qa")(player)

-- Every candidate with its live value. Before any write the default follows the live value.
local rows = player.snapshot()
assert(#rows == 7 and not row(rows, "move_speed"))
assert(row(rows, "max_health").default == 100)
pawn.s.maxHP = 130 -- gear changed it while the menu was open
rows = player.snapshot()
local hp = row(rows, "max_health")
assert(hp.kind == "slider" and hp.value == 130 and hp.default == 130 and hp.min == 32.5 and hp.max == 520 and hp.step == 1)
assert(row(rows, "full_heal").kind == "action" and row(rows, "full_heal").value == nil)
assert(row(rows, "full_heal").group == "Recovery Actions")
assert(row(rows, "jump_height").default == 420)

-- A write is confirmed by readback and the baseline stays the first value seen.
assert(player.set("max_health", 200) and pawn.s.maxHP == 200)
hp = row(player.snapshot(), "max_health")
assert(hp.value == 200 and hp.default == 130)
settle()
assert(player.set("jump_height", 840) and pawn.CharacterMovement.JumpZVelocity == 840)

-- Out of range, unknown, wrong kind and non-numbers are refused without a game call.
local n = #pawn.calls
assert(not player.set("max_health", 9999) and not player.set("max_health", 0 / 0))
assert(not player.set("max_health", "200") and not player.set("nope", 1))
assert(not player.set("full_heal", 1) and not player.act("max_health"))
assert(#pawn.calls == n and pawn.s.maxHP == 200)

-- A game that ignores the write reports failure and the value is unchanged.
pawn.deaf = true
local ok, why = player.set("max_health", 300)
assert(not ok and why == "the game did not take the change" and pawn.s.maxHP == 200)
pawn.deaf = nil
-- A game that clamps the write: the previous value is put back.
pawn.clamp = 250
ok = player.set("max_health", 300)
pawn.clamp = nil
assert(not ok)

-- Actions are verified by readback.
assert(player.act("full_heal") and pawn.s.hp == pawn.s.maxHP)
assert(player.act("clear_radiation") and pawn.s.rad == 0)
assert(player.act("clear_bleeding") and pawn.s.bleed == 0)
assert(player.act("refill_stamina") and pawn.s.sp == 80)
pawn.s.hp, pawn.deaf = 10, true
assert(not player.act("full_heal") and pawn.s.hp == 10)
pawn.deaf = nil

-- A fractional cap: whole points only. Without engine clamping the fill stops at the points below
-- the cap and never overshoots; with clamping it reaches the cap exactly.
pawn.s.maxHP, pawn.s.hp, pawn.s.maxSP, pawn.s.sp = 130.5, 10, 80.25, 5
assert(player.act("full_heal") and pawn.s.hp == 130 and player.act("refill_stamina") and pawn.s.sp == 80)
pawn.clamps, pawn.s.hp, pawn.s.sp = true, 10, 5
assert(player.act("full_heal") and pawn.s.hp == 130.5 and player.act("refill_stamina") and pawn.s.sp == 80.25)
pawn.clamps, pawn.s.maxSP = nil, 80

-- reset restores what this module changed, and leaves a value the game changed since.
pawn.s.maxHP = 200
assert(player.set("max_health", 220) and player.set("stamina_capacity", 160))
pawn.s.maxSP = 120 -- changed by the game or another mod after our write
local good, failed = player.reset()
assert(good and #failed == 0)
assert(pawn.s.maxHP == 200 and pawn.CharacterMovement.JumpZVelocity == 420 and pawn.s.maxSP == 120)
assert(row(player.snapshot(), "stamina_capacity").default == 120) -- stale baseline dropped
pawn.s.maxHP = 130
n = #pawn.calls
assert(player.reset() and #pawn.calls == n) -- nothing owed, nothing written

-- A restore the game refuses stays owed and is reported.
assert(player.set("max_health", 180))
pawn.deaf = true
good, failed = player.reset()
assert(not good and failed[1] == "max_health")
pawn.deaf = nil
assert(player.reset() and pawn.s.maxHP == 130)

-- A value changed elsewhere after our write becomes the baseline of the next write.
assert(player.set("max_health", 150))
pawn.s.maxHP = 110
assert(player.set("max_health", 140) and row(player.snapshot(), "max_health").default == 110)
assert(player.reset() and pawn.s.maxHP == 110)
pawn.s.maxHP = 130

-- The same without a write in between: the row itself reports the external value as value and
-- default, the range follows it, and reset leaves it alone.
assert(player.set("max_health", 150) and row(player.snapshot(), "max_health").default == 130)
pawn.s.maxHP = 90 -- replaced by another mod
local lost = row(player.snapshot(), "max_health")
assert(lost.value == 90 and lost.default == 90 and lost.min == 22.5 and lost.max == 360)
n = #pawn.calls
assert(player.reset() and #pawn.calls == n and pawn.s.maxHP == 90)
pawn.s.maxHP = 130

-- resetOne restores just that slider and releases just its baseline.
settle()
assert(player.set("max_health", 150) and player.set("jump_height", 630))
local one, said = player.resetOne("max_health")
assert(one and said == "restored" and pawn.s.maxHP == 130 and pawn.CharacterMovement.JumpZVelocity == 630)
assert(row(player.snapshot(), "jump_height").default == 420) -- the other slider is still owned
n = #pawn.calls
one, said = player.resetOne("max_health")
assert(one and said == "nothing to restore" and #pawn.calls == n)
-- Changed elsewhere: left alone, ownership released.
assert(player.set("max_health", 150))
pawn.s.maxHP = 95
n = #pawn.calls
one, said = player.resetOne("max_health")
assert(one and said == "changed elsewhere; left as is" and #pawn.calls == n and pawn.s.maxHP == 95)
pawn.s.maxHP = 130
-- A refused restore stays owed; unknown ids, actions and a missing pawn are refused.
assert(player.set("max_health", 150))
pawn.deaf = true
one, said = player.resetOne("max_health")
assert(not one and said == "the game did not take the restore")
pawn.deaf = nil
assert(player.resetOne("max_health") and pawn.s.maxHP == 130)
assert(not player.resetOne("nope") and not player.resetOne("full_heal"))
pc.Pawn = nil
assert(not player.resetOne("max_health"))
pc.Pawn = pawn
settle()
assert(player.resetOne("jump_height") and pawn.CharacterMovement.JumpZVelocity == 420)

-- Jump Height: the game rewrites the take-off speed during a jump (captured value every frame while
-- held or falling, the pre-jump value on the first calm frame), so edits and resets wait for three
-- distinct calm frames.
local cm = pawn.CharacterMovement
settle()
assert(row(player.snapshot(), "jump_height").ready == true)
assert(player.set("jump_height", 630) and cm.JumpZVelocity == 630)
-- Skif jumps with our value: the game captured 630 and keeps writing it.
pawn.falling = true
local held = row(player.snapshot(), "jump_height")
assert(held.ready == false and held.status:find("release Jump", 1, true) and held.default == 420)
-- Reset before landing is refused: nothing written, still owed.
n = #pawn.calls
local okJump, whyJump = player.resetOne("jump_height")
assert(not okJump and whyJump == held.status and cm.JumpZVelocity == 630)
good, failed = player.reset()
assert(not good and failed[1] == "jump_height" and cm.JumpZVelocity == 630)
assert(not player.set("jump_height", 500) and cm.JumpZVelocity == 630)
-- Landing frame: calm, but the stock timer has not fired yet. One and two calm frames are not enough.
pawn.falling = false
assert(player.observe() == false and not player.resetOne("jump_height"))
cm.JumpZVelocity = 630 -- the stock restore writes the pre-jump value (ours)
-- The same frame sampled again proves nothing.
pawn.frozen = true
for _ = 1, 5 do player.observe() end
assert(not player.resetOne("jump_height") and cm.JumpZVelocity == 630)
pawn.frozen = nil
-- observe reports the flip to ready exactly once; then the reset goes through and holds.
assert(player.observe() == true and player.observe() == false)
assert(row(player.snapshot(), "jump_height").ready == true)
assert(player.resetOne("jump_height") and cm.JumpZVelocity == 420)
assert(row(player.snapshot(), "jump_height").default == 420)
-- Mid-air the game may write a different speed: that is not "changed elsewhere", ownership is kept.
settle()
assert(player.set("jump_height", 630))
pawn.falling, cm.JumpZVelocity = true, 700
assert(row(player.snapshot(), "jump_height").default == 420)
pawn.falling, cm.JumpZVelocity = false, 630
settle()
assert(player.resetOne("jump_height") and cm.JumpZVelocity == 420)
-- Not falling is not enough: flying or disabled movement is not on the ground.
settle()
pawn.flying = true
assert(not player.set("jump_height", 630) and row(player.snapshot(), "jump_height").ready == false)
pawn.flying = nil
-- Jump held on the ground counts as not settled; so does a long unseen gap, and a build without the flag.
settle()
pawn.bPressedJump = true
assert(not player.set("jump_height", 630))
pawn.bPressedJump = false
settle()
pawn.time = pawn.time + 5 -- menu was not polling: a whole jump could have happened
assert(not player.set("jump_height", 630) and cm.JumpZVelocity == 420)
settle()
pawn.bPressedJump = nil
assert(not player.set("jump_height", 630))
pawn.bPressedJump = false
-- A value another mod set while settled is theirs: reset leaves it alone.
settle()
assert(player.set("jump_height", 630))
cm.JumpZVelocity = 555
settle()
n = #pawn.calls
okJump, whyJump = player.resetOne("jump_height")
assert(okJump and whyJump == "changed elsewhere; left as is" and cm.JumpZVelocity == 555)
cm.JumpZVelocity = 420
-- Other sliders are never gated by jump state.
pawn.falling = true
assert(player.set("max_health", 150) and player.resetOne("max_health") and row(player.snapshot(), "max_health").ready == true)
pawn.falling = false

-- The engine replaces a cap after our write was read back in the same frame: observe() asks for one
-- redraw, and that redraw shows the true value as value and baseline. Nothing is written.
local function advance(seconds) pawn.time = pawn.time + seconds end
assert(player.set("max_health", 137) and row(player.snapshot(), "max_health").value == 137)
advance(1)
assert(player.observe() == false) -- still what was shown
pawn.s.maxHP = 100 -- stock recalculation, or another mod
n = #pawn.calls
assert(player.observe() == false) -- inside the comparison period: not yet
advance(1)
assert(player.observe() == true and player.observe() == false)
advance(1)
assert(player.observe() == false and #pawn.calls == n) -- reported once, no write
local truth = row(player.snapshot(), "max_health")
assert(truth.value == 100 and truth.default == 100 and #pawn.calls == n)
advance(1)
assert(player.observe() == false and player.resetOne("max_health") and pawn.s.maxHP == 100)
pawn.s.maxHP = 130
player.snapshot()
-- A mid-air jump speed is expected to move and asks for no redraw of its own.
settle()
player.snapshot()
pawn.falling, pawn.CharacterMovement.JumpZVelocity = true, 700
advance(1); player.observe() -- the readiness flip
advance(1)
assert(player.observe() == false)
pawn.falling, pawn.CharacterMovement.JumpZVelocity = false, 420
settle()
player.snapshot()

-- Only the local controller's own player-class pawn in the controller's world is Skif.
for _, flag in ipairs({"npc", "controller", "world"}) do
    pawn[flag] = flag == "npc" or object(3000)
    assert(#player.snapshot() == 0 and not player.set("max_health", 150) and not player.act("full_heal"))
    pawn[flag] = nil
end
pc.remote = true
assert(#player.snapshot() == 0)
pc.remote = nil
local isLocal = pc.IsLocalPlayerController
pc.IsLocalPlayerController = nil -- a build without the function: no Skif, no error
assert(#player.snapshot() == 0 and not player.set("max_health", 150) and player.reset())
pc.IsLocalPlayerController = isLocal
assert(pawn.s.maxHP == 130)

-- A new pawn at a reused address is still a new session.
assert(player.set("max_health", 180))
local reused = newPawn(pawn:GetAddress())
pc.Pawn = reused
assert(row(player.snapshot(), "max_health").default == 100)
assert(player.reset() and reused.s.maxHP == 100 and #reused.calls == 0)
pc.Pawn = pawn
pawn.s.maxHP = 130

-- invalidate forgets what was written without touching the game.
assert(player.set("max_health", 180))
player.invalidate()
n = #pawn.calls
assert(player.reset() and #pawn.calls == n and pawn.s.maxHP == 180)
pawn.s.maxHP = 130

-- A new pawn is a new session: fresh baseline, and the old pawn's values are never written to it.
assert(player.set("max_health", 180))
local second = newPawn()
second.s.maxHP = 90
pc.Pawn = second
assert(row(player.snapshot(), "max_health").default == 90)
assert(player.reset() and second.s.maxHP == 90 and #second.calls == 0)

-- No pawn: empty snapshot, refusals, and reset is a no-op.
pc.Pawn = nil
assert(#player.snapshot() == 0 and not player.set("max_health", 100) and not player.act("full_heal"))
assert(player.reset())

-- A game build without one of the functions simply omits that control.
local bare = newPawn()
bare.GetMaxSP = nil
pc.Pawn = bare
rows = player.snapshot()
assert(not row(rows, "stamina_capacity") and row(rows, "max_health"))

-- Closing the QA opener restores exactly the shipped allowlist.
closeQa()
pc.Pawn = newPawn()
assert(shippedIds() == SHIPPED and not player.set("max_health", 120) and not player.set("stamina_capacity", 90))

-- UE4SS preserves scalars across an actual OnUnload and replaces all Lua locals.
local shared = {}
ModRef = {
    GetSharedVariable=function(_,key) return shared[key] end,
    SetSharedVariable=function(_,key,value)
        assert(value == nil or type(value) == "string")
        shared[key] = value
    end,
}
local birth = 93.75
function gameplay:GetTimeSeconds(actor) return actor.time + birth end
local function reload()
    if ModRef.OnUnload then ModRef.OnUnload() end
    package.loaded.player = nil
    player = require("player")
end
reload()
settle()
assert(player.set("jump_height",800))
reload()
reload() -- a second reload before the first pawn read preserves the single-use handoff
settle()
assert(row(player.snapshot(),"jump_height").default == 420)
assert(player.set("jump_height",800)) -- the saved preference is replayed
assert(player.resetOne("jump_height") and pc.Pawn.CharacterMovement.JumpZVelocity == 420)

assert(player.set("jump_height",800))
pc.Pawn.CharacterMovement.JumpZVelocity = 560 -- another writer during the reload
reload()
settle()
assert(player.resetOne("jump_height") and pc.Pawn.CharacterMovement.JumpZVelocity == 560)
assert(player.set("jump_height",800))
birth = birth + 1 -- same controller, world, name, pointer and value but a new actor
reload()
settle()
assert(row(player.snapshot(),"jump_height").default == 800)
assert(player.resetOne("jump_height") and pc.Pawn.CharacterMovement.JumpZVelocity == 800)
assert(player.set("jump_height",950))
reload()
player.invalidate() -- travel before the first pawn read discards the ticket
settle()
assert(row(player.snapshot(),"jump_height").default == 950)
ModRef = nil

print("player_test: ok")
