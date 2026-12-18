-- Run from the project directory with lua tests/view_test.lua.
package.path = "runtime/?.lua;" .. package.path
local layout=require("view_layout")
for _,spec in ipairs({{2560,1440,1}, {3840,2160,1.5}, {3440,1440,1}}) do
    local g=layout.viewport({X=spec[1],Y=spec[2]},spec[3])
    assert(g.x>=0 and g.y>=0)
    assert((2*g.x+g.width)*g.scale*spec[3] == spec[1])
    assert(math.abs((2*g.y+g.height)*g.scale*spec[3]-spec[2])<.01)
end
local start,stop=layout.rows(10,0,28*4,28)
assert(start==1 and stop==5)
start,stop=layout.rows(10,10000,28*4,28)
assert(start==7 and stop==10)
start,stop=layout.rows(0,1200,28*4,28)
assert(start==1 and stop==0)

local exposed,objects,assets={},{},{}
local width,height,dpi=2560,1440,1.5
local methods={}
function methods:IsValid() return not self.invalid end
function methods:SetText(t) self.text=t end
function methods:GetText() return self.text or "" end
function methods:SetHintText(t) self.hint=t end
function methods:SetToolTipText(t) self.tip=t end
function methods:SetIsChecked(b) self.checked=b end
function methods:IsChecked() return self.checked == true end
function methods:SetIsEnabled(value) self.enabled=value end
function methods:IsHovered() return false end
function methods:HasKeyboardFocus() return self.focus end
function methods:HasMouseCapture() return self.captured==true end
local focusAssignments=0
function methods:SetKeyboardFocus() self.focus=true; focusAssignments=focusAssignments+1 end
function methods:SetCursor(cursor) self.cursorType=cursor end
function methods:SetValue(n) self.value=n end
function methods:GetValue() return self.value end
function methods:SetScrollOffset(n) self.offset=n end
function methods:GetScrollOffset() return self.offset or 0 end
function methods:SetPosition(pt) self.pos=pt end
function methods:SetSize(sz) assert(sz.X>0 and sz.Y>0); self.size=sz end
function methods:SetSelectedOption(o) self.option=o end
function methods:GetSelectedOption() return self.option or "" end
function methods:ClearSelection() self.option="" end
function methods:RemoveFromParent()
    self.removed=true
    if self.child then self.child:RemoveFromParent() end
end
function methods:AddToViewport() self.inViewport=true end
function methods:IsInViewport() return self.inViewport and not self.removed end
function methods:GetViewportSize() return {X=width,Y=height} end
function methods:GetViewportScale() return dpi end
local previewSize={}
function methods:Blueprint_GetSizeX() return (previewSize[self.name] or {})[1] or 480 end
function methods:Blueprint_GetSizeY() return (previewSize[self.name] or {})[2] or 180 end
function methods:IsA(cls) return cls.name=="/Script/Engine.Texture2D" end
for method in ("SetBrushColor SetVisibility SetFont SetColorAndOpacity SetClipping SetJustification SetRenderOpacity SetBrushFromTexture SetZOrder SetAnimateWheelScrolling SetHeightOverride SetMinValue SetMaxValue SetStepSize SetSliderBarColor SetSliderHandleColor ClearOptions AddOption"):gmatch("%S+") do
    methods[method]=function() end
