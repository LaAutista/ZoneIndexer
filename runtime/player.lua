-- Zone Indexer Tuning > Player: live sliders and one-shot recovery actions on Skif's own pawn.
--
-- Every control wraps a reflected function of the shipped game that has a matching getter, so each
-- write is confirmed by reading the game back. Nothing is patched and no value is assumed: a
-- control's "default" is what the game reported before this module first wrote to it.
--
-- A control exists for callers only when its id is in ALLOW. That list is reviewed by hand and grows
-- only with a measured result from tools/player_probe.lua. This module has no way around it; the
-- probe and the tests open it from outside with tools/player_qa.lua, which is not packaged.
local helpers = require("UEHelpers")
local player = {}

-- id -> true. Each entry passed tools/player_probe.lua on a possessed retail Skif (evidence/player.md).
-- max_health and stamina_capacity are withheld: SetMaxHP/SetMaxSP read back in the same frame, but
-- a clean retail trace showed the game putting both caps back to 100 on the next frame. They stay
-- QA candidates until a cap the game's own simulation keeps is found; nothing reapplies them.
local ALLOW = {jump_height = true, full_heal = true, refill_stamina = true, clear_radiation = true,
    clear_bleeding = true}

local function valid(obj)
    return obj and obj:IsValid()
end

local function number(fn, ...)
    local called, value = pcall(fn, ...)
    return called and type(value) == "number" and value == value and math.abs(value) ~= math.huge and value or nil
end

-- ForceSetHP and ForceSetSP take whole points (IntProperty on retail 2.1) while the caps are floats.
-- Fills to the whole points below the cap, then tries the next point up and keeps it only if the
-- game clamps it to the cap; a game that would let it overshoot gets the lower value back.
local function fill(pawn, get, getMax, force)
    local cap = pawn[getMax](pawn)
    local whole = math.floor(cap)
    pawn[force](pawn, whole)
    if cap > whole then
        pawn[force](pawn, whole + 1)
        if pawn[get](pawn) > cap + 0.01 then pawn[force](pawn, whole) end
    end
end

local function filled(pawn, get, getMax)
    local now, cap = pawn[get](pawn), pawn[getMax](pawn)
    return now >= math.floor(cap) - 0.01 and now <= cap + 0.01
end

local function movement(pawn)
    local component = pawn.CharacterMovement
    return valid(component) and component or nil
end

-- The game owns JumpZVelocity during a jump. Its DoJump captures the speed and re-arms a next-tick
-- timer (PC:RestorePlayersJumpSpeed) that rewrites the captured value every frame while jump is
-- held or Skif is falling, and writes the pre-jump value once on the first frame that is neither.
-- A write of ours in that window is silently replaced, so the speed is only read as settled, and
-- only written, after three distinct advancing game frames with jump released and Skif walking
-- on the ground (not falling is not enough: flying or disabled movement is not falling either):
-- the frame that ends the jump, the frame its last timer fires in, and one clear frame.
local ground = {count = 0} -- {key = session it belongs to, t = game time of the last sample, count}
local SETTLED, MAX_GAP = 3, 0.4 -- an observation older than MAX_GAP seconds has expired and proves nothing

local function sampleGround(pawn, key)
    if ground.key ~= key then ground = {key = key, count = 0} end
    local t = number(function() return pawn:GetGameTimeSinceCreation() end)
    local called, calm = pcall(function()
        local component = movement(pawn)
        return pawn.bPressedJump == false and component:IsFalling() == false and component:IsMovingOnGround() == true
    end)
    if not t or not called or not calm then ground.count, ground.t = 0, t return end
    if ground.t and t == ground.t then return end -- the same frame again proves nothing new
    if ground.t and (t < ground.t or t - ground.t > MAX_GAP) then ground.count = 0 end
    ground.count, ground.t = ground.count + 1, t
end

