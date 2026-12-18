package.path = "runtime/?.lua;" .. package.path
local function obj()
    local o = {valid=true, visible=true}
    function o:IsValid() return self.valid end
    function o:IsVisible() return self.visible end
    function o:GetAddress() return self end
    function o:GetWorld() return self.world end
    function o:GetOwningPlayer() return self.owner end
    function o:IsA() return false end
    function o:GetFullName() return self.path or error("Unexpected widget path read") end
    return o
end
local world, pc, pawn, page, menu, slot, other = obj(),obj(),obj(),obj(),obj(),obj(),obj()
local book, switcher, manager, pdaClass, pageClass = obj(),obj(),obj(),obj(),obj()
slot.path="UpgradeSlot /Game/Test.PDA.UpgradePage.Slot"
pc.Pawn = pawn
page.PDAPage, page.UpgradeMenu, page.visible = 19, menu, false
for _,o in ipairs({pawn,page,menu,slot,other}) do o.world, o.owner = world,pc end
menu.parent, slot.parent = page,menu
local activePage=page
book.Switcher=switcher
function book:IsA(class) return class==pdaClass end
function page:IsA(class) return class==pageClass end
function switcher:GetActiveWidget() return activePage end
local views={book}
manager.OpenViews={ForEach=function(_,fn)
    for i,view in ipairs(views) do fn(i,{get=function() return view end}) end
end}
package.preload.stash=function() return {activeUIManager=function() return manager end} end
local statics, controllerSearches = obj(), 0
function statics:GetPlayerController(w, index) assert(w == world and index == 0); return pc end
package.preload.UEHelpers = function()
    return {GetPlayerController=function() controllerSearches=controllerSearches+1; return pc end,
        GetGameplayStatics=function() return statics end}
end
local vp = require("viewport")
vp.onScreen = function(o, ancestor, ancestorShown)
    if o==menu and ancestor==page then return false end -- the 3D PDA re-parents the rendered menu
    while o do
        if not o.visible or not o.valid then return false end
        if o == ancestor then
            if ancestorShown then return true end
            ancestor = nil
        end
        if o == page then return ancestor == nil end
        o = o.parent
    end
    return false
end
local clicks, model, releases, serial = 0, 1, 0, 100
package.preload.technician_backend = function() return {
    available=function() return true end, canEdit=function() return true end, refresh=function() end,
    selection=function(m) assert(m==menu); return model end,
    clearClicks=function() releases=releases+1 end,
    clickKey=function(m,s)
        assert(m==menu)
        if s~=slot then return nil end
        return menu.bShowInfoOnClick and menu.CurrentSlot~=slot and -model or model,serial
    end,
    apply=function(m,s,p,key,weakSerial)
        assert(m==menu and s==slot and p==pawn)
        if key~=model or weakSerial~=serial then return false,"Selection changed." end
        clicks=clicks+1; return true
    end
} end
local phase, ticks, hooks, map = "later", {}, {}
local enumFinds, objectFinds = 0, 0
local enum = obj()
function enum:ForEachName(fn) fn({ToString=function() return "EPDAPageType::Upgrades" end}, 19) end
function StaticFindObject(path)
    objectFinds=objectFinds+1
    if path=="/Script/Stalker2.EPDAPageType" then enumFinds=enumFinds+1; return enum end
    if path=="/Script/Stalker2.PDAView" then return pdaClass end
    if path=="/Script/Stalker2.PDAPage" then return pageClass end
    assert(path:match("^/Script/UMG%."))
    return obj()
end
function FindAllOf(name) error("Unexpected global lookup: "..name) end
function RegisterHook(path,a,b) hooks[path] = {a,b} end
function RegisterLoadMapPreHook(f) map=f end
function LoopAsync(_,f) ticks[#ticks+1]=f end
function ExecuteInGameThread(f) f() end
local function fire(path,obj,...)
    local p = function(v) return {get=function() return v end} end
    local h = assert(hooks["/Script/"..path])
    h[1](p(obj),p("UpgradeA"),p(...)); h[2](p(obj),p("UpgradeA"),p(...))
end
local opens=0
function pawn:StartUsePDA(index)
    assert(index==19); opens=opens+1
    fire("Stalker2.PC:StartUsePDA",pawn)
    page.visible = phase=="now"
end
local function click(s) fire("Stalker2.UpgradeMenuWidget:OnUpgradeClick",menu,s) end
local function tick() for _,f in ipairs(ticks) do f() end end
local tech = require("technician")
local reports={}
local function report(...) reports[#reports+1]={...} end
page.visible=true; assert(tech.open(report)==false and opens==0)
page.visible=false
local ok,reason = tech.open(report)
assert(ok==nil and reason=="pending" and #reports==0)
local searchesAtOpen, objectFindsAtOpen=controllerSearches,objectFinds
page.visible=true; views={}; tick(); assert(#reports==0)
views={book}; activePage=other; tick(); assert(#reports==0)
activePage=page; tick(); assert(#reports==1 and reports[1][1])
for _=1,40 do tick() end
assert(controllerSearches==searchesAtOpen and objectFinds==objectFindsAtOpen)
menu.bShowInfoOnClick=true; click(slot); assert(clicks==0)
menu.CurrentSlot=slot; click(other); assert(clicks==0)
click(slot); assert(clicks==0); tick(); assert(clicks==1)
menu.bShowInfoOnClick=false
local outer=hooks["/Script/Stalker2.UpgradeSlot:OnUpgradeButtonClick"]
local pslot={get=function() return slot end}
-- One nested button delegate. An independent keyboard activation on the same node still counts.
outer[1](pslot); click(slot); outer[2](pslot); click(slot); assert(clicks==1); tick(); assert(clicks==3)
-- An outer event followed by its only, delayed inner delegate counts once.
outer[1](pslot); outer[2](pslot); click(slot); tick(); assert(clicks==4)
click(slot); model=2; tick(); assert(clicks==4)
click(slot); serial=101; tick(); assert(clicks==4)
click(slot); slot.path=slot.path.."Moved"; tick(); assert(clicks==4)
menu.visible=false; click(slot); tick(); menu.visible=true; tick(); assert(clicks==4)
click(slot); click(slot); tick(); assert(clicks==6)
-- Closing the screen discards queued work.
clicks=1
page.visible=false; click(slot); tick(); page.visible=true
click(slot); assert(clicks==1 and #reports==1 and releases==1)
page.visible=false; phase="now"; assert(tech.open(report)); click(slot); tick(); assert(clicks==2)
fire("Stalker2.PC:StartUsePDA",pawn); click(slot); assert(clicks==2)
page.visible=false; assert(tech.open(report)); fire("Stalker2.BookViewBase:ClickMenuButton",page); click(slot); assert(clicks==2)
page.visible=false; assert(tech.open(report)); map(); click(slot); assert(clicks==2)
page.visible=false; phase="later"; assert(tech.open(report)==nil); pc.Pawn = other; tick(); assert(reports[2][1]==false and reports[2][3]); pc.Pawn=pawn
assert(tech.open(report)==nil); for _=1,41 do tick() end; assert(#reports==3 and not reports[3][1])
assert(tech.open(report)==nil); page.visible=true; views={book,book}; tick(); assert(#reports==4 and reports[4][3])
assert(enumFinds==1 and objectFinds==objectFindsAtOpen)
print("technician_test: ok")