end
local function instance(name)
    local function member(obj,key)
        if key=="IsChecked" and name=="/Script/UMG.CheckBox" then
            obj.checkedLookups=(rawget(obj,"checkedLookups") or 0)+1
            return function(receiver)
                assert(receiver==obj,"checkbox getter called on a different instance")
                return methods.IsChecked(receiver)
            end
        end
        return methods[key]
    end
    local obj=setmetatable({name=name,WidgetStyle={},Font={}}, {__index=member})
    objects[#objects+1]=obj
    return obj
end
function methods:AddChildToCanvas(child)
    local slot=instance("slot")
    child.slot=slot
    return slot
end
function methods:AddChild(child)
    self.child=child
    child.parentPanel=self
    child.slot=instance("panel slot")
    return child.slot
end
function methods:SetHorizontalAlignment(alignment) self.horizontal=alignment end
function methods:SetVerticalAlignment(alignment) self.vertical=alignment end
function methods:SetPadding(padding) self.padding=padding end
function methods:SetStretch(mode) self.stretch=mode end
function methods:SetStretchDirection(direction) self.stretchDirection=direction end
local lastHost
function methods:Create(pc,class,own)
    assert(pc==own and class.name:match("W_Background_C$"))
    local host=instance("host")
    lastHost=host
    host.WidgetTree=instance("tree")
    return host
end
function methods:GetAsset(record)
    assert(record.PackageName and record.AssetName)
    if record.PackageName=="/Missing/Case" then return nil end
    return instance(record.PackageName.."."..record.AssetName)
end
local pc=instance("pc")
pc.bShowMouseCursor=false
pc.CurrentMouseCursor=0
local pda=instance("BP_PDA3D_C")
pda.PhP,pda.PhPF=0,0
local pointerLocation={X=900,Y=500}
-- Pointer position fixture. primary: a point, nil (no answer) or "throw". fallback: a point or nil (returns false).
local sample={primary=pointerLocation,fallback=pointerLocation}
local importFails=false
local scopeFails=false
function methods:GetProjectContentDirectory() return "../../../Stalker2/Content/" end
function methods:GetMousePositionOnViewport(controller)
    assert(controller==pc)
    if sample.primary=="throw" then error("viewport position unavailable") end
    return sample.primary and {X=sample.primary.X,Y=sample.primary.Y} or nil
end
function methods:GetMousePositionScaledByDPI(controller,x,y)
    assert(controller==pc)
    if not sample.fallback then return false end
    x.LocationX,y.LocationY=sample.fallback.X,sample.fallback.Y
    return true
end
function methods:ImportFileAsTexture2D(controller,path)
    assert(controller==pc)
    if path=="../../../Stalker2/Content/Slate/ZoneIndexer/AttachmentScope.png" then
        if scopeFails=="throw" then error("scope import failed") end
        if scopeFails then return nil end
        local scope=instance("AttachmentScope.png")
        scope.Blueprint_GetSizeX=function() return 256 end
        scope.Blueprint_GetSizeY=function() return 256 end
        return scope
    end
    assert(path=="../../../Stalker2/Content/Slate/DefaultCursour.png")
    if importFails=="throw" then error("import failed") end
    if importFails then return nil end
    local texture=instance("DefaultCursour.png")
    texture.Blueprint_GetSizeX=function() return 27 end
    texture.Blueprint_GetSizeY=function() return 40 end
    return texture
end
function methods:SetVisibility(mode) self.visibility=mode end
function methods:SetZOrder(z) self.z=z end
local openViews={}
local manager=instance("manager")
manager.OpenViews={ForEach=function(_,visit)
    for i,v in ipairs(openViews) do visit(i,{get=function() return v end}) end
end}
local world,oldWorld=instance("world"),instance("old world")
function world:GetAddress() return 1000 end
function oldWorld:GetAddress() return 2000 end
function pc:GetWorld() return world end
function methods:GetFullName() return self.name end
function methods:GetWorld() return self.world end
manager.world,pda.world=world,world
local otherPda,otherManager=instance("old pda"),instance("old ui manager")
otherPda.world,otherPda.PhPF,otherManager.world=oldWorld,1,oldWorld
local managers,pdas={otherManager,manager},{otherPda,pda}
local exactManager,managerMiss,managerScans=nil,nil,0
package.preload.stash=function() return {activeUIManager=function() return exactManager,managerMiss end} end
function FindAllOf(class)
    if class=="BP_PDA3D_C" then return pdas end
    assert(class=="UIManagerEx")
    managerScans=managerScans+1
    return managers
end
function methods:SetInputMode_UIOnlyEx(controller,focus,lock,flush)
    assert(controller==pc and focus.name=="/Script/UMG.CheckBox" and lock==0 and flush)
    self.inputMode="UI"
end
function methods:SetInputMode_GameOnly(controller,flush)
    assert(controller==pc and flush)
    self.inputMode="game"
end
function StaticFindObject(path)
    if path:match("^/Script/") then exposed[path]=exposed[path] or instance(path); return exposed[path] end
    return assets[path]
end
function StaticConstructObject(cls,outer)
    assert(outer.name=="tree")
    return instance(cls.name)
end
function LoadAsset() end
local tick
function FText(str) return str end
function FName(str) return str end
function ExecuteInGameThread(cb) cb() end
function LoopAsync(ms,cb) assert(ms==16); tick=cb end
package.preload.UEHelpers=function() return {GetPlayerController=function() return pc end} end
local function find(kind,field,expected)
    for _,o in ipairs(objects) do
        if o.slot and not o.removed and o.name=="/Script/UMG."..kind and o[field]==expected then return o end
    end
    error("Missing "..kind.." "..tostring(expected))
end

-- Widgets created since `mark` that make up the software pointer: hit-test-invisible, above everything.
local HIT_TEST_INVISIBLE=3
local function pointerParts(mark)
    local parts={}
    for i=mark+1,#objects do
        local o=objects[i]
        if o.slot and not o.removed and o.visibility==HIT_TEST_INVISIBLE and (o.slot.z or 0)>=2000 then parts[#parts+1]=o end
    end
    return parts
end
local function stockPointer(mark)
    for _,o in ipairs(pointerParts(mark)) do
        if o.name=="/Script/UMG.Image" and o.brush=="DefaultCursour.png" then return o end
    end
end
local function liveCombos(mark)
    local n=0
    for i=mark+1,#objects do
        local o=objects[i]
        if o.name=="/Script/UMG.ComboBoxString" and o.slot and not o.removed then n=n+1 end
    end
    return n
end

local view=require("view")
local items={}
for i=1,600 do
    items[i]={sid="Item"..i,name="Item "..i,category="Weapons",kind="weapon",origin="Base Game"}
end
items[1].icon="/Missing/Case.Case"
items[1].fallbackIcon="/Case/Real.Real"
items[2].icon="/Mod/Working.Working"
items[2].fallbackIcon=items[1].fallbackIcon
items[2].defaultMagazineIcon="/Mod/Mag.Mag"
function methods:SetBrushFromTexture(texture) self.brush=texture.name end
local cheats={}
for i,c in ipairs({"God Mode","Noclip","No Recoil","No Spread","No Hunger","No Thirst","No Radiation"}) do
    cheats[i]={label=c,id=i,enabled=false}
end
local st={page="browse",categories={"All Items","Weapons","Attachments"},category="All Items",
    selected=items[1],items=items,weapons=items,mode="contains",query="",quantity=1,condition=100,
    conditionAvailable=true,cheats=cheats, families={"Base Game","Preorder","Deluxe","Ultimate","Cost of Hope","Modded items"},
    enabledFamilies={},modSources={"Example A","Example B"},modSource="",sourceRevision=0,
    attachmentTypes={"All types","Optics","Suppressors","Magazines"},attachmentType="All types"}
for _,name in ipairs(st.families) do st.enabledFamilies[name]=true end
local actions={}
st.tuningSections={"Overview","Cheats","Player","Combat","Weapons & Ballistics","NPCs","Mutants","Economy","Inventory","World","Input & Keybindings"}
st.weatherPresets={{"clear","Clear"},{"cloudy","Cloudy"},{"fog","Fog"},{"rain","Rain"}}
st.timePresets={0,3,6,9,12,15,18,21}
st.playerControls={
    {id="max_health",label="Max Health",description="Maximum health points.",group="Vitality",kind="slider",min=1,max=200,step=1,value=100,default=100},
    {id="regen",label="Health Regen",description="Health restored per second.",group="Vitality",kind="slider",min=0,max=5,step=.1,value=1,default=1.35},
    {id="full_heal",label="Full Heal",description="Restore all health.",group="Recovery Actions",kind="action"},
    {id="jump_height",label="Jump Height",description="Take-off speed of a jump.",group="Movement",kind="slider",min=210,max=1260,step=10,value=420,default=420,ready=true}
}
st.weaponControls={
    {id="reload_speed",label="Reload Speed",description="Reload playback rate.",group="Handling",kind="slider",
        min=.5,max=2,step=.05,value=1,default=1,unit="×"},
    {id="ads_time",label="Aim Time",description="Time to aim.",group="Handling",kind="slider",
        min=.1,max=1,step=.01,value=.25,default=.25,unit="s"},
}
local deferReadback=false
local function dispatch(action,value)
    actions[#actions+1]={action,value}
    if action=="close" then view.close(); return
    elseif action=="tab" then st.tuningSection="Player"; st.page=value=="tuning" and "tuning" or "browse"
    elseif action=="tuning_section" then st.tuningSection=value; st.page=value=="Cheats" and "cheats" or "tuning"
    elseif action=="player_set" or action=="weapon_set" then
        local controls=action=="player_set" and st.playerControls or st.weaponControls
        for _,c in ipairs(controls) do if c.id==value.id then c.value=value.value end end
    elseif action=="player_reset" or action=="weapon_reset" then
        local controls=action=="player_reset" and st.playerControls or st.weaponControls
        for _,c in ipairs(controls) do if c.id==value then c.value=c.default end end
    elseif action=="attachments" then st.page="attachments"; st.category="Attachments"; st.weapon=items[1]; st.onlyFits=true
    elseif action=="sortType" then st.sortDirection=st.sortDirection=="asc" and "desc" or "asc"
    elseif action=="source" then
        st.enabledFamilies[value]=not st.enabledFamilies[value]
        st.sourceRevision=st.sourceRevision+1
    elseif action=="modSource" then st.modSource=value; st.sourceRevision=st.sourceRevision+1
    elseif action=="attachmentType" then
        local known=false
        for _,name in ipairs(st.attachmentTypes) do known=known or name==value end
        assert(known,"unknown attachment type "..tostring(value))
        st.attachmentType=value
    elseif action=="weapon" then st.weapon=items[assert(tonumber(value:match("%d+")))]
    elseif action=="cheat" then st.cheats[value].enabled=not st.cheats[value].enabled
    else st[action]=value end
    if not deferReadback then view.refresh() end
end
local mark=#objects
local observeCalls,snapshots,nextReady=0,0,nil
local function observe()
    observeCalls=observeCalls+1
    if nextReady=="error" then error("readiness probe failed") end
    if nextReady==nil then return false end
    local jump=st.playerControls[4]
    jump.ready,jump.status=nextReady,nextReady==false and "Land and release Jump to edit." or nil
    nextReady=nil
    return true
end
local ok,err=view.open(function() snapshots=snapshots+1; return st end,dispatch,observe)
assert(ok,err)
assert(pc.bShowMouseCursor and #objects<900)
assert(find("Image","brush",items[1].fallbackIcon))
local badge=find("Image","brush","AttachmentScope.png")
assert(badge.slot.size.X==badge.slot.size.Y)

-- Ordinary menu: the software pointer is there from the first frame, with no 3D PDA lift and no PDA at all.
assert(pda.PhPF==0 and pda.PhP==0)
-- Shown by open itself, before the first poll: an Image directly under the root at Z 2000.
local pointer=assert(stockPointer(mark),"stock software pointer missing")
assert(#pointerParts(mark)==1 and pointer.slot.z==2000)
-- The hardware cursor is switched off on the menu's own widgets; the controller's cursor type is not touched.
local root=lastHost.WidgetTree.RootWidget
assert(lastHost.cursorType==0 and root.cursorType==0 and pc.CurrentMouseCursor==0)
tick()
assert(pc.CurrentMouseCursor==0)
assert(pointer.slot.pos.X==900 and pointer.slot.pos.Y==500)
assert(pointer.slot.size.X==27/dpi and pointer.slot.size.Y==40/dpi)   -- retail art is 27x40 pixels
pointerLocation.X=790
tick()
assert(pointer.slot.pos.X==790)
-- It does not depend on the hardware cursor: the game hiding it changes nothing about the pointer.
pc.bShowMouseCursor,pc.CurrentMouseCursor=false,6
tick()
assert(pointer.visibility==HIT_TEST_INVISIBLE and not pointer.removed)
assert(pc.bShowMouseCursor and pc.CurrentMouseCursor==6)      -- input re-enabled, cursor type left alone
pc.CurrentMouseCursor=0
pda.PhPF=1; tick(); assert(pointer.visibility==HIT_TEST_INVISIBLE)
pda.PhPF=0; tick(); assert(pointer.visibility==HIT_TEST_INVISIBLE)
local savedPdas=pdas
pdas={}; tick(); assert(pointer.visibility==HIT_TEST_INVISIBLE and not pointer.removed)
pdas=savedPdas
st.selected=items[2]
view.refresh()
local savedWidth,savedHeight,savedDpi=width,height,dpi
for _,size in ipairs({{1280,720,1},{2560,1440,1.5},{3840,2160,2}}) do
    width,height,dpi=table.unpack(size)
    view.refresh()
    local body=find("Image","brush",items[2].icon)
    local magazine=find("Image","brush",items[2].defaultMagazineIcon)
    assert(magazine.slot.z>body.slot.z and magazine.visibility==HIT_TEST_INVISIBLE)
    assert(magazine.slot.pos.X==body.slot.pos.X and magazine.slot.pos.Y==body.slot.pos.Y)
    assert(magazine.slot.size.X==body.slot.size.X and magazine.slot.size.Y==body.slot.size.Y)
end
width,height,dpi=savedWidth,savedHeight,savedDpi
-- Watch the mounted pair independently as their native resources become ready.
previewSize[items[2].icon],previewSize[items[2].defaultMagazineIcon]={32,32},{32,32}
view.refresh()
local initialBody=find("Image","brush",items[2].icon)
assert(initialBody.slot.size.X==initialBody.slot.size.Y)
previewSize[items[2].icon]={648,258}
for _=1,15 do tick() end
assert(math.abs(initialBody.slot.size.X/initialBody.slot.size.Y-648/258)<.001)
assert(not pcall(find,"Image","brush",items[2].defaultMagazineIcon))
previewSize[items[2].defaultMagazineIcon]={648,258}
for _=1,15 do tick() end
assert(find("Image","brush",items[2].defaultMagazineIcon).slot.size.X==initialBody.slot.size.X)
previewSize={}
local loadedMagazine=items[2].defaultMagazineIcon
items[2].defaultMagazineIcon="/Missing/Case.Case"
view.refresh()
assert(find("Image","brush",items[2].icon) and not pcall(find,"Image","brush",loadedMagazine))
items[2].defaultMagazineIcon=loadedMagazine
view.refresh()
local displayedMagazine=find("Image","brush",loadedMagazine)
st.selected=items[1]
items[1].defaultMagazineIcon=loadedMagazine
view.refresh()
assert(displayedMagazine.removed and find("Image","brush",items[1].fallbackIcon))
assert(not pcall(find,"Image","brush",loadedMagazine))
items[1].defaultMagazineIcon=nil
local function click(caption)
    find("CheckBox","tip",caption).checked=true
    tick()
end
local sourceTitle=find("TextBlock","text","CATALOG SOURCES")
local categoryTitle=find("TextBlock","text","CATEGORIES")
-- Pickers always live on the menu's own canvas: no combo box popup exists at any point.
assert(liveCombos(mark)==0)
local sources=find("CheckBox","tip","Select All mod sources")
local modded=find("CheckBox","tip","Modded items")
-- The source checkbox, ordinary hit and Spawn latch keep their own bound getter through a rerender.
local spawnHit=find("CheckBox","tip","SPAWN TO INVENTORY")
tick(); view.refresh(); tick()
for _,box in ipairs({modded,sources,spawnHit}) do assert(box.checkedLookups==1) end
assert(sourceTitle.parentPanel.slot.pos.Y < sources.slot.pos.Y and sources.slot.pos.Y+sources.slot.size.Y<=categoryTitle.parentPanel.slot.pos.Y)
local function checkButtonAlignment(caption)
    local label=find("TextBlock","text",caption)
    local hit=find("CheckBox","tip",caption)
    local bounds=label.parentPanel.slot
    assert(label.slot.horizontal==2 and label.slot.vertical==2)
    assert(bounds.pos.Y==hit.slot.pos.Y and bounds.size.Y==hit.slot.size.Y)
    assert(math.abs(bounds.pos.X+bounds.size.X/2-hit.slot.pos.X-hit.slot.size.X/2)<.001)
end
checkButtonAlignment("Contains")
checkButtonAlignment("Exact SID")
checkButtonAlignment("SPAWN TO INVENTORY")
assert(find("EditableText","hint","1").Justification==1)
local title
for _,obj in ipairs(objects) do
    if obj.name=="/Script/UMG.ScaleBox" and obj.child and obj.child.child then title=obj; break end
end
assert(title and title.stretch==3 and title.stretchDirection==1)
assert(title.child.slot.horizontal==1 and title.child.slot.vertical==2)
local originalName=st.selected.name
st.selected.name="High-Capacity M10 Magazine"
view.refresh()
assert(title.child.child.text==st.selected.name)
assert(title.child.child.slot.padding.Top==title.child.child.slot.padding.Bottom)
st.selected.name=originalName
view.refresh()
assert(sourceTitle.slot.horizontal==1 and sourceTitle.slot.vertical==2)
assert(modded:IsChecked())
click("Select All mod sources")
click("Example B")
assert(st.modSource=="Example B" and not pcall(find,"CheckBox","tip","Example A"))   -- chosen, list closed
modded.checked=false; tick(); assert(not st.enabledFamilies["Modded items"])
modded.checked=true; tick(); assert(st.enabledFamilies["Modded items"] and find("CheckBox","tip","Select Example B"))
local input=find("EditableText","hint","Search name or SID…")
input:SetKeyboardFocus()
local lastFocus=focusAssignments
pc.bShowMouseCursor,pc.CurrentMouseCursor=false,0
input.text="Item 2"
tick()
assert(actions[#actions][1]=="query" and st.query=="Item 2")
assert(pc.bShowMouseCursor and pc.CurrentMouseCursor==0 and focusAssignments==lastFocus)
assert(input==find("EditableText","hint","Search name or SID…"))
click("SPAWN TO INVENTORY")
assert(actions[#actions][1]=="spawn")
local qty=find("EditableText","hint","1")
click("50"); assert(qty.text=="50" and actions[#actions][2]==50)
click("100"); assert(qty.text=="100" and actions[#actions][2]==100)
st.quantity=1; view.refresh()
click("Sort by category"); assert(st.sortDirection=="asc" and find("TextBlock","text","Category"))
click("Sort by category"); assert(st.sortDirection=="desc")
qty.text=""
qty.focus=true
local before=#actions
click("SPAWN TO INVENTORY")
assert(#actions==before and qty.text=="1")
local stale=find("CheckBox","tip","SEARCH")
stale.invalid=true
stale.IsChecked=function() error("polled a stale widget") end
tick()
assert(not lastHost.removed)
stale.invalid,stale.IsChecked=nil,nil
local originalPrint,hoverMessages=print,{}
print=function(message) hoverMessages[#hoverMessages+1]=message end
stale.IsHovered=function() error("detached Slate hover target") end
find("CheckBox","tip","TECHNICIAN").IsHovered=stale.IsHovered
tick()
tick()
print=originalPrint
assert(#hoverMessages==1 and hoverMessages[1]:find("Hover outline unavailable",1,true))
assert(not lastHost.removed)
click("›")
local scrolling=find("ScrollBox","removed",nil)
assert(scrolling.offset>0)
assert(not pcall(find,"CheckBox","tip","Item 1 · Item1 · Base Game"))
click("Browse Compatible Attachments  ›")
assert(st.page=="attachments")
st.spawnFitting=true
view.refresh()
local bulkTip="Spawn the set shown by the current filters, with this quantity per SID."
local bulkQty=find("EditableText","hint","1")
bulkQty.text=""; bulkQty.focus=true
local beforeBulk=#actions
click(bulkTip)
assert(#actions==beforeBulk and bulkQty.text=="1")
click(bulkTip)
assert(actions[#actions][1]=="spawn_fitting")
st.spawnFitting=false; view.refresh()
assert(not pcall(find,"CheckBox","tip",bulkTip))
assert(liveCombos(mark)==0)
click("Select Item 1  ·  Item1")
local pickerScroll
for _,obj in ipairs(objects) do
    if obj.name=="/Script/UMG.ScrollBox" and obj.slot and obj.slot.z==10 and not obj.removed then pickerScroll=obj end
end
assert(pickerScroll)
assert(find("CheckBox","tip","Item 1  ·  Item1"))
pickerScroll:SetScrollOffset(600*26*layout.viewport({X=width,Y=height},dpi).scale)
tick()
click("Item 600  ·  Item600")
assert(st.weapon==items[600] and pickerScroll.removed and pointer.visibility==HIT_TEST_INVISIBLE)
click("Select Item 600  ·  Item600")
assert(find("CheckBox","tip","Item 600  ·  Item600"))
find("CheckBox","tip",nil).checked=true      -- the dismiss layer
tick()
assert(not pcall(find,"CheckBox","tip","Item 600  ·  Item600"))
click("Select Example B")
click("All mod sources")
assert(st.modSource=="" and liveCombos(mark)==0)
-- Attachment subtype: its own same-canvas picker on the attachments page, with the pointer still on top.
assert(st.page=="attachments" and st.attachmentType=="All types")
click("Sort by type"); assert(st.sortDirection=="asc" and find("TextBlock","text","Type"))
click("Select All types")
assert(find("CheckBox","tip","Optics") and find("CheckBox","tip","Suppressors") and find("CheckBox","tip","Magazines"))
assert(pointer.visibility==HIT_TEST_INVISIBLE and not pointer.removed and pointer.slot.z==2000)
click("Suppressors")
assert(st.attachmentType=="Suppressors" and actions[#actions][1]=="attachmentType")
assert(not pcall(find,"CheckBox","tip","Optics"))                      -- list closed after choosing
assert(find("CheckBox","tip","Select Suppressors") and liveCombos(mark)==0)
click("Select Suppressors")
find("CheckBox","tip",nil).checked=true; tick()                       -- dismiss keeps the choice
assert(st.attachmentType=="Suppressors" and not pcall(find,"CheckBox","tip","Optics"))
click("Select Suppressors"); click("All types")
-- The shipped font has no "▾": no caption or tooltip may contain it (the chevron is drawn, not typed).
for i=mark+1,#objects do
    local o=objects[i]
    for _,field in ipairs({"text","tip","hint"}) do
        assert(type(o[field])~="string" or not o[field]:find("▾",1,true), "glyph outside the font in "..field)
    end
end
assert(st.attachmentType=="All types" and pointer.visibility==HIT_TEST_INVISIBLE)
click("TUNING")
assert(observeCalls==0)
assert(st.tuningSection=="Player" and not pcall(find,"TextBlock","text","CATALOG SOURCES"))
assert(find("TextBlock","text","Basic") and find("TextBlock","text","Advanced"))
assert(not pcall(find,"CheckBox","tip","Advanced"))
assert(find("Image","brush",layout.tuningIcons.Player) and find("Image","brush",layout.controlIcons.max_health))
local lastY=-1
for _,section in ipairs(st.tuningSections) do
    local nav=find("CheckBox","tip",section)
    assert(nav.slot.pos.Y>lastY)
    lastY=nav.slot.pos.Y
end
local jump=find("Slider","value",420)
local jumpEntry=find("EditableText","hint","Jump Height")
local jumpReset=find("CheckBox","tip","Restore Jump Height to its captured baseline (420)")
local oldActions,oldSnapshots=#actions,snapshots
jump.captured=true; jump.value=600; tick()
assert(jumpEntry.text=="600" and st.playerControls[4].value==420)
tick()
assert(observeCalls==2 and snapshots==oldSnapshots)
nextReady=false; tick()
assert(snapshots==oldSnapshots+1 and not jump.enabled and not jumpEntry.enabled and not jumpReset.enabled)
assert(find("TextBlock","text","Land and release Jump to edit.") and jumpEntry.text=="420")
jump.captured=false; jump.value=900; jumpEntry.text="700"; jumpReset.checked=true; tick()
assert(#actions==oldActions and snapshots==oldSnapshots+1)
nextReady=true; tick()
assert(jumpEntry.text=="420" and jump.value==420 and not jumpReset.checked and #actions==oldActions)
assert(jump.enabled and jumpEntry.enabled and jumpReset.enabled and snapshots==oldSnapshots+2)
assert(find("TextBlock","text","Take-off speed of a jump."))
jumpEntry.focus=true; jumpEntry.text="520"; tick()
nextReady=false; tick(); jumpEntry.focus=false; nextReady=true; tick()
assert(jumpEntry.text=="420" and #actions==oldActions)
nextReady="error"; tick(); nextReady=nil
assert(not lastHost.removed)
local hp=find("EditableText","hint","Max Health")
local regen=find("EditableText","hint","Health Regen")
assert(hp.slot.pos.Y==regen.slot.pos.Y and hp.slot.pos.X<regen.slot.pos.X)
regen.focus=true; regen.text="1."; tick()
assert(st.playerControls[2].value==1 and regen.text=="1.")
regen.text="1.75"; regen.focus=false; tick()
assert(st.playerControls[2].value==1.75 and regen.text=="1.75")
regen.text="6"; tick(); assert(st.playerControls[2].value==1.75 and regen.text=="1.75")
local slider=find("Slider","value",1.75)
local beforeDrag=#actions
slider.captured=true
slider.value=.34; tick()
assert(regen.text=="0.3" and st.playerControls[2].value==1.75)
view.refresh()
assert(regen.text=="0.3" and slider.value==.34)
slider.value=2.07; tick(); tick()
assert(#actions==beforeDrag and regen.text=="2.1")
slider.captured=false
deferReadback=true; tick(); tick()
assert(#actions==beforeDrag+1 and actions[#actions][1]=="player_set")
deferReadback=false; view.refresh()
assert(st.playerControls[2].value==2.1 and regen.text=="2.1")
-- A new backend value invalidates an ongoing preview. Completing that drag must
-- not overwrite the external edit, even if Slate delivers more movement first.
slider.captured=true; slider.value=.5; tick()
st.playerControls[2].value=2.25; view.refresh()
slider.value=.2; tick()
slider.captured=false; tick()
assert(#actions==beforeDrag+1 and slider.value==2.25 and regen.text=="2.25")
slider.value=2.36; tick() -- uncaptured controller/keyboard adjustment
assert(#actions==beforeDrag+2 and math.abs(st.playerControls[2].value-2.4)<1e-6)
click("Full Heal"); assert(actions[#actions][1]=="player_action" and actions[#actions][2]=="full_heal")
st.error="Skif's health could not be verified."
view.refresh()
assert(find("TextBlock","text",st.error))
st.error=nil
width,height,dpi=1280,720,1
view.refresh()
assert(hp.slot.pos.X==regen.slot.pos.X and hp.slot.pos.Y<regen.slot.pos.Y)
local baselineTip="Restore Health Regen to its captured baseline (1.35)"
local reset=find("CheckBox","tip",baselineTip)
assert(regen.slot.pos.X+regen.slot.size.X<=reset.slot.pos.X)
local playerScroll=find("ScrollBox","name","/Script/UMG.ScrollBox")
playerScroll:SetScrollOffset(24)
click(baselineTip)
assert(actions[#actions][1]=="player_reset" and actions[#actions][2]=="regen")
assert(st.playerControls[2].value==1.35 and regen.text=="1.35")
assert(playerScroll:GetScrollOffset()==24 and not playerScroll.removed)
st.playerControls[2].max=5.03
view.refresh()
slider.value=5.02999973; tick() -- float readback at the physical endpoint
assert(st.playerControls[2].value==5.03 and regen.text=="5.03")
slider.value=5.01; tick()
assert(st.playerControls[2].value==5 and slider.value==5)
local beforeSubstep=#actions
slider.value=5.01; tick()
assert(slider.value==5 and #actions==beforeSubstep)
width,height,dpi=3840,2160,2
view.refresh()
assert(hp.slot.pos.Y==regen.slot.pos.Y and hp.slot.pos.X<regen.slot.pos.X)
slider.captured=true; slider.value=.2; tick()
click("Combat")
local combatObservations=observeCalls
tick(); tick()
assert(observeCalls==combatObservations)
assert(st.playerControls[2].value==5)
assert(find("TextBlock","text","No controls available for this section.") and not pcall(find,"Slider","value",.2))
assert(playerScroll.removed and regen.removed and reset.removed)
local verified=st.playerControls
st.playerControls={}
click("Player")
assert(find("TextBlock","text","No controls available for this section.") and not pcall(find,"TextBlock","text","VITALITY"))
assert(find("TextBlock","text","Advanced") and find("TextBlock","text","Basic"))
st.playerControls=verified
click("Weapons & Ballistics")
assert(find("TextBlock","text","WEAPONS & BALLISTICS") and find("TextBlock","text","Basic") and find("TextBlock","text","HANDLING"))
assert(not pcall(find,"TextBlock","text","VITALITY") and not pcall(find,"TextBlock","text","Equip Speed"))
assert(find("TextBlock","text","s") and find("Image","brush",layout.controlIcons.reload_speed))
local reload=find("EditableText","hint","Reload Speed")
local aim=find("EditableText","hint","Aim Time")
assert(reload.slot.pos.X<aim.slot.pos.X and reload.slot.pos.Y==aim.slot.pos.Y)
width,height,dpi=1280,720,1
view.refresh()
assert(reload.slot.pos.X==aim.slot.pos.X and reload.slot.pos.Y<aim.slot.pos.Y)
local rate=find("Slider","value",1)
local priorCalls=#actions
rate.captured=true; rate.value=1.53; tick()
assert(#actions==priorCalls and reload.text=="1.55" and st.weaponControls[1].value==1)
rate.captured=false; tick()
assert(actions[#actions][1]=="weapon_set" and actions[#actions][2].id=="reload_speed")
assert(math.abs(st.weaponControls[1].value-1.55)<1e-6)
aim.focus=true; aim.text="0.33"; tick()
assert(st.weaponControls[2].value==.25)
aim.focus=false; tick(); assert(st.weaponControls[2].value==.33)
click("Restore Aim Time to 0.25 s")
assert(actions[#actions][1]=="weapon_reset" and actions[#actions][2]=="ads_time" and aim.text=="0.25")
st.weaponControls[1].ready=false
st.weaponControls[1].resetReady=true
st.weaponControls[1].status="Current step unknown. Reset to clear it."
view.refresh()
assert(not rate.enabled and not reload.enabled and find("TextBlock","text",st.weaponControls[1].status))
assert(find("CheckBox","tip","Restore Reload Speed to 1 ×").enabled)
local failedSweepActions=#actions
click("Restore Reload Speed to 1 ×")
assert(#actions==failedSweepActions+1 and actions[#actions][1]=="weapon_reset" and actions[#actions][2]=="reload_speed")
st.weaponControls={}; view.refresh()
assert(reload.removed and aim.removed and find("TextBlock","text","No controls available for this section."))
assert(not pcall(find,"TextBlock","text","HANDLING") and find("TextBlock","text","Basic"))
width,height,dpi=3840,2160,2
click("Cheats")
assert(st.page=="cheats")
click("No Recoil")
assert(st.cheats[3].enabled)
-- A DPI change resizes the pointer art and keeps it on the sampled point.
width,height,dpi=3840,2160,2
for _=1,16 do tick() end
assert(find("TextBlock","text","ZONE INDEXER").parentPanel.slot.pos.X>0)
click("World")
click("Clear"); assert(actions[#actions][1]=="weather_force" and actions[#actions][2]=="clear")
click("Hold weather"); assert(actions[#actions][1]=="weather_lock" and actions[#actions][2]==true)
click("Resume dynamic weather"); assert(actions[#actions][1]=="weather_lock" and actions[#actions][2]==false)
click("00:00"); assert(actions[#actions][1]=="time_set" and actions[#actions][2]==0)
click("21:00"); assert(actions[#actions][1]=="time_set" and actions[#actions][2]==21)
for _,size in ipairs({{1280,720,1},{2560,1440,1.5},{3840,2160,2}}) do
    width,height,dpi=table.unpack(size); view.refresh()
    local last,rail=find("CheckBox","tip","21:00").slot,find("CheckBox","tip","Input & Keybindings").slot
    assert(last.pos.Y+last.size.Y<=rail.pos.Y+rail.size.Y and last.pos.X>rail.pos.X+rail.size.X)
end
st.notice="Requested dynamic weather."; view.refresh()
assert(find("TextBlock","text",st.notice))
st.notice=nil
click("SEARCH")
checkButtonAlignment("Contains")
checkButtonAlignment("Exact SID")
pointer=assert(stockPointer(mark))
assert(pointer.slot.size.X==27/dpi and pointer.slot.size.Y==40/dpi)
assert(pointer.slot.pos.X==790 and pointer.slot.pos.Y==500)
view.close()
assert(not pc.bShowMouseCursor and exposed["/Script/UMG.Default__WidgetBlueprintLibrary"].inputMode=="game")
assert(pc.CurrentMouseCursor==0)
assert(tick()==true)
pc.bShowMouseCursor=true
assert(not view.open(function() return st end,dispatch) and pc.bShowMouseCursor)
pc.bShowMouseCursor=false
st.page="browse"
st.selected=items[350]
local after,why=view.open(function() return st end,dispatch)
assert(after,why)
assert(find("CheckBox","tip","Item 350 · Item350 · Base Game"))
local schedule, output, messages=ExecuteInGameThread,print,{}
ExecuteInGameThread=function() error("poll fixture offline") end
print=function(message) messages[#messages+1]=message end
tick()
tick()
assert(#messages==1 and messages[1]:find("Could not queue menu input polling",1,true))
local resumed=false
ExecuteInGameThread=function(fn) resumed=true; schedule(fn) end
print=output
tick()
assert(resumed)
-- A timer can fire during a long game-thread poll. Keep the submission occupied
-- until that poll completes, then accept the next timer normally.
local submissions=0
ExecuteInGameThread=function(fn) submissions=submissions+1; schedule(fn) end
pc.IsValid=function(self)
    self.IsValid=nil
    tick()
    return true
end
tick()
assert(submissions==1)
tick()
assert(submissions==2)
ExecuteInGameThread=schedule
view.close()
local native=instance("native")
function native:GetAddress() return 4321 end
native.ViewOpenSettings={bShouldEffectCursorOnShow=true}
local duplicateManager=instance("second same-world manager")
duplicateManager.world=world
managers[#managers+1]=duplicateManager
exactManager=manager
local beforeManagerScans=managerScans
assert(view.open(function() return st end,dispatch))
assert(managerScans==beforeManagerScans) -- Helper wins even with same-world duplicates.
openViews[1]=native
local library=exposed["/Script/UMG.Default__WidgetBlueprintLibrary"]
pc.CurrentMouseCursor=6
library.inputMode="native"
tick()
assert(lastHost.removed and pc.bShowMouseCursor and pc.CurrentMouseCursor==6 and library.inputMode=="native")
openViews[1]=nil
pc.bShowMouseCursor=false
assert(view.open(function() return st end,dispatch))
openViews[1]=native
library.inputMode="native"
view.close() -- The native page can open before the next queued poll runs.
assert(lastHost.removed and pc.bShowMouseCursor and library.inputMode=="native")
openViews[1]=nil
pc.bShowMouseCursor=false
exactManager=nil
local duplicatePda=instance("second same-world pda")
duplicatePda.world,duplicatePda.PhPF=world,1
pdas[#pdas+1]=duplicatePda
assert(view.open(function() return st end,dispatch))
openViews[1]=native
pda.PhPF=1
tick()
assert(not lastHost.removed) -- Both ambiguous lookups decline.
view.close()
openViews[1]=nil
pda.PhPF=0

-- Position sources. Primary is the viewport position; the DPI-scaled query is the fallback; a failed
-- sample keeps the last known point.
pointerLocation.X,pointerLocation.Y=900,500
mark=#objects
assert(view.open(function() return st end,dispatch))
tick()
pointer=assert(stockPointer(mark))
sample.primary,sample.fallback={X=640,Y=360},{X=1,Y=1}
tick(); assert(pointer.slot.pos.X==640 and pointer.slot.pos.Y==360)      -- primary wins when both answer
sample.primary,sample.fallback=nil,{X=333,Y=222}
tick(); assert(pointer.slot.pos.X==333 and pointer.slot.pos.Y==222)      -- fallback when primary has no answer
sample.primary="throw"
tick(); assert(pointer.slot.pos.X==333 and pointer.slot.pos.Y==222 and not lastHost.removed)
sample.fallback={X=444,Y=111}
tick(); assert(pointer.slot.pos.X==444 and pointer.slot.pos.Y==111)      -- fallback when primary fails outright
sample.primary,sample.fallback=nil,nil
for _=1,5 do tick() end
assert(pointer.slot.pos.X==444 and pointer.slot.pos.Y==111)              -- transient loss: sticky
assert(pointer.visibility==HIT_TEST_INVISIBLE and not lastHost.removed)
sample.primary={X=50,Y=60}
tick(); assert(pointer.slot.pos.X==50 and pointer.slot.pos.Y==60)        -- and it recovers
-- Near the viewport border: a normal read just inside is used, and readings outside the viewport (the
-- pointer leaving the window, or a garbage sample) leave it on the last in-bounds hot spot.
local vw,vh=width/dpi,height/dpi
sample.primary,sample.fallback={X=vw-1,Y=vh-1},nil
tick(); assert(pointer.slot.pos.X==vw-1 and pointer.slot.pos.Y==vh-1)
for _,outside in ipairs({{X=vw,Y=vh-1},{X=vw+40,Y=10},{X=-1,Y=5},{X=5,Y=-3},{X=5,Y=vh},{X=0/0,Y=5},{X="x",Y=5}}) do
    sample.primary,sample.fallback=outside,outside
    tick()
    assert(pointer.slot.pos.X==vw-1 and pointer.slot.pos.Y==vh-1 and not lastHost.removed)
end
sample.primary,sample.fallback={X=vw+40,Y=10},{X=0,Y=0}                  -- primary outside, fallback on the corner
tick(); assert(pointer.slot.pos.X==0 and pointer.slot.pos.Y==0)
sample.primary,sample.fallback={X=50,Y=60},nil
tick(); assert(pointer.slot.pos.X==50 and pointer.slot.pos.Y==60)
view.close()

-- Multiple opens: one pointer per open, never a leftover from the previous one, and a native handoff
-- (closing for the stash or technician) takes the pointer down with the menu.
sample.primary,sample.fallback=pointerLocation,pointerLocation
for round=1,3 do
    local host=lastHost
    mark=#objects
    assert(view.open(function() return st end,dispatch))
    tick()
    assert(lastHost~=host and #pointerParts(mark)==1 and stockPointer(mark), "open "..round)
    assert(liveCombos(mark)==0)
    view.close()
    assert(lastHost.removed and tick()==true)
    assert(not pc.bShowMouseCursor and exposed["/Script/UMG.Default__WidgetBlueprintLibrary"].inputMode=="game")
end
mark=#objects
assert(view.open(function() return st end,dispatch))
tick()
assert(stockPointer(mark))
actions={}
-- Earlier hosts' widgets are still in the fixture's object list, so take the newest matching control.
for i=#objects,mark+1,-1 do
    local o=objects[i]
    if o.name=="/Script/UMG.CheckBox" and o.slot and not o.removed and o.tip=="SKIF’S STASH" then o.checked=true; break end
end
tick()
assert(actions[#actions][1]=="tab" and actions[#actions][2]=="stash")
view.close()                                   -- what main does before a native handoff
assert(lastHost.removed and tick()==true)

-- Fresh module state: nothing was ever sampled. With no position at all the pointer starts at the centre.
local function freshView()
    package.loaded.view=nil
    view=require("view")
end
freshView()
sample.primary,sample.fallback=nil,nil
mark=#objects
assert(view.open(function() return st end,dispatch))
pointer=assert(stockPointer(mark))
assert(pointer.slot.pos.X==width/dpi/2 and pointer.slot.pos.Y==height/dpi/2)
tick()
assert(pointer.slot.pos.X==width/dpi/2 and pointer.slot.pos.Y==height/dpi/2)
view.close()

-- Stock art unavailable (missing file, or the import call failing): a private high-contrast arrow is
-- shown instead, still hit-test-invisible, still on the sampled point.
sample.primary,sample.fallback={X=300,Y=200},{X=300,Y=200}
for _,failure in ipairs({true,"throw"}) do
    freshView()
    importFails=failure
    mark=#objects
    local opened,why=view.open(function() return st end,dispatch)
    assert(opened,why)
    tick()
    assert(not stockPointer(mark))
    local parts=pointerParts(mark)
    assert(#parts==1 and parts[1].name=="/Script/UMG.CanvasPanel" and parts[1].slot.z==2000,"fallback pointer missing")
    assert(parts[1].slot.pos.X==300 and parts[1].slot.pos.Y==200,"fallback pointer is not on the sampled point")
    local strokes=0
    for i=mark+1,#objects do
        local o=objects[i]
        if o.name=="/Script/UMG.Border" and o.visibility==HIT_TEST_INVISIBLE then strokes=strokes+1 end
    end
    assert(strokes>=2,"the fallback arrow needs contrasting strokes")
    assert(lastHost.cursorType==0)
    sample.primary={X=310,Y=205}
    tick()
    assert(parts[1].slot.pos.X==310 and parts[1].slot.pos.Y==205 and not lastHost.removed)
    view.close()
    sample.primary={X=300,Y=200}
end
importFails=false

-- The attachment badge art failing to import must not take the menu or the pointer with it.
for _,failure in ipairs({true,"throw"}) do
    freshView()
    scopeFails=failure
    mark=#objects
    local opened,why=view.open(function() return st end,dispatch)
    assert(opened,why)
    tick()
    assert(stockPointer(mark) and not lastHost.removed)
    for i=mark+1,#objects do assert(objects[i].brush~="AttachmentScope.png") end
    view.close()
end
scopeFails=false
freshView()

LoopAsync=function() error("poll registration unavailable") end
local opened,detail=view.open(function() return st end,dispatch)
assert(not opened and detail:find("starting menu input polling",1,true) and detail:find("poll registration unavailable",1,true))
assert(not pc.bShowMouseCursor and exposed["/Script/UMG.Default__WidgetBlueprintLibrary"].inputMode=="game")
print("view: geometry, input, focus, teardown, always-on software pointer, canvas pickers, position fallbacks passed")