-- read(pawn) -> number | nil, write(pawn, value). settled(pawn, key) -> boolean, where present,
-- says whether the game has stopped writing the value itself; `wait` is what to tell the player. Sliders give their range from the live baseline.
local CONTROLS = {
    {id = "max_health", group = "Vitality", label = "Max Health", description = "Set maximum health points.",
        kind = "slider", step = 1,
        read = function(p) return p:GetMaxHP() end, write = function(p, v) p:SetMaxHP(v) end,
        range = function(base) return base * 0.25, base * 4 end},
    {id = "stamina_capacity", group = "Vitality", label = "Stamina Capacity", description = "Maximum stamina points.",
        kind = "slider", step = 1,
        read = function(p) return p:GetMaxSP() end, write = function(p, v) p:SetMaxSP(v) end,
        range = function(base) return base * 0.25, base * 4 end},
    {id = "jump_height", group = "Movement", label = "Jump Height", description = "Take-off speed (cm/s).",
        kind = "slider", step = 10,
        read = function(p) return movement(p).JumpZVelocity end,
        write = function(p, v) movement(p).JumpZVelocity = v end,
        range = function(base) return base * 0.5, base * 3 end,
        settled = function(p, key) sampleGround(p, key) return ground.count >= SETTLED end,
        wait = "Land and release Jump to edit."},
    -- Actions: run(pawn), then done(pawn) must hold.
    {id = "full_heal", group = "Recovery Actions", label = "Full Heal", description = "Restore all health.", kind = "action",
        read = function(p) return p:GetHP() end,
        run = function(p) fill(p, "GetHP", "GetMaxHP", "ForceSetHP") end,
        done = function(p) return filled(p, "GetHP", "GetMaxHP") end},
    {id = "clear_radiation", group = "Recovery Actions", label = "Clear Radiation", description = "Remove radiation.", kind = "action",
        read = function(p) return p:GetRadiation() end,
        run = function(p) p:ForceSetRadiation(0) end,
        done = function(p) return p:GetRadiation() <= 0.01 end},
    {id = "clear_bleeding", group = "Recovery Actions", label = "Clear Bleeding", description = "Remove bleeding.", kind = "action",
        read = function(p) return p:GetBleeding() end,
        run = function(p) p:ForceSetBleeding(0) end,
        done = function(p) return p:GetBleeding() <= 0.01 end},
    {id = "refill_stamina", group = "Recovery Actions", label = "Refill Stamina", description = "Restore stamina.", kind = "action",
        read = function(p) return p:GetSP() end,
        run = function(p) fill(p, "GetSP", "GetMaxSP", "ForceSetSP") end,
        done = function(p) return filled(p, "GetSP", "GetMaxSP") end},
}

local session -- {pawn, key, base = {id = value before our first write}, wrote = {id = our last value}}

-- UE4SS preserves shared scalars when it replaces the Lua state. Its unload callback
-- runs outside gameplay: only copy Lua numbers and the already-verified identity there.
local reloadKey = "ZoneIndexer.JumpOwnership.v1"
local carry, hotReload
if ModRef then
    hotReload = pcall(function()
        carry = ModRef:GetSharedVariable(reloadKey)
        ModRef:SetSharedVariable(reloadKey, nil)
        ModRef.OnUnload = function()
            local ticket = carry
            if session and session.birth and session.base.jump_height and session.wrote.jump_height then
                ticket = ("%.17g %.17g %.17g\n%s"):format(session.birth, session.base.jump_height,
                    session.wrote.jump_height, session.key)
            end
            ModRef:SetSharedVariable(reloadKey, ticket)
        end
    end)
end

-- Actor creation time is stable across a script reload, even when the game clock has
-- advanced. It distinguishes another pawn reusing an address and name in the same world.
local function birthTime(pawn)
    return number(function()
        local age = pawn:GetGameTimeSinceCreation()
        return helpers.GetGameplayStatics():GetTimeSeconds(pawn) - age
    end)
end

local function recoverJump()
    if type(carry) ~= "string" then carry = nil return end
    local born, base, written, key = carry:match("^(%S+) (%S+) (%S+)\n(.+)$")
    carry = nil
    if key ~= session.key then return end
    born, base, written = tonumber(born), tonumber(base), tonumber(written)
    local birth = birthTime(session.pawn)
    if not born or not birth or math.abs(birth - born) > 0.01 then return end
    if not base or not written or not (base > 0 and base <= 3.4028234663852886e38
        and written >= base * 0.5 and written <= base * 3) then return end
    session.birth, session.base.jump_height, session.wrote.jump_height = birth, base, written
end

local function same(a, b)
    return valid(a) and valid(b) and a:GetAddress() == b:GetAddress()
end

