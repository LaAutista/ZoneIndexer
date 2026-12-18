package.path = "runtime/?.lua;" .. package.path
local disk, writes, refuseSave = {}, 0, false
local function copy(values)
    local into = {}
    for key, value in pairs(values) do into[key] = value end
    return into
end
package.preload.tuning_store = function() return {
    load=function() return copy(disk) end,
    save=function(values)
        if refuseSave then return nil,"disk full" end
        disk,writes=copy(values),writes+1
        return true
    end,
} end

local available, ground, applied, history, callbacks, jobs = false, false, {}, {}, {}, {}
local function set(id, value)
    assert(available)
    applied[id] = value
    history[#history+1] = id
    return true
end
local base, oneShots, settledSamples = 500, 0, 3
local player = {
    available=function() return available end, snapshot=function() return {} end,
    set=function(id,value)
        assert(id=="jump_height")
        if not ground then settledSamples=0; return false,"Land and release Jump to edit." end
        settledSamples=settledSamples+1
        if settledSamples<3 then return false,"Land and release Jump to edit." end
        return set(id,value), "applied", value==base
    end,
    resetOne=function(id) return set(id,base) end,
    act=function() oneShots=oneShots+1; return true end,
}
local cheats = {set=set,get=function(id) return applied[id]==true end}
local weapons = {set=set,resetSetting=function(id) return set(id,1) end,snapshot=function() return {} end}
package.preload.player=function() return player end
package.preload.cheats=function() return cheats end
package.preload.weapons=function() return weapons end
function LoopAsync(_,fn) callbacks[#callbacks+1]=fn end
function ExecuteInGameThread(fn) jobs[#jobs+1]=fn end
local function tick(count)
    for i=1,count do
        for j=#callbacks,1,-1 do if callbacks[j]() then table.remove(callbacks,j) end end
        local queued=jobs; jobs={}
        for _,fn in ipairs(queued) do fn() end
    end
end
local function start()
    package.loaded.tuning=nil
    local tuning=require("tuning")
    local deps={remember=tuning.remember,pendingCheat=tuning.pendingCheat,weaponControls=weapons.snapshot,
        weapon_set=weapons.set,weapon_reset=weapons.resetSetting}
    tuning.resume()
    return tuning,require("browser").new({list=function() return {} end},{},cheats,player,deps)
end
local tuning,b=start()
assert(#callbacks==1 and writes==0)
-- A loaded save can carry god mode, so "off" is sent too, and once more after the save has settled.
tick(8); assert(applied.god_mode==nil)
available=true; tick(9); assert(applied.god_mode==false and #history==1)
applied.god_mode=true; tick(40); assert(applied.god_mode==false and #history==2 and #callbacks==0)
applied,history={},{}
available,ground=true,true
b:act("tab","tuning")
b:act("player_set",{id="jump_height",value=800})
b:act("player_action","full_heal")
assert(disk.jump_height==800 and writes==1 and oneShots==1)
b:act("tuning_section","Cheats")
local ids={"god_mode","noclip","no_recoil","no_spread","no_hunger","no_thirst","no_radiation"}
for _,id in ipairs(ids) do b:act("cheat",id); assert(disk[id]==true) end
local rates={ads_time=.5, holster_speed=1.25, equip_speed=1.5, reload_speed=2}
b:act("tuning_section","Weapons & Ballistics")
for id,v in pairs(rates) do b:act("weapon_set",{id=id,value=v}); assert(disk[id]==v) end

-- A fresh runtime loads preferences before any menu appears. A late job from the outgoing world does nothing.
available,ground,applied,history=false,false,{},{}
local edits=writes
tuning,b=start()
tick(8); assert(#history==0)
available=true
callbacks[#callbacks](); tuning.pause(); for _,fn in ipairs(jobs) do fn() end; jobs={}
assert(#history==0)
tuning.resume()
tick(1)
for _,id in ipairs(ids) do if id~="noclip" then assert(applied[id]) end end
assert(not applied.noclip and not applied.jump_height)
for id,v in pairs(rates) do assert(applied[id]==v) end
tick(19)
assert(not applied.noclip and not applied.jump_height)
ground=true
tick(24)
assert(applied.jump_height==800 and applied.noclip and writes==edits and oneShots==1)
tick(10); assert(#callbacks==0 and #history==13) -- twelve settings, god mode twice

-- An old saved choice may be cancelled before the new pawn receives it.
tuning.pause()
applied,ground,history={},false,{}
tuning.resume()
b:act("tab","tuning"); b:act("tuning_section","Cheats"); b:act("cheat","noclip")
assert(not disk.noclip)
b:act("tuning_section","Weapons & Ballistics"); b:act("weapon_reset","reload_speed")
assert(not disk.reload_speed)
ground,settledSamples=true,3
b:act("tuning_section","Player"); b:act("player_reset","jump_height")
assert(not disk.jump_height)
b:act("player_set",{id="jump_height",value=800}); b:act("player_set",{id="jump_height",value=base})
assert(not disk.jump_height)
tick(8)
assert(applied.noclip==false and applied.reload_speed==1 and applied.jump_height==base)
ground=false
b:act("player_set",{id="jump_height",value=740}); assert(b.error and not disk.jump_height)
tuning.pause(); applied={}; tuning,b=start(); tick(12)
assert(applied.noclip==nil and applied.reload_speed==nil and applied.jump_height==nil and oneShots==1)
for id,v in pairs(rates) do if id~="reload_speed" then assert(applied[id]==v) end end
refuseSave=true
b:act("tab","tuning"); b:act("tuning_section","Weapons & Ballistics")
b:act("weapon_set",{id="ads_time",value=2})
assert(applied.ads_time==2 and disk.ads_time==.5 and b.error:find("disk full",1,true))
print("tuning_test: ok")
