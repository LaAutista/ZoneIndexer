package.path="runtime/?.lua;"..package.path
local vp=require("viewport")
local function widget()
    return {valid=true, enabled=true, IsValid=function(s) return s.valid end, GetAddress=function(s) return s end,
        IsVisible=function() return true end,
        GetIsEnabled=function(s) return s.enabled end, SetIsEnabled=function(s,v) s.enabled=v end}
end
vp.onScreen=function(w) return w and w.valid end
local function array(v) return {ForEach=function(_,f) for i,o in ipairs(v) do f(i,{get=function() return o end}) end end} end
function FText(t) return {ToString=function() return t end} end
local page,menu,section,slot,button,price,panel,canvas=widget(),widget(),widget(),widget(),widget(),widget(),widget(),widget()
page.UpgradeMenu=menu
local otherSection,otherSlot=widget(),widget()
otherSection.Slots=array({otherSlot})
menu.WidgetTree=widget(); menu.CanvasPanel=canvas; menu.SectionWidgetsArray=array({section,otherSection})
section.Slots=array({slot}); slot.UpgradeButton=button; slot.enabled=false; button.enabled=false
menu.PriceWidget=panel; panel.Price=price
local checked,otherChecked=0,0
function slot:GetIsEnabled() checked=checked+1; return self.enabled end
function otherSlot:GetIsEnabled() otherChecked=otherChecked+1; return self.enabled end
price.text=FText("600"); price.Font={Size=15}
function price:GetText() return self.text end
function price:SetText(s) self.text=s end
local finds=0
function StaticFindObject(p) finds=finds+1; local class=widget(); class.path=p; return class end
local control
function StaticConstructObject(class)
    local w=widget()
    if class.path:find("CheckBox") then
        w.WidgetStyle={}; w.SetContent=function() end
        w.SetIsChecked=function(s,v) s.checked=v end; w.IsChecked=function(s) return s.checked end
        w.GetParent=function(s) return s.parent end
        w.RemoveFromParent=function(s) s.removed=true end
        control=w
    else w.SetFont=function(_,font) assert(font==price.Font) end; w.SetText=function() end; w.SetColorAndOpacity=function() end end
    return w
end
function canvas:AddChildToCanvas(c)
    assert(c==control)
    c.parent=self
    return setmetatable({
        SetAnchors=function(_,anchors) assert(anchors.Minimum.Y<.1 and anchors.Maximum.Y==anchors.Minimum.Y) end,
        SetPosition=function(_,p) assert(p.X==0 and p.Y==0) end
    },{__index=function() return function() end end})
end
local world,pawn=widget(),widget();function pawn:GetWorld() return world end
local n,refresh=0,0
local uid=0x30000001
menu.ItemSID=setmetatable({}, {__index=function() error("This build exposes ItemSID as a struct") end})
local r={page=page,menu=menu,pawn=pawn,world=world, backend={repair=function(m) assert(m==menu); n=n+1; return true end,
    selection=function(m) assert(m==menu); return uid end,
    refresh=function(m) assert(m==menu and not button.enabled); button.enabled=true; refresh=refresh+1 end}}
local c=require("pda_controls")
r.repairReady=c.prepare()
c.update(r); assert(control and slot.enabled and button.enabled and price.text:ToString()=="0")
control.IsChecked=function() error("repair polling resolved IsChecked more than once") end
control.checked=true; c.update(r); c.update(r); assert(n==1 and refresh==0)
for _=1,9 do c.update(r) end
assert(checked==1, "steady menu repeatedly visited all upgrade slots")
c.update(r); assert(checked==2, "silent tree rebuild never revisited")
menu.LastActiveSection=section; slot.enabled=false; c.update(r); assert(checked==3 and slot.enabled)
assert(otherChecked==2, "switching sections walked inactive slots")
uid=0x30000002; slot.enabled=false; c.update(r); assert(checked==4 and slot.enabled)
local old=control
menu.CanvasPanel=widget()
menu.CanvasPanel.AddChildToCanvas=canvas.AddChildToCanvas
r.slotScanIn=0; c.update(r)
assert(old.removed and control~=old and finds==2, "rebuild should reuse the widget classes")
c.close(r); assert(control.removed and not slot.enabled and button.enabled and price.text:ToString()=="600" and refresh==1)
print("pda_controls_test: scoped repair, price and native refresh passed")