-- Skif's live pawn: the local player controller's own pawn of the game's player class, in the
-- controller's world. Anything else is not ours to touch.
local function identify(requireViewport)
    local pc = helpers.GetPlayerController()
    local pawn = valid(pc) and pc.Pawn or nil
    local class = StaticFindObject("/Script/Stalker2.PC")
    if not valid(pawn) or not valid(class) or not pawn:IsA(class) then return nil end
    if pc:IsLocalPlayerController() ~= true or not same(pawn:GetController(), pc) then return nil end
    local world = pawn:GetWorld()
    if not same(world, pc:GetWorld()) then return nil end
    if requireViewport then
        -- UEHelpers can still find the outgoing controller while both worlds exist.
        local viewport = helpers.GetGameViewportClient()
        local gameplay = helpers.GetGameplayStatics()
        if not valid(viewport) or not valid(gameplay) then return nil end
        if not same(gameplay:GetPlayerController(viewport, 0), pc) then return nil end
    end
    -- Addresses are reused after a load, so the object's own name is part of the identity. A
    -- different pawn is a new session: the old values died with the old pawn and are forgotten,
    -- never written anywhere.
    local key = ("%x|%x|%x|%s"):format(pawn:GetAddress(), pc:GetAddress(), world:GetAddress(), pawn:GetFullName())
    if not session or session.key ~= key or not valid(session.pawn) then
        session = {pawn = pawn, key = key, base = {}, wrote = {}}
        if carry then recoverJump() end
    end
    return pawn
end

-- A reflected call that throws (a build without one of these functions) means no Skif, never an
-- error in the menu's render.
local function skif(requireViewport)
    local called, pawn = pcall(identify, requireViewport)
    return called and pawn or nil
end

-- The restore worker only runs when the setters' target is the active viewport's local Skif.
function player.available() return skif(true) ~= nil end

-- On a session transition, forget the old session without writing to a pawn.
function player.invalidate()
    ground = {count = 0}
    session = nil
    carry = nil
end

local function control(id)
    for _, c in ipairs(CONTROLS) do
        if c.id == id then return ALLOW[id] and c or nil end
    end
end

-- True when the control's value is the game's to keep, not mid-rewrite by the game itself.
local function settled(c, pawn)
    return not c.settled or c.settled(pawn, session.key)
end

-- What the last snapshot showed, so observe() can tell the menu when the game has moved on.
local shown = {} -- {key = session, values = {id = value}, t = game time of the last comparison}
local DRIFT_PERIOD = 0.25 -- seconds of game time between comparisons

local function close(a, b)
    return math.abs(a - b) <= 1e-3 * math.max(1, math.abs(b))
end

local function write(c, pawn, value)
    if not pcall(c.write, pawn, value) then return false end
    local seen = number(c.read, pawn)
    return seen ~= nil and close(seen, value)
end

