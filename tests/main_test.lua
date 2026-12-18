package.path = "runtime/?.lua;" .. package.path
local keys, pre, callback, snap, closed, opens = {}, nil, nil, nil, 0, 0
local pawn = {IsValid=function() return true end}
local pc = {Pawn=pawn, bShowMouseCursor=false, IsValid=function() return true end}
package.preload.UEHelpers = function() return {GetPlayerController=function() return pc end} end
package.preload.catalog = function() return {list=function() return {} end} end
package.preload.inventory = function() return {} end
package.preload.stash = function() return {install=function() end} end
local prefs = {}
package.preload.tuning_store = function() return {
    load=function() return {} end,
    save=function(values) prefs={}; for id,v in pairs(values) do prefs[id]=v end; return true end,
} end
package.preload.game_driver = function() return {} end
package.preload.cheats = function() return {bind=function() end, get=function() return false end} end
local playerReset=0
local weaponReset,weaponInvalidated,weaponWrites=0,0,{}
package.preload.weapons=function() return {
    snapshot=function() return {{id="ads_time",kind="slider"}} end,
    set=function(id,value) weaponWrites[id]=value; return true end,
    resetSetting=function(id) weaponWrites[id]=1; return true end,
    reset=function() weaponReset=weaponReset+1; return true,{} end,
    invalidate=function() weaponInvalidated=weaponInvalidated+1 end,
} end
local function observePlayer() return false end
package.preload.player = function() return {snapshot=function() return {} end, invalidate=function() end,
    observe=observePlayer, reset=function() playerReset=playerReset+1; return true,{} end} end
local nativeOK, resolved = false, nil
local viewFailure
package.preload.native = function() return {bind=function() end, open=function(_, cb) resolved=cb; if nativeOK=="pending" then return nil,"pending" end; return nativeOK, "unavailable" end} end
package.preload.view = function() return {
    open=function(s,d,observe)
        assert(observe==observePlayer)
        opens=opens+1
        snap, callback=s,d
        if viewFailure then return false, viewFailure end
        return true
    end,
    close=function() closed=closed+1 end, refresh=function() end,
} end
Key={Z=90,ESCAPE=27,TAB=9}
ModifierKey={SHIFT=16}
function RegisterKeyBind(key,mod,fn)
    if fn then assert(mod[1]==16 and key==90) else fn=mod end
    keys[key]=fn
end
function ExecuteInGameThread(fn) fn() end
function RegisterLoadMapPreHook(fn) pre=fn end
function LoopAsync() end -- restoring preferences is covered by tuning_test
require("main")
keys[Key.TAB](); keys[27](); assert(closed==0)
pc.bShowMouseCursor=true; keys[90](); assert(opens==0)
pc.bShowMouseCursor=false; keys[90](); assert(opens==1 and snap().page=="browse")
callback("quantity",999); assert(snap().quantity==999)
callback("tab","tuning"); assert(snap().page=="tuning" and snap().tuningSection=="Player")
callback("tuning_section","Weapons & Ballistics"); assert(snap().weaponControls[1].id=="ads_time")
callback("weapon_set",{id="ads_time",value=.5}); assert(weaponWrites.ads_time==.5 and prefs.ads_time==.5)
callback("weapon_reset","ads_time"); assert(weaponWrites.ads_time==1 and not next(prefs))
callback("tuning_section","Cheats"); assert(snap().page=="cheats")
callback("tab","stash"); assert(opens==2 and closed==1 and snap().error=="unavailable")
assert(snap().quantity==1)
callback("quantity",999)
keys[Key.TAB](); keys[27](); assert(closed==2)
keys[90](); assert(snap().page=="cheats" and not snap().error)
assert(snap().quantity==1)
nativeOK=true; callback("tab","technician"); keys[Key.TAB](); assert(closed==3)
pre(); keys[90](); assert(snap().page=="browse" and playerReset==1 and weaponReset==1 and weaponInvalidated==1)
keys[90](); assert(closed==4)
nativeOK="pending"
keys[90](); callback("tab","stash")
local prior = opens
keys[90](); assert(opens==prior)
resolved(false,"late failure"); assert(opens==prior+1 and snap().error=="late failure")
callback("tab","stash"); pre(); resolved(false,"old world"); assert(opens==prior+1)
keys[90](); assert(snap().error==nil)
callback("tab","stash"); resolved(false,"native closed",true); assert(opens==prior+2)
-- Exercise the registered chord. Its receipt precedes dispatch even when the game thread rejects it.
local schedule, output, events = ExecuteInGameThread, print, {}
print=function(message) events[#events+1]=message end
ExecuteInGameThread=function() events[#events+1]="queue"; error("scheduler unavailable") end
keys[Key.Z]()
assert(events[1]:find("Shift+Z received",1,true) and events[2]=="queue")
assert(events[3]:find("Could not queue menu input",1,true) and events[3]:find("scheduler unavailable",1,true))
ExecuteInGameThread=schedule
viewFailure="Menu failed while starting menu input polling: LoopAsync unavailable"
keys[Key.Z]()
assert(events[4]:find("Shift+Z received",1,true) and events[5]:find(viewFailure,1,true))
print=output
print("main_test: ok")
