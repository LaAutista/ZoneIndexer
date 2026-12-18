package.path = "runtime/?.lua;" .. package.path
local Browser = require("browser")
local rows = {
    {sid="AA",name="Same",category="Weapons",kind="weapon",pickupSwitch="/Game/Audio/Rifle.Rifle"},
    {sid="AB",name="Same",category="Weapons",kind="weapon"},
    {sid="optic",name="Zoom",category="Attachments",kind="weapon_attachment",subtype="Scope"},
    {sid="muzzle",name="Quiet",category="Attachments",kind="weapon_attachment",subtype="Silencer"},
    {sid="pocket",name="Pouch",category="Attachments",kind="attachment"},
}
local catalog = {list=function() return rows end, fits=function(w,a)
    return (w=="AA" and a=="optic") or (w=="AB" and a=="muzzle")
end}
local calls = {}
local inv = {spawn=function(...) calls[#calls+1] = {...}; return true end}
local switches = {}
local cheats = {get=function(id) return switches[id] end, set=function(id,on) switches[id]=on; return true end}
local player = {snapshot=function() return {{id="test"}} end,
    set=function(id,value) assert(id=="test" and value==3.5); return true end,
    resetOne=function(id) assert(id=="test"); return false,"Cannot restore" end,
    act=function() return false,"No player" end}
local weaponReads,weaponWrites=0,{}
local weaponRows={{id="reload_speed",kind="slider",unit="×"}}
local deps={
    weaponControls=function() weaponReads=weaponReads+1; return weaponRows end,
    weapon_set=function(id,v) weaponWrites[#weaponWrites+1]={id,v}; return true end,
    weapon_reset=function(id) weaponWrites[#weaponWrites+1]={id}; return false,"Weapon baseline unavailable." end,
}
local b = Browser.new(catalog, inv, cheats, player, deps)
assert(#b.items == 5)
b:act("category","Weapons")
b:act("query","a")
assert(#b.items==2)
b:act("mode","exact")
assert(#b.items==0 and not b.selected)
b:act("query","aa")
assert(#b.items==1 and b.selected.sid=="AA")
b:act("quantity",5)
b:act("quantity",0)
b:act("condition",65)
b:act("spawn")
assert(#calls==1 and table.concat(calls[1],",")=="AA,5,65,/Game/Audio/Rifle.Rifle")
assert(b:snapshot().quantity==1)
b:act("attachments")
assert(b.onlyFits and b.weapon.sid=="AA" and #b.items==1 and b.selected.sid=="optic")
b:act("weapon","AB")
assert(#b.items==1 and b.selected.sid=="muzzle")
b:act("onlyFits",false)
assert(#b.items==2)
b:act("filter","all")
assert(#b.items==3)
assert(table.concat(b:snapshot().attachmentTypes,"|")=="All types|Optics|Other attachments|Stocks|Suppressors")
b:act("attachmentType","Optics"); assert(#b.items==1 and b.selected.sid=="optic")
b:act("back"); assert(b.selected.sid=="AA")
b:act("category","Attachments"); assert(b:snapshot().attachmentType=="Optics" and b.selected.sid=="optic")
b:act("attachmentType","Suppressors"); assert(b.selected.sid=="muzzle")
b:act("onlyFits",true); assert(not b.selected)
b:act("weapon","AB"); assert(b.selected.sid=="muzzle")
b:act("attachmentType","Stocks"); assert(not b.selected)
b:act("spawn"); assert(#calls==1)
b:act("attachmentType","Scope"); assert(b:snapshot().attachmentType=="Stocks")
b:act("back"); b:act("attachments")
assert(b:snapshot().attachmentType=="All types" and b.selected.sid=="optic")
b:act("query",".*")
assert(#b.items==0) -- literal text
b:act("select","AA")
b:act("spawn")
assert(#calls==1)
b:act("back")
assert(b.selected.sid=="AA" and b:snapshot().quantity==1 and b:snapshot().query=="aa")
b:act("tab","tuning")
assert(b.page=="tuning" and b:snapshot().playerControls[1].id=="test")
assert(table.concat(b:snapshot().tuningSections,"|")=="Overview|Cheats|Player|Combat|Weapons & Ballistics|NPCs|Mutants|Economy|Inventory|World|Input & Keybindings")
b:act("player_set",{id="test",value=3.5})
b:act("player_reset","test"); assert(b.error=="Cannot restore")
b:act("player_action","other"); assert(b.error=="No player")
b:act("weapon_set",{id="reload_speed",value=1.5})
assert(weaponReads==0 and #weaponWrites==0 and #b:snapshot().weaponControls==0)
b:act("tuning_section","Weapons & Ballistics")
assert(b:snapshot().weaponControls==weaponRows and weaponReads==1)
b:act("player_action","other"); assert(b.error==nil)
b:act("weapon_set",{id="reload_speed",value=1.5})
assert(weaponWrites[1][1]=="reload_speed" and weaponWrites[1][2]==1.5)
b:act("weapon_reset","reload_speed"); assert(#weaponWrites==2 and b.error=="Weapon baseline unavailable.")
weaponRows={}
assert(#b:snapshot().weaponControls==0)
b:act("spawn"); assert(#calls==1)
local weatherCalls={}
deps.weather_force=function(preset) weatherCalls[#weatherCalls+1]=preset; return true end
deps.weather_lock=function(lock) weatherCalls[#weatherCalls+1]=lock; return true end
b:act("tuning_section","World")
b:act("weather_force","clear")
assert(weatherCalls[1]=="clear" and b:snapshot().notice=="Requested weather: Clear.")
b:act("weather_lock",true); b:act("weather_lock",false)
assert(weatherCalls[2]==true and weatherCalls[3]==false and b:snapshot().notice=="Requested dynamic weather.")
local timeCalls={}
deps.time_set=function(hour) timeCalls[#timeCalls+1]=hour; return true end
assert(#b:snapshot().timePresets==8)
b:act("time_set",6)
assert(timeCalls[1]==6 and b:snapshot().notice=="Requested time of day: 06:00.")
deps.weather_force=function() return false,"Native weather unavailable." end
b:act("weather_force","rain")
assert(b:snapshot().error=="Native weather unavailable." and not b:snapshot().notice)
b:act("tuning_section","Inventory"); assert(#b:snapshot().playerControls==0)
b:act("player_action","other"); assert(b.error==nil)
b:act("tuning_section","Diagnostics"); assert(b.tuningSection=="Inventory")
b:act("tuning_section","Cheats")
local priorReads=weaponReads
assert(#b:snapshot().weaponControls==0 and weaponReads==priorReads)
b:act("weapon_reset","reload_speed"); assert(#weaponWrites==2)
assert(#b:snapshot().cheats==7)
b:act("cheat","no_thirst")
assert(switches.no_thirst and not switches.no_hunger)
b:act("spawn")
assert(#calls==1)
b:act("cheat","no_thirst")
assert(not switches.no_thirst)
b:act("tab","browse")
inv.spawn=function() return false,"partial",2 end
b:act("quantity",5)
b:act("spawn"); assert(b:snapshot().error=="Added 2 of 5.")
assert(b:snapshot().quantity==1)
-- Results are filtered before spawning and may span multiple pages.
local bulkRows = {{sid="Host",name="Host",category="Weapons",kind="weapon"}}
for index=1,40 do
    bulkRows[#bulkRows+1] = {sid="Fit"..index,name=("Filter %02d"):format(index),category="Attachments",
        kind="weapon_attachment",subtype=index==39 and "Silencer" or "Scope",pickupSwitch="/Audio"}
end
bulkRows[#bulkRows+1] = {sid="fit04x",name="Unfitting scope",category="Attachments",kind="weapon_attachment",subtype="Scope"}
bulkRows[#bulkRows+1] = {sid="fIt4",name="Second alias",searchAlias="filter",category="Attachments",subtype="Scope"}
local bulkCalls, batchStarts={}, 0
local function bulkSpawn(sid,quantity,condition,switch,silent)
    bulkCalls[#bulkCalls+1]={sid,quantity,condition,switch,silent}
    if sid=="Fit2" then return false,"Full",0 end
    if sid=="Fit3" then return false,"Partial",2 end
    if sid=="Fit4" then return false,"No readback" end
    return true,nil,quantity
end
local bulk=Browser.new({list=function() return bulkRows end, fits=function(w,sid)
    return w=="Host" and sid:lower()~="fit04x"
end}, {batchSpawner=function() batchStarts=batchStarts+1; return bulkSpawn end}, cheats)
bulk:act("spawn_fitting"); assert(#bulkCalls==0 and not bulk:snapshot().spawnFitting)
bulk:act("category","Weapons"); bulk:act("attachments"); bulk:act("filter","all")
bulk:act("attachmentType","Optics"); bulk:act("query","filter")
assert(bulk:snapshot().spawnFitting and bulk:snapshot().quantity==1)
bulk:act("quantity",100); bulk:act("spawn_fitting")
assert(batchStarts==1 and #bulkCalls==39 and bulkCalls[1][1]=="Fit1" and bulkCalls[#bulkCalls][1]=="Fit40")
for i,grant in ipairs(bulkCalls) do
    assert(grant[1]~="Fit39" and grant[1]~="fIt4" and grant[1]~="fit04x")
    assert(grant[2]==100 and grant[3]==100 and grant[4]=="/Audio" and grant[5]==(i>1))
end
assert(bulk:snapshot().notice=="36 SIDs spawned, 1 refused. 1 partial. 1 unverified.")
assert(bulk:snapshot().quantity==100)
bulk:act("onlyFits",false); bulk:act("spawn_fitting")
assert(#bulkCalls==39 and not bulk:snapshot().spawnFitting)

-- A mod choice narrows only modded items. Edition filters and verified fits still intersect.
local sourced={
    {sid="base",name="Base",family="Base Game",origin="Base Game",category="Weapons",kind="weapon"},
    {sid="pre",name="Preorder",family="Preorder",origin="Base Game",category="Weapons",kind="weapon"},
    {sid="deluxe",name="Deluxe",family="Deluxe",origin="Base Game",category="Equipment"},
    {sid="ultimate",name="Ultimate",family="Ultimate",origin="Base Game",category="Equipment"},
    {sid="dlc",name="Hope",family="Cost of Hope",origin="DLC1",category="Equipment"},
    {sid="red",name="Red",family="Modded items",origin="Mod R",category="Attachments",kind="weapon_attachment",subtype="Stock"},
    {sid="blue",name="Blue",family="Modded items",origin="Mod B",category="Attachments",kind="weapon_attachment",subtype="FlashSuppressor"},
}
local f=Browser.new({list=function() return sourced end,fits=function(w,a) return w=="base" and a=="red" end},inv,cheats)
assert(#f.items==7 and table.concat(f:snapshot().modSources,"|")=="Mod B|Mod R")
f:act("modSource","Mod R"); assert(#f.items==6)
f:act("source","Preorder"); assert(#f.items==5)
f:act("select","base"); f:act("attachments"); assert(f.selected.sid=="red")
f:act("modSource","Mod B"); assert(not f.selected and #f.items==0)
local before=#calls
f:act("spawn"); assert(#calls==before)
f:act("onlyFits",false); assert(f.selected.sid=="blue")
f:act("source","Modded items"); assert(not f.selected)
f:act("modSource","Mod R"); assert(f:snapshot().modSource=="Mod B")
f:act("source","Modded items"); assert(f.selected.sid=="blue")
f:act("modSource",""); assert(#f.items==2)
f:act("attachmentType","Flash hiders"); assert(#f.items==1 and f.selected.sid=="blue")
f:act("attachmentType","Stocks"); assert(f.selected.sid=="red")
f:act("modSource","Mod B"); assert(not f.selected)
f:act("modSource",""); assert(f.selected.sid=="red")
f:act("mode","exact"); f:act("query","red"); assert(f.selected.sid=="red")
f:act("back"); assert(#f.items==5 and not f:snapshot().enabledFamilies.Preorder and f:snapshot().modSource=="Mod R")
for _,name in ipairs(f:snapshot().families) do
    if f.enabledFamilies[name] then f:act("source",name) end
end
assert(not f.selected and #f.items==0)
f:act("source","Ultimate"); f:act("mode","exact"); f:act("query","ultimate")
assert(f.selected.sid=="ultimate" and #f.items==1)
local mixed={
    {sid="x",name="A",category="Weapons",kind="weapon"},
    {sid="z",name="b",category="Weapons",kind="weapon",typeLabel="SMG"},
    {sid="y",name="B",category="Weapons",kind="weapon",typeLabel="SMG"},
    {sid="p",name="C",category="Weapons",kind="weapon",typeLabel="Pistol"},
    {sid="a",name="A",category="Artifacts",kind="item",typeLabel="Epic"},
    {sid="c",name="C",category="Artifacts",kind="item",typeLabel="Common"},
    {sid="r",name="B",category="Artifacts",kind="item",typeLabel="Rare"},
    {sid="u",name="Z",category="Artifacts",kind="item",typeLabel="Uncommon"},
}
local picker=Browser.new({list=function() return mixed end, fits=function() return false end}, inv, cheats)
local function sids()
    local out={}
    for _,row in ipairs(picker.items) do out[#out+1]=row.sid end
    return table.concat(out)
end
picker:act("sortType"); assert(sids()=="arcuxyzp") -- broad category, then name and SID
picker:act("category","Weapons")
assert(sids()=="pyzx" and picker:snapshot().sortDirection=="asc")
picker:act("sortType"); assert(sids()=="yzpx" and picker:snapshot().sortDirection=="desc")
picker:act("category","Artifacts"); assert(sids()=="aruc")
picker:act("sortType"); assert(sids()=="cura")
picker:act("quantity",999); picker:act("select","a"); picker:act("select","c")
assert(picker:snapshot().quantity==1)
picker:act("quantity",100); picker:act("query","B")
assert(picker.selected.sid=="r" and picker:snapshot().quantity==1)
print("browser_test: ok")


-- Opening fits for a mod weapon must include attachments from sources excluded during weapon search.
local mixedFits = {
    {sid="host",name="Host",family="Modded items",origin="Host Pack",category="Weapons",kind="weapon"},
    {sid="stockOptic",name="Base optic",family="Base Game",origin="Base Game",category="Attachments",kind="weapon_attachment",subtype="Scope"},
    {sid="modCan",name="Silencer",family="Modded items",origin="Accessory Pack",category="Attachments",kind="weapon_attachment",subtype="Silencer"},
}
local cross=Browser.new({list=function() return mixedFits end, fits=function(w,a)
    return w=="host" and (a=="stockOptic" or a=="modCan")
end},inv,cheats)
cross:act("source","Base Game"); cross:act("modSource","Host Pack")
cross:act("category","Weapons"); cross:act("query","host"); cross:act("attachments")
assert(#cross.items==2 and cross:snapshot().enabledFamilies["Base Game"] and cross:snapshot().modSource=="")
cross:act("source","Modded items"); assert(#cross.items==1 and cross.selected.sid=="stockOptic")
cross:act("back"); assert(cross.selected.sid=="host" and cross:snapshot().query=="host")
assert(not cross:snapshot().enabledFamilies["Base Game"] and cross:snapshot().modSource=="Host Pack")
cross:act("attachments"); assert(#cross.items==2)