-- Rows for the menu: {id, group, label, description, kind, min, max, step, value, default, ready,
-- status}. A slider with ready == false refuses set and reset for now; status says why.
-- While this module does not own a slider (never written, or replaced elsewhere since) its default
-- is simply the live value, so gear or another mod changing it is followed, not frozen.
function player.snapshot()
    local rows = {}
    local pawn = skif()
    shown = {values = {}}
    if not pawn then return rows end
    shown.key = session.key
    for _, c in ipairs(CONTROLS) do
        local value = ALLOW[c.id] and number(c.read, pawn)
        if value then
            local row = {id = c.id, group = c.group, label = c.label, description = c.description, kind = c.kind}
            if c.kind == "slider" then
                -- A value that no longer matches our last write was replaced by the game or another
                -- mod: it is theirs, so ownership ends here and the live value is the baseline.
                -- An unsettled value is the game's own mid-jump rewrite: no verdict on ownership yet.
                row.ready = settled(c, pawn)
                if not row.ready then row.status = c.wait end
                local ours = session.wrote[c.id]
                if row.ready and ours ~= nil and not close(value, ours) then
                    session.wrote[c.id], session.base[c.id], ours = nil, nil, nil
                end
                local base = ours ~= nil and session.base[c.id] or value
                row.min, row.max = c.range(base)
                row.step, row.value, row.default = c.step, value, base
                if row.ready then shown.values[c.id] = value end -- an unsettled value is expected to move
            end
            rows[#rows + 1] = row
        end
    end
    return rows
end

function player.set(id, value)
    local c = control(id)
    if not c or c.kind ~= "slider" then return false, "unknown setting: " .. tostring(id) end
    if type(value) ~= "number" or value ~= value then return false, "not a number" end
    local pawn = skif()
    if not pawn then return false, "Skif is unavailable." end
    if not settled(c, pawn) then return false, c.wait end
    local before = number(c.read, pawn)
    if not before then return false, "the game did not report this value" end
    -- The baseline is what the game held just before our first write. A value that no longer
    -- matches our last write was changed elsewhere, and becomes the new baseline.
    local ours = session.wrote[id]
    if ours == nil or not close(before, ours) then session.base[id], session.wrote[id] = before, nil end
    local low, high = c.range(session.base[id])
    if value < low or value > high then return false, "out of range" end
    if write(c, pawn, value) then
        session.wrote[id] = value
        if id == "jump_height" and hotReload and not session.birth then session.birth = birthTime(pawn) end
        return true, "applied", close(value, session.base[id])
    end
    -- The game refused or changed the value: put back what was there, and say which happened.
    if write(c, pawn, before) then
        session.wrote[id] = ours ~= nil and close(before, ours) and ours or nil
        return false, "the game did not take the change"
    end
    session.wrote[id] = number(c.read, pawn) or value -- unknown state: keep it owed to reset()
    return false, "the game did not take the change and the previous value could not be confirmed"
end

function player.act(id)
    local c = control(id)
    if not c or c.kind ~= "action" then return false, "unknown action: " .. tostring(id) end
    local pawn = skif()
    if not pawn then return false, "Skif is unavailable." end
    if not number(c.read, pawn) then return false, "the game did not report this value" end
    if not pcall(c.run, pawn) then return false, "the game call failed" end
    local called, done = pcall(c.done, pawn)
    if called and done then return true, "applied" end
    return false, "the game did not take the change"
end

-- Restores one slider this module owns. Returns "restored", "nothing" (not owned), "theirs"
-- (changed elsewhere since our write, so ownership is released and it is left alone) or "failed".
local function restore(c, pawn)
    local ours, base = session.wrote[c.id], session.base[c.id]
    if ours == nil then return "nothing" end
    if not settled(c, pawn) then return "waiting" end -- still owed; nothing is written or released
    local now = number(c.read, pawn)
    if now and not close(now, ours) then
        session.wrote[c.id], session.base[c.id] = nil, nil
        return "theirs"
    end
    if not now or not write(c, pawn, base) then return "failed" end
    session.wrote[c.id], session.base[c.id] = nil, nil
    return "restored"
end

-- Puts back every slider this module changed. A value the game or another mod has changed since
-- our write is theirs now and is left alone. Returns ok and the ids that could not be restored.
function player.reset()
    local failed = {}
    local pawn = skif()
    if not pawn then session = nil return true, failed end
    for _, c in ipairs(CONTROLS) do
        local outcome = c.kind == "slider" and restore(c, pawn)
        if outcome == "failed" or outcome == "waiting" then failed[#failed + 1] = c.id end
    end
    return #failed == 0, failed
end

-- Call on every menu poll tick while the menu is visible (game thread). It samples the game so a
-- control that needs a settled value is ready without extra clicks. Returns true when some row's
-- `ready` changed, or when a slider value shown by the last snapshot no longer matches the game
-- (checked a few times a second of game time): either is the moment to render again.
function player.observe()
    local pawn = skif()
    if not pawn then return false end
    local changed = false
    for _, c in ipairs(CONTROLS) do
        if c.settled and ALLOW[c.id] then
            local before = ground.key == session.key and ground.count >= SETTLED
            if c.settled(pawn, session.key) ~= before then changed = true end
        end
    end
    -- A displayed slider value the game or another mod has since replaced. Read-only: nothing is
    -- written here, and the next snapshot applies the ownership rule to it.
    local t = number(function() return pawn:GetGameTimeSinceCreation() end)
    if shown.key == session.key and t and (not shown.t or t < shown.t or t - shown.t >= DRIFT_PERIOD) then
        shown.t = t
        for _, c in ipairs(CONTROLS) do
            local was = shown.values[c.id]
            if was ~= nil then
                local now = number(c.read, pawn)
                if now == nil or not close(now, was) then
                    shown.values[c.id] = nil -- report once; the redraw's snapshot records the new value
                    changed = true
                end
            end
        end
    end
    return changed
end

-- The same for one slider. Returns ok, reason; ok is true whenever nothing of ours is left on it.
function player.resetOne(id)
    local c = control(id)
    if not c or c.kind ~= "slider" then return false, "unknown setting: " .. tostring(id) end
    local pawn = skif()
    if not pawn then return false, "Skif is unavailable." end
    local outcome = restore(c, pawn)
    if outcome == "waiting" then return false, c.wait end
    if outcome == "failed" then return false, "the game did not take the restore" end
    return true, ({restored = "restored", nothing = "nothing to restore", theirs = "changed elsewhere; left as is"})[outcome]
end

return player
