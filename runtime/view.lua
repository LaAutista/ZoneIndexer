local layout = require("view_layout")
local columnValue = require("browser").columnValue
local helpers = require("UEHelpers")
local cookedAsset = require("cooked_asset")
local slateTexture = require("slate_texture")
local M = {}
local active
local CURSOR_NONE = 0 -- EMouseCursor::None on the private menu widgets only.

-- Values are sRGB, converted for Slate's linear-color properties.
local function color(rgb, alpha)
    local c = {}
    for i, key in ipairs({"R", "G", "B"}) do
        local v = tonumber(rgb:sub(i * 2 - 1, i * 2), 16) / 255
        c[key] = v <= .04045 and v / 12.92 or ((v + .055) / 1.055) ^ 2.4
    end
    c.A = alpha or 1
    return c
end
local palette = {
    shell = color("13140e", .98), panel = color("161710"), cell = color("202119"),
    field = color("10110d"), line = color("5d5640"), head = color("333124"),
    selected = color("5c421a"), amber = color("d79829"), ink = color("17130b"),
    text = color("e9e1ca"), muted = color("bbb29b"), red = color("edba87"),
}
local function valid(widget) return widget and widget:IsValid() end
local function uniqueInWorld(class,pc)
    if not FindAllOf then return nil end
    local world=pc:GetWorld()
    if not valid(world) then return nil end
    local match
    for _,candidate in ipairs(FindAllOf(class) or {}) do
        if valid(candidate) and not candidate:GetFullName():find("Default__",1,true) then
            local ownerWorld=candidate:GetWorld()
            if valid(ownerWorld) and ownerWorld:GetAddress()==world:GetAddress() then
                if match then return nil end
                match=candidate
            end
        end
    end
    return match
end
local function object(path)
    local obj = StaticFindObject(path)
    assert(valid(obj), path .. " unavailable")
    return obj
end
local function make(class, outer)
    local obj = StaticConstructObject(object("/Script/UMG." .. class), outer)
    assert(valid(obj), "Cannot create UMG " .. class)
    return obj
end
local function stringOf(text)
    return type(text) == "string" and text or text:ToString()
end
local function asset(v, path)
    if not path or path == "" then return nil end
    local value = v.assets[path]
    if value == false then return nil end
    if valid(value) then return value end
    local result
    if path:sub(1,7)=="/Slate/" then
        local loaded,texture=pcall(slateTexture,v.pc,path:sub(8))
        if loaded then result=texture end
    else
        result=cookedAsset(path,v.registry)
    end
    v.assets[path] = valid(result) and result or false
    return v.assets[path] or nil
end
local function vec(x,y) return {X=x,Y=y} end
local function slate(c) return {SpecifiedColor=c,ColorUseRule=0} end
local function widget(v, key, class, x,y,w,h, z, justification)
    local node = v.nodes[key]
    local parent = v.parent or v.root
    if not node then
        local obj = make(class, v.tree)
        -- EditableText reads justification when it constructs its native Slate field.
        if justification then obj.Justification=justification end
        if class=="CheckBox" or class=="EditableText" or class=="Slider" or class=="ScrollBox" then
            obj:SetCursor(CURSOR_NONE)
        end
        local slot = parent:AddChildToCanvas(obj)
        node = {obj=obj,slot=slot}
        -- UE4SS returns a UFunction bound to this checkbox. Resolve it once while
        -- building the node, then poll the same checkbox without another member lookup.
        if class=="CheckBox" then node.readChecked=obj.IsChecked end
        v.nodes[key] = node
        slot:SetZOrder(z or 0)
    end
    node.used = true
    local s = v.geo.scale
    local ox, oy = 0, 0
    if parent == v.root then ox, oy = v.geo.x, v.geo.y end
    local px,py,pw,ph = (ox+x)*s,(oy+y)*s,w*s,h*s
    if node.x ~= px or node.y ~= py or node.w ~= pw or node.h ~= ph then
        node.slot:SetPosition(vec(px,py))
        node.slot:SetSize(vec(pw,ph))
        node.x,node.y,node.w,node.h = px,py,pw,ph
    end
    return node
end
local function rect(v,key,x,y,w,h,c,z)
    local n = widget(v,key,"Border",x,y,w,h,z)
    if n.color ~= c then
        n.obj:SetBrushColor(c)
        n.obj:SetVisibility(3) -- HitTestInvisible
        n.color=c
    end
    return n
end
local function box(v,key,x,y,w,h,fill,edge)
    local pane = fill == palette.panel
    rect(v,key..".edge",x,y,w,h,edge or palette.line,pane and 0 or 1)
    rect(v,key..".fill",x+1,y+1,w-2,h-2,fill,pane and 0 or 2)
end
local function font(v,size,bold)
    return {FontObject=v.font, TypefaceFontName=FName(bold and "Bold" or "Regular"),
        Size=math.max(1,math.floor(size*v.geo.scale+.5))}
end
local function label(v,key,x,y,w,h,str,size,c,bold,center,fitWidth)
    -- Canvas slots position the control. Let Slate measure and align the font inside it.
    local n = widget(v,key,fitWidth and "ScaleBox" or "SizeBox",x,y,w,h,4)
    if not n.caption then
        n.obj:SetVisibility(3) -- HitTestInvisible, including the text
        n.obj:SetClipping(1) -- keep long names within their column
        local frame=n.obj
        if fitWidth then
            frame=make("SizeBox",v.tree)
            n.obj:SetStretch(3) -- ScaleToFitX
            n.obj:SetStretchDirection(1) -- DownOnly
            local fitSlot=n.obj:AddChild(frame)
            fitSlot:SetHorizontalAlignment(1)
            fitSlot:SetVerticalAlignment(2)
        end
        n.caption=make("TextBlock",v.tree)
        n.captionSlot=frame:AddChild(n.caption)
        n.captionSlot:SetVerticalAlignment(2) -- VAlign_Center
    end
    local horizontal=center and 2 or 1 -- HAlign_Center / HAlign_Left
    if n.horizontal ~= horizontal then
        n.captionSlot:SetHorizontalAlignment(horizontal)
        n.horizontal=horizontal
    end
    if n.text ~= str then n.caption:SetText(FText(str)); n.text=str end
    local targetSize = math.floor(size*v.geo.scale+.5)
    if n.size ~= targetSize or n.bold ~= bold then
        local f = font(v,size,bold)
        if not v.font then f.FontObject = n.caption.Font.FontObject end
        n.caption:SetFont(f)
        if v.font then
            -- Remove Oswald's extra line leading symmetrically so compact rows can center
            -- the line at its natural height. Both shipped faces use the same font metrics.
            local em=f.Size*96/72
            local trim=(1193+289-810)/2000*em -- ascent + descent - cap height, split per edge
            n.captionSlot:SetPadding({Left=0,Top=-trim,Right=0,Bottom=-trim})
        end
        n.size,n.bold = targetSize,bold
    end
    if n.color ~= c then n.caption:SetColorAndOpacity(slate(c)); n.color=c end
end
local function hit(v,key,x,y,w,h,action,value,hint)
    -- CheckBox latches a completed Slate activation until Lua consumes it. Short clicks
    -- and keyboard/gamepad activations survive a frame between game-thread callbacks.
    local n = widget(v,key..".hit","CheckBox",x,y,w,h,7)
    if not n.input then
        n.obj:SetRenderOpacity(.001)
        n.obj.WidgetStyle.CheckBoxType = 1 -- ToggleButton uses the whole allotted rectangle
        n.input="hit"
    end
    n.action,n.value=action,value
    if hint and n.hint ~= hint then n.obj:SetToolTipText(FText(hint)); n.hint=hint end
    return n
end
local function button(v,key,x,y,w,h,caption,action,value,selected,primary,hint)
    box(v,key,x,y,w,h,primary and palette.amber or selected and palette.selected or palette.cell,
        (primary or selected) and palette.amber or palette.line)
    label(v,key..".text",x+4,y,w-8,h,caption,14,
        primary and palette.ink or palette.text,primary,true)
    return hit(v,key,x,y,w,h,action,value,hint or caption)
end
local function picture(v,key,x,y,w,h,path,tint,base)
    local texture=asset(v,path)
    if not texture or not texture:IsA(v.textureClass) then return false end
    local iw,ih = texture:Blueprint_GetSizeX(),texture:Blueprint_GetSizeY()
    if key=="art" or key=="art.magazine" then
        -- A newly loaded Texture2D can initially report the square placeholder size.
        v.previewTextures[path]={texture=texture,width=iw,height=ih}
    end
    if iw <= 0 or ih <= 0 then return false end
    if base and (iw~=base.imageWidth or ih~=base.imageHeight) then return false end
    local s=math.min(w/iw,h/ih)
    local n=widget(v,key,"Image",x+(w-iw*s)/2,y+(h-ih*s)/2,iw*s,ih*s,base and 5 or 4)
    n.imageWidth,n.imageHeight=iw,ih
    if n.texture ~= path then
        n.obj:SetBrushFromTexture(texture,false)
        n.obj:SetVisibility(3)
        if tint then n.obj:SetColorAndOpacity(tint) end
        n.texture=path
    end
    return n
end
local function capsule(v,key,x,y,w,h,c,z)
    local r=h/2
    for i=0,5 do
        local dy=(i+.5)*h/6-r
        local inset=r-math.sqrt(r*r-dy*dy)
        rect(v,key..i,x+inset,y+i*h/6,w-2*inset,h/6,c,z)
    end
end
local function edit(v,key,x,y,w,h,actual,hint,action,center)
    box(v,key,x,y,w,h,palette.field)
    local n=widget(v,key..".edit","EditableText",x+7,y+1,w-14,h-2,6,center and 1)
    if not n.input then
        n.obj:SetHintText(FText(hint))
        n.obj.WidgetStyle.ColorAndOpacity = slate(palette.text)
        n.input,n.action="edit",action
    end
    local size = math.floor(15*v.geo.scale+.5)
    if size ~= n.size then n.obj:SetFont(font(v,15,false)); n.size=size end
    if n.last ~= actual then n.obj:SetText(FText(actual)); n.last=actual end
    return n
end
local function choiceAt(action,choices,index)
    if action=="attachmentType" then return choices[index],choices[index] end
    if action=="modSource" then
        if index==1 then return "", "All mod sources" end
        local name=choices[index-1]
        return name,name=="All mod sources" and name.." (mod)" or name
    end
    local record=choices[index]
    return record.sid,record.name==record.sid and record.sid or record.name.."  ·  "..record.sid
end
local function dropdown(v,action,choices,current,x,y,w,h)
    local count=#choices+(action=="modSource" and 1 or 0)
    local text,selection="Choose weapon",1
    for i=1,count do
        local id,display=choiceAt(action,choices,i)
        if id==current then text,selection=display,i; break end
    end
    if v.picker==action then
        v.pickerSpec={action=action,choices=choices,current=current,selection=selection,
            count=count,x=x,y=y+h+1,w=w}
    end
    local key=action..".picker"
    box(v,key,x,y,w,h,palette.cell)
    label(v,key..".text",x+5,y,w-23,h,text,14,palette.text)
    -- The shipped Oswald face has no dropdown glyph.
    for step=0,2 do
        rect(v,key..".arrow"..step,x+w-15+step*1.5,y+h/2-2+step*1.5,
            9-step*3,1.5,palette.muted,4)
    end
    return hit(v,key,x,y,w,h,"_picker",action,"Select "..text)
end
local function scrollCanvas(v,key,x,y,w,h,z,count,rowHeight)
    local scroll=widget(v,key,"ScrollBox",x,y,w,h,z)
    if not scroll.content then
        local size=make("SizeBox",v.tree)
        scroll.content=make("CanvasPanel",v.tree)
        size:AddChild(scroll.content)
        scroll.obj:AddChild(size)
        scroll.obj:SetAnimateWheelScrolling(false)
        scroll.size=size
    end
    scroll.size:SetHeightOverride(count*rowHeight*v.geo.scale)
    scroll.row,scroll.height,scroll.count=rowHeight,h,count
    return scroll
end
local function drawPicker(v,p)
    -- A native popup paints above viewport content. Draw the options under the menu pointer.
    local layer=widget(v,"picker.layer","CanvasPanel",0,0,v.geo.width,v.geo.height,20)
    v.parent=layer.obj
    hit(v,"picker.dismiss",0,0,v.geo.width,v.geo.height,"_picker",nil)
    local row=26
    local height=math.min(7,math.max(1,p.count))*row
    local key="picker."..p.action..".rows"
    rect(v,key..".background",p.x,p.y,p.w,height,palette.field,8)
    local scroll=scrollCanvas(v,key,p.x,p.y,p.w,height,10,p.count,row)
    v.pickerScroll=scroll
    if not scroll.anchored then
        scroll.obj:SetScrollOffset(math.max(0,p.selection-4)*row*v.geo.scale)
        scroll.anchored=true
    end
    local offset=scroll.obj:GetScrollOffset()/v.geo.scale
    local first,last=layout.rows(p.count,offset,height,row)
    scroll.first=first
    v.parent=scroll.content
    for i=first,last do
        local id,text=choiceAt(p.action,p.choices,i)
        local k=key.."."..(i%9)
        local y=(i-1)*row
        box(v,k,0,y,p.w-12,row,id==p.current and palette.selected or palette.cell)
        label(v,k..".text",5,y,p.w-20,row,text,13,palette.text)
        hit(v,k,0,y,p.w-12,row,"_choose",id,text)
    end
    v.parent=nil
end
local tabs = {
    {"browse","SEARCH","BROWSE ITEMS"}, {"stash","SKIF’S STASH","MANAGE INVENTORY"},
    {"technician","TECHNICIAN","UPGRADES & GEAR"}, {"tuning","TUNING","SETTINGS & TOOLS"},
    {"disposal","DISPOSAL","DELETE ITEMS"},
}
local function header(v,st,w)
    label(v,"title",11,4,w-54,34,"ZONE INDEXER",20,palette.text,true)
    button(v,"close",w-35,7,24,23,"×","close")
    local gap=6
    local cw=(w-20-4*gap)/5
    for i,t in ipairs(tabs) do
        local x=10+(i-1)*(cw+gap)
        local k="tab."..t[1]
        local tuning=st.page=="tuning" or st.page=="cheats"
        local selected=(t[1]=="tuning" and tuning) or (t[1]=="browse" and not tuning)
        box(v,k,x,40,cw,47,selected and palette.selected or palette.cell,selected and palette.amber or palette.line)
        label(v,k..".name",x+12,42,cw-24,23,t[2],14,palette.text,true)
        label(v,k..".sub",x+12,64,cw-24,19,t[3],12,palette.text)
        hit(v,k,x,40,cw,47,"tab",t[1],t[2])
    end
end
local function catalogSources(v,st,x,y,w)
    label(v,"sources.title",x+9,y+5,w-18,23,"CATALOG SOURCES",14,palette.muted,true)
    local cy=y+30
    for i,name in ipairs(st.families) do
        local key="source."..i
        local n=widget(v,key..".check","CheckBox",x+9,cy,w-18,19,5)
        if not n.input then
            n.input,n.action,n.value="source","source",name
            n.obj:SetToolTipText(FText(name))
        end
        local enabled=st.enabledFamilies[name]
        if n.last~=enabled then n.obj:SetIsChecked(enabled); n.last=enabled end
        label(v,key..".name",x+32,cy,w-42,19,name,12,palette.text)
        cy=cy+19
    end
    local mods=dropdown(v,"modSource",st.modSources,st.modSource,x+6,cy+3,w-12,24)
    local enabled=st.enabledFamilies["Modded items"] and #st.modSources>0
    if enabled~=mods.enabled then mods.obj:SetIsEnabled(enabled); mods.enabled=enabled end
    if not enabled and v.picker=="modSource" then v.pickerSpec=nil end
    return cy+31
end
local function categories(v,st,x,y,w,h)
    box(v,"rail",x,y,w,h,palette.panel)
    if st.page=="cheats" or st.page=="tuning" then
        label(v,"rail.title",x+9,y+7,w-18,24,"TUNING",15,palette.muted,true)
        local entries=st.tuningSections
        local rh=math.min(38,(h-43)/math.max(#entries,1))
        for i,section in ipairs(entries) do
            local k="tuning.nav."..i
            local cy=y+37+(i-1)*rh
            local selected=st.tuningSection==section
            box(v,k,x+5,cy,w-10,rh-2,selected and palette.selected or palette.cell,selected and palette.amber or palette.line)
            if selected then rect(v,k..".accent",x+5,cy,3,rh-2,palette.amber,3) end
            picture(v,k..".icon",x+14,cy+6,23,rh-14,layout.tuningIcons[section],palette.text)
            label(v,k..".name",x+44,cy,w-53,rh-2,section,15,palette.text,false,false,true)
            hit(v,k,x+5,cy,w-10,rh-2,"tuning_section",section,section)
        end
        return
    end
    local nextY=catalogSources(v,st,x,y,w)
    h,y=h-(nextY-y),nextY
    label(v,"rail.title",x+9,y+7,w-18,24,"CATEGORIES",15,palette.muted,true)
    local entries=st.categories
    local rh=math.min(43,(h-45)/math.max(#entries,1))
    for i,c in ipairs(entries) do
        local k="category."..i
        local cy=y+37+(i-1)*rh
        local selected=st.category==c or (st.page=="attachments" and c=="Attachments")
        box(v,k,x+5,cy,w-10,rh-3,selected and palette.selected or palette.cell,selected and palette.amber or palette.line)
        picture(v,k..".icon",x+13,cy+5,32,rh-13,layout.icons[c])
        label(v,k..".name",x+57,cy,w-65,rh-3,c,16,palette.text)
        hit(v,k,x+5,cy,w-10,rh-3,"category",c,c)
    end
end
local function cheats(v,st,x,y,w,h)
    box(v,"cheats",x,y,w,h,palette.panel)
    label(v,"cheats.title",x+11,y+7,w-22,29,"CHEATS",20,palette.text,true)
    local group={{1,2,"PLAYER"},{3,4,"WEAPON HANDLING"},{5,7,"NEEDS & SURVIVAL"}}
    local cy=y+43
    for _,g in ipairs(group) do
        box(v,"group."..g[1],x+10,cy,w-20,25,palette.head)
        label(v,"group.title."..g[1],x+21,cy,w-46,25,g[3],14,palette.text,true)
        cy=cy+28
        for i=g[1],g[2] do
            local c=st.cheats[i]
            if c then
                local k="cheat."..c.id
                box(v,k,x+10,cy,w-20,34,palette.cell)
                label(v,k..".name",x+31,cy,w-130,34,c.label,16,palette.text)
                local sx=x+w-78
                capsule(v,k..".track",sx,cy+7,46,20,c.enabled and palette.amber or palette.line,4)
                capsule(v,k..".thumb",sx+(c.enabled and 26 or 3),cy+10,16,14,palette.text,5)
                hit(v,k,x+10,cy,w-20,34,"cheat",c.id,c.label)
                cy=cy+34
            end
        end
        cy=cy+13
    end
end
local function settingNumber(value)
    return string.format("%.7g",value)
end
local function setSettingReady(node,ready)
    if node.ready==ready then return false end
    node.obj:SetIsEnabled(ready)
    node.ready=ready
    return true
end
local function tuningCard(v,scope,c,x,y,w,h)
    local k=scope.."."..c.id
    box(v,k,x,y,w,h,palette.cell)
    local action=c.kind=="action"
    local innerX=x+9
    local icon=layout.controlIcons[c.id]
    if icon then
        local side=math.min(39,h-10)
        picture(v,k..".icon",x+8,y+(h-side)/2,side,side,icon,palette.text)
        rect(v,k..".divider",x+side+15,y+6,1,h-12,palette.line,3)
        innerX=x+side+23
    end
    local textW=x+w-innerX-(action and 78 or 9)
    label(v,k..".label",innerX,y+3,textW,22,c.label,15,palette.text,true,false,true)
    local ready=c.ready~=false
    local description=not ready and c.status or c.description
    if description and description~="" then
        label(v,k..".description",innerX,y+25,textW,18,description,12,
            ready and palette.muted or palette.amber,false,false,true)
    end
    if action then
        button(v,k..".apply",x+w-72,y+(h-27)/2,63,27,"Apply",scope.."_action",c.id,false,false,c.label)
        return
    end
    local canReset=type(c.default)=="number" and c.default>=c.min and c.default<=c.max
    local resetSpace=canReset and 58 or 0
    local unit=c.unit or ""
    local unitSpace=unit~="" and 42 or 0
    local fieldX=x+w-74-resetSpace-unitSpace
    local n=widget(v,k..".slider","Slider",innerX,y+h-30,fieldX-innerX-6,25,6)
    local newRange=n.min~=c.min or n.max~=c.max or n.step~=c.step
    local readinessChanged=n.ready~=ready
    if n.last~=nil and (readinessChanged or newRange or n.last~=c.value) and (n.preview~=nil or n.obj:HasMouseCapture()) then
        n.preview,n.cancelDrag=nil,true
    end
    if readinessChanged and n.number then n.number.last=nil end -- discard a partially typed value
    setSettingReady(n,ready)
    if newRange then
        n.min,n.max,n.step=c.min,c.max,c.step
        n.obj:SetMinValue(c.min); n.obj:SetMaxValue(c.max); n.obj:SetStepSize(c.step)
        n.obj:SetSliderBarColor(palette.amber); n.obj:SetSliderHandleColor(palette.text)
        n.input,n.setting,n.action="setting_slider",c.id,scope.."_set"
    end
    if readinessChanged or n.last~=c.value or n.cancelDrag then n.obj:SetValue(c.value); n.last=c.value end
    local number=edit(v,k..".value",fieldX,y+h-31,65,26,settingNumber(n.preview or c.value),
        c.label,n.action,true)
    if unitSpace>0 then
        label(v,k..".unit",fieldX+66,y+h-31,unitSpace-2,26,unit,12,palette.muted,false,true,true)
    end
    n.number=number
    number.setting,number.min,number.max=c.id,c.min,c.max
    setSettingReady(number,ready)
    if canReset then
        local baseline=settingNumber(c.default)..(unit~="" and " "..unit or "")
        local hint=scope=="player" and ("Restore %s to its captured baseline (%s)"):format(c.label,baseline)
            or ("Restore %s to %s"):format(c.label,baseline)
        local reset=button(v,k..".reset",x+w-61,y+h-31,52,26,"Reset",scope.."_reset",c.id,false,false,hint)
        local resetReady=ready or c.resetReady==true
        if setSettingReady(reset,resetReady) then
            reset.obj:SetIsChecked(false)
            v.nodes[k..".reset.text"].obj:SetRenderOpacity(resetReady and 1 or .45)
        end
    end
end

local function tuningPage(v,st,x,y,w,h)
    box(v,"tuning.body",x,y,w,h,palette.panel)
    local section=st.tuningSection
    label(v,"tuning.path",x+12,y+7,88,28,"TUNING   >",14,palette.muted,true,false,true)
    label(v,"tuning.title",x+104,y+7,w-117,28,section:upper(),17,palette.amber,true)
    local top=41
    if section=="World" then
        label(v,"weather.title",x+12,y+top,w-24,28,"WEATHER",15,palette.text,true)
        local width=(w-42)/4
        for i,preset in ipairs(st.weatherPresets or {}) do
            button(v,"weather."..preset[1],x+12+(i-1)*(width+6),y+top+32,width,34,
                preset[2],"weather_force",preset[1])
        end
        local half=(w-30)/2
        button(v,"weather.hold",x+12,y+top+75,half,34,"Hold weather","weather_lock",true)
        button(v,"weather.resume",x+18+half,y+top+75,half,34,"Resume dynamic weather","weather_lock",false)
        label(v,"time.title",x+12,y+top+121,w-24,28,"TIME OF DAY",15,palette.text,true)
        for i,hour in ipairs(st.timePresets or {}) do
            button(v,"time."..hour,x+12+(i-1)%4*(width+6),y+top+153+(i-1)//4*41,width,34,
                ("%02d:00"):format(hour),"time_set",hour)
        end
        return
    end
    local scope,controls
    if section=="Player" then scope,controls="player",st.playerControls
    elseif section=="Weapons & Ballistics" then scope,controls="weapon",st.weaponControls end
    if scope then
        local tabW=math.min(220,(w-29)/2)
        box(v,"tuning.basic",x+10,y+top,tabW,29,palette.selected,palette.amber)
        label(v,"tuning.basic.text",x+10,y+top,tabW,29,"Basic",15,palette.text,true,true)
        box(v,"tuning.advanced",x+16+tabW,y+top,tabW,29,palette.field,palette.line)
        label(v,"tuning.advanced.text",x+16+tabW,y+top,tabW,29,"Advanced",15,palette.muted,false,true)
        top=77
    end
    if not controls or #controls==0 then
        label(v,"tuning.empty",x+12,y+top+2,w-24,30,"No controls available for this section.",15,palette.muted)
        return
    end
    local width=w-34
    local columns=layout.tuningColumns(width,v.geo.scale*v.dpi)
    local groups,byName={},{}
    for _,control in ipairs(controls) do
        local group=byName[control.group]
        if not group then
            group={name=control.group,cards={},height=49}
            byName[control.group]=group
            groups[#groups+1]=group
        end
        group.cards[#group.cards+1]=control
        if control.kind=="slider" then group.height=77 end
    end
    local height=0
    for _,group in ipairs(groups) do
        group.y=height
        height=height+29+math.ceil(#group.cards/columns)*(group.height+4)+7
    end
    local scroll=scrollCanvas(v,scope..".scroll",x+10,y+top,w-20,h-top-8,3,1,height)
    v.parent=scroll.content
    local gap=6
    local cardW=(width-(columns-1)*gap)/columns
    for _,group in ipairs(groups) do
        local k=scope..".group."..group.name
        rect(v,k..".line",0,group.y,width,1,palette.line,2)
        label(v,k,3,group.y+2,width-6,25,group.name:upper(),15,palette.text,true)
        for i,c in ipairs(group.cards) do
            local row=math.floor((i-1)/columns)
            local col=(i-1)%columns
            tuningCard(v,scope,c,col*(cardW+gap),group.y+29+row*(group.height+4),cardW,group.height)
        end
    end
    v.parent=nil
end
local function results(v,st,x,y,w,h)
    local attachment=st.page=="attachments"
    box(v,"list",x,y,w,h,palette.panel)
    x,y,w=x+10,y+10,w-20
    edit(v,"search",x,y,w-45,33,st.query or "","Search name or SID…","query")
    button(v,"clear",x+w-40,y,40,33,"×","query","")
    label(v,"matching",x,y+40,77,27,"MATCHING",12,palette.muted,true)
    local half=(w-85)/2
    button(v,"contains",x+81,y+40,half,27,"Contains","mode","contains",st.mode=="contains")
    button(v,"exact",x+85+half,y+40,half,27,"Exact SID","mode","exact",st.mode=="exact")
    local cy=y+76
    if attachment then
        button(v,"all.attach",x,cy,w*.43,29,"All Attachments","filter","all",st.filter=="all")
        button(v,"gun.attach",x+w*.43+5,cy,w*.57-5,29,"Weapon Attachments","filter","weapon",st.filter=="weapon")
        cy=cy+36
        label(v,"attachment.type.label",x+7,cy,w*.43-14,27,"ATTACHMENT TYPE",12,palette.muted,true)
        dropdown(v,"attachmentType",st.attachmentTypes,st.attachmentType,x+w*.43+5,cy,w*.57-5,27)
        cy=cy+33
        box(v,"fits",x,cy,w*.43,30,st.onlyFits and palette.selected or palette.cell)
        rect(v,"fits.box",x+7,cy+8,14,14,palette.text,4)
        rect(v,"fits.inset",x+9,cy+10,10,10,palette.field,5)
        if st.onlyFits then rect(v,"fits.mark",x+11,cy+12,6,6,palette.amber,6) end
        label(v,"fits.label",x+28,cy,w*.43-32,30,"Fits selected weapon",14,palette.text)
        hit(v,"fits",x,cy,w*.43,30,"onlyFits",not st.onlyFits,"Fits selected weapon")
        dropdown(v,"weapon",st.weapons,st.weapon and st.weapon.sid,x+w*.43+5,cy,w*.57-5,30)
        cy=cy+39
    end
    local function columns(key,yy,height,name,category,origin,head)
        local size=head and 13 or 14
        label(v,key..".name",head and x+7 or 7,yy,w*.49-9,height,name,size,palette.text,head)
        label(v,key..".category",head and x+w*.50 or w*.50,yy,w*.21-5,height,category,size,palette.muted,head)
        label(v,key..".origin",head and x+w*.72 or w*.72,yy,w*.28-15,height,origin,size,palette.muted,head)
    end
    box(v,"list.header",x,cy,w,26,palette.head)
    local heading = st.category == "All Items" and "Category" or "Type"
    columns("cols",cy,26,attachment and "Attachment" or "Item",heading,"Source",true)
    if st.sortDirection then
        for step=0,2 do
            local level=st.sortDirection=="asc" and 2-step or step
            rect(v,"cols.arrow"..step,x+w*.70-10+step*1.5,cy+11+level*1.5,9-step*3,1.5,palette.amber,4)
        end
    end
    hit(v,"cols.sort",x+w*.50-4,cy,w*.22,26,"sortType",nil,"Sort by "..heading:lower())
    cy=cy+27
    local height=math.max(35,y+h-62-cy)
    local rowh=28
    local scale=v.geo.scale
    local scroll=scrollCanvas(v,"scroll",x,cy,w,height,3,#st.items,rowh)
    local signature=table.concat({st.page,st.category or "",st.query or "",st.mode or "",st.filter or "",
        tostring(st.onlyFits),st.weapon and st.weapon.sid or "",tostring(st.sourceRevision),st.attachmentType or "",st.sortDirection or ""},"\t")
    if signature~=scroll.search then
        local anchor=0
        if st.selected and (not scroll.search or st.sortDirection == scroll.sortDirection) then
            for i,r in ipairs(st.items) do
                if r.sid==st.selected.sid then
                    anchor=math.max(0,i-math.floor(height/rowh)+1)*rowh
                    break
                end
            end
        end
        scroll.obj:SetScrollOffset(anchor*scale)
        scroll.search=signature
        scroll.sortDirection=st.sortDirection
    end
    local offset=scroll.obj:GetScrollOffset()/scale
    local first,last,maxOffset=layout.rows(#st.items,offset,height,rowh)
    local visible=math.max(1,math.floor(height/rowh))
    scroll.first=first
    v.parent=scroll.content
    for i=first,last do
        local r=st.items[i]
        local k="result."..(i % (math.ceil(height/rowh)+2))
        local ry=(i-1)*rowh
        local selected=st.selected and st.selected.sid==r.sid
        box(v,k,0,ry,w-13,rowh,selected and palette.selected or palette.cell,selected and palette.amber or palette.line)
        columns(k,ry,rowh,r.name or r.sid,columnValue(r,st.category),r.origin or "Unknown",false)
        hit(v,k,0,ry,w-13,rowh,"select",r.sid,(r.name or r.sid).." · "..r.sid.." · "..(r.origin or "Unknown"))
    end
    v.parent=nil
    if #st.items==0 then label(v,"empty",x+9,cy+8,w-18,32,"No matching items",16,palette.muted) end
    local foot=y+h-44
    local pg=math.floor((first-1)/visible)+1
    label(v,"list.count",x,foot,w-126,25,("%d items   |   Page %d"):format(#st.items,pg),14,palette.muted)
    button(v,"prev",x+w-115,foot,52,25,"‹","_scroll",math.max(0,offset-visible*rowh))
    button(v,"next",x+w-57,foot,57,25,"›","_scroll",math.min(maxOffset,offset+visible*rowh))
end
local function inspector(v,st,x,y,w,h)
    box(v,"info",x,y,w,h,palette.panel)
    local r=st.selected
    if not r then return end
    x,y,w=x+11,y+10,w-22
    label(v,"info.name",x,y,w,32,r.name or r.sid,20,palette.text,true,false,true)
    box(v,"preview",x,y+36,w,130,palette.field)
    local body=picture(v,"art",x+8,y+41,w-16,119,r.icon)
    if body then
        if r.defaultMagazineIcon then
            picture(v,"art.magazine",x+8,y+41,w-16,119,r.defaultMagazineIcon,nil,body)
        end
    elseif not picture(v,"art",x+8,y+41,w-16,119,r.fallbackIcon) then
        label(v,"no.art",x+8,y+89,w-16,24,"Preview unavailable",14,palette.muted,false,true)
    end
    box(v,"sid",x,y+172,w,28,palette.cell)
    label(v,"sid.text",x+5,y+172,w-10,28,"SID: "..r.sid,13,palette.amber)
    label(v,"metadata",x,y+205,w,26,(r.origin or "Unknown").."  |  "..(r.subtype or r.category),14,palette.muted)
    local cy=y+237
    if st.page=="attachments" and st.weapon and (st.fitsSelected or st.onlyFits) then
        label(v,"info.fits",x,cy,w,26,"Fits: "..st.weapon.name,15,palette.amber); cy=cy+30
    end
    label(v,"qty.title",x,cy,w,22,"QUANTITY",13,palette.muted,true)
    cy=cy+23
    button(v,"minus",x,cy,34,30,"−","quantity",math.max(1,st.quantity-1))
    edit(v,"qty",x+38,cy,64,30,tostring(st.quantity),"1","quantity",true)
    button(v,"plus",x+106,cy,34,30,"+","quantity",math.min(999,st.quantity+1))
    button(v,"qty50",x+w-91,cy,41,30,"50","quantity",50)
    button(v,"qty100",x+w-46,cy,46,30,"100","quantity",100)
    cy=cy+43
    if st.conditionAvailable then
        label(v,"condition.title",x,cy,w-56,24,"CONDITION",13,palette.muted,true)
        label(v,"condition.value",x+w-55,cy,55,24,tostring(st.condition).."%",14,palette.text,false,true)
        local n=widget(v,"condition","Slider",x,cy+21,w,24,6)
        if not n.input then
            n.obj:SetMinValue(1); n.obj:SetMaxValue(100); n.obj:SetStepSize(1)
            n.obj:SetSliderBarColor(palette.amber); n.obj:SetSliderHandleColor(palette.text)
            n.input,n.action="slider","condition"
        end
        if n.last~=st.condition then n.obj:SetValue(st.condition); n.last=st.condition end
        cy=cy+59
    end
    button(v,"spawn",x,cy,w,38,"SPAWN TO INVENTORY","spawn",nil,false,true)
    if st.spawnFitting then
        button(v,"spawn.fitting",x,cy+44,w,32,"SPAWN ALL FITTING","spawn_fitting",nil,false,false,
            "Spawn the set shown by the current filters, with this quantity per SID.")
    elseif st.page=="browse" and r.kind=="weapon" then
        button(v,"browse.attach",x,cy+44,w,32,"Browse Compatible Attachments  ›","attachments")
    end
end
-- The private pointer is part of the widget tree, so it also renders when the platform cursor is hidden.
local function stockPointer(v)
    local texture=asset(v,"/Slate/DefaultCursour.png")
    if not valid(texture) then return end
    local w,h=texture:Blueprint_GetSizeX(),texture:Blueprint_GetSizeY()
    if w<=0 or h<=0 then return end
    local image=make("Image",v.tree)
    image:SetBrushFromTexture(texture,false)
    return image,w,h
end

local function makePointer(v)
    local loaded,obj,w,h=pcall(stockPointer,v)
    local parts
    if not loaded or not obj then
        -- An outlined arrow made of Slate borders can render even if PNG import fails.
        obj,w,h=make("CanvasPanel",v.tree),20,28
        parts={}
        local function stroke(x,y,width,height,tint)
            local part=make("Border",v.tree)
            part:SetBrushColor(tint)
            part:SetVisibility(3)
            parts[#parts+1]={slot=obj:AddChildToCanvas(part),x=x,y=y,w=width,h=height}
        end
        for i=0,8 do
            local width=2+i*2
            stroke(0,i*2,width,2,palette.ink)
            if i>0 then stroke(1,i*2,width-3,2,palette.text) end
        end
        for i=0,4 do
            stroke(4+i,18+i*2,6,2,palette.ink)
            stroke(5+i,18+i*2,3,2,palette.text)
        end
    end
    obj:SetVisibility(3) -- HitTestInvisible, including fallback children.
    local slot=v.root:AddChildToCanvas(obj)
    slot:SetZOrder(2000)
    return {slot=slot,w=w,h=h,parts=parts,outX={},outY={}}
end

local function viewportMouse(v)
    local pos=v.metrics:GetMousePositionOnViewport(v.pc)
    return pos.X,pos.Y
end

local function controllerMouse(v)
    local p=v.pointer
    if v.metrics:GetMousePositionScaledByDPI(v.pc,p.outX,p.outY) then
        return p.outX.LocationX,p.outY.LocationY
    end
end

local function inside(x,y,w,h)
    return type(x)=="number" and type(y)=="number" and x>=0 and y>=0 and x<w and y<h
end

local function updatePointer(v)
    local p=v.pointer
    local dpi=v.dpi
    local width,height=v.pixels.X/dpi,v.pixels.Y/dpi
    local ok,x,y=pcall(viewportMouse,v)
    if not ok or not inside(x,y,width,height) then ok,x,y=pcall(controllerMouse,v) end
    if not ok or not inside(x,y,width,height) then
        if inside(p.x,p.y,width,height) then
            x,y=p.x,p.y
        else
            x,y=width/2,height/2
        end
    end
    if x~=p.x or y~=p.y then
        p.slot:SetPosition(vec(x,y))
        p.x,p.y=x,y
    end
    if p.dpi~=dpi then
        p.slot:SetSize(vec(p.w/dpi,p.h/dpi))
        for _,part in ipairs(p.parts or {}) do
            part.slot:SetPosition(vec(part.x/dpi,part.y/dpi))
            part.slot:SetSize(vec(part.w/dpi,part.h/dpi))
        end
        p.dpi=dpi
    end
end

local function render(v)
    for _,n in pairs(v.nodes) do n.used=false end
    v.parent,v.pickerSpec,v.pickerScroll=nil,nil,nil
    v.previewTextures={}
    local pixels=v.metrics:GetViewportSize(v.pc)
    local dpi=v.metrics:GetViewportScale(v.pc)
    v.geo=layout.viewport(pixels,dpi)
    v.pixels,v.dpi={X=pixels.X,Y=pixels.Y},dpi
    if v.pointer then updatePointer(v) end
    local st=v.snapshot()
    v.onPlayer=st.page=="tuning" and st.tuningSection=="Player"
    local w,h=v.geo.width,v.geo.height
    local y=96
    local message=st.error or st.notice
    local bodyH=h-y-(message and 39 or 10)
    local rail=math.min(223,w*.19)
    rect(v,"surface",0,0,w,h,palette.shell,0)
    header(v,st,w)
    categories(v,st,10,y,rail,bodyH)
    local x=rail+19
    if st.page=="cheats" then cheats(v,st,x,y,w-x-10,bodyH)
    elseif st.page=="tuning" then tuningPage(v,st,x,y,w-x-10,bodyH)
    else
        local infoW=math.min(330,w*.275)
        local listW=w-x-infoW-18
        results(v,st,x,y,listW,bodyH)
        inspector(v,st,x+listW+8,y,infoW,bodyH)
    end
    if message then label(v,"error",12,h-33,w-24,30,tostring(message),15,st.error and palette.red or palette.text) end
    if v.pickerSpec then drawPicker(v,v.pickerSpec) else v.picker=nil end
    for key,n in pairs(v.nodes) do
        if not n.used then
            if valid(n.obj) then n.obj:RemoveFromParent() end
            v.nodes[key]=nil
        end
    end
end

-- The private widget is outside UUIBaseManager's OpenViews. Yield if a native
-- view that controls the pointer joins that list, even between input polls.
local function nativeCursorTakeover(v, capture)
    if not valid(v.manager) then return false end
    local takeover=false
    local views=v.manager.OpenViews
    if not views then return false end
    views:ForEach(function(_,ref)
        local native=ref:get()
        if valid(native) and native.ViewOpenSettings.bShouldEffectCursorOnShow then
            local id=native:GetAddress()
            if capture then v.initialViews[id]=true
            elseif not v.initialViews[id] then takeover=true end
        end
    end)
    return takeover
end
function M.close()
    local v=active
    active=nil
    if not v then return end
    if v.added and valid(v.host) then
        pcall(function() v.host:RemoveFromParent() end)
    end
    if v.inputOwned and valid(v.pc) and not nativeCursorTakeover(v) then
        pcall(function() v.ui:SetInputMode_GameOnly(v.pc,true) end)
        pcall(function() v.pc.bShowMouseCursor=v.cursor end)
    end
end
local function updateHover(node,edge)
    if not valid(edge.obj) then return end
    local focused=node.obj:IsHovered() or node.obj:HasKeyboardFocus()
    if focused~=edge.focus then
        edge.obj:SetBrushColor(focused and palette.amber or edge.color)
        edge.focus=focused
    end
end
local function pollSettingSlider(v,n)
    if n.last==nil then return false end -- waiting for the gameplay readback
    if n.cancelDrag then
        if not n.obj:HasMouseCapture() then
            n.cancelDrag=nil
            n.obj:SetValue(n.last)
        end
        return false
    end
    local raw=n.obj:GetValue()
    local changed=math.abs(raw-n.last)>math.max(1e-7,math.abs(n.last)*1e-7)
    if not changed and n.preview==nil then return false end
    local value=n.last
    if changed then
        local snapped=n.min+math.floor((raw-n.min)/n.step+.5)*n.step
        local atMax=raw>=n.max-math.max(1e-7,math.abs(n.max)*1e-7)
        value=atMax and n.max or math.max(n.min,math.min(n.max,snapped))
    end
    -- Lowering a health or stamina cap may also lower the current resource.
    -- Slate owns the drag. Preview its value until it releases this widget.
    if n.obj:HasMouseCapture() then
        n.preview=value
    else
        n.preview=nil
        if value~=n.last then
            n.last=nil
            v.dispatch(n.action,{id=n.setting,value=value})
            return true
        end
        if changed then n.obj:SetValue(n.last) end
    end
    local text=settingNumber(value)
    if n.number.last~=text then
        n.number.obj:SetText(FText(text))
        n.number.last=text -- the exact-entry poll must never commit a drag preview
    end
    return false
end
local function poll(v)
    if not valid(v.pc) or not valid(v.host) or not v.host:IsInViewport() then v.dispatch("close"); return end
    if v.ticks%8==0 or not v.pc.bShowMouseCursor then
        if nativeCursorTakeover(v) then
            v.inputOwned=false
            v.dispatch("close")
            return
        end
        if not v.pc.bShowMouseCursor then v.pc.bShowMouseCursor=true end
    end
    updatePointer(v)
    if v.onPlayer and v.observe then
        local ok,changed=pcall(v.observe)
        if ok and changed==true then render(v)
        elseif not ok and not v.observeFailed then
            print("[ZoneIndexer] Player readiness unavailable: "..tostring(changed).."\n")
        end
        v.observeFailed=not ok
    end
    -- Handle text before hits, so Spawn always reads the last edit even on the same frame.
    for _,n in pairs(v.nodes) do
        if n.input=="edit" and n.ready~=false and valid(n.obj) then
            local val=stringOf(n.obj:GetText())
            if val~=n.last then
                if n.action=="query" then
                    n.last=val; v.dispatch("query",val); return
                elseif n.setting then
                    -- Commit the whole number when Slate completes the edit. Applying every
                    -- digit would replace an in-progress decimal or repeatedly change gameplay.
                    if not n.obj:HasKeyboardFocus() then
                        local number=tonumber(val)
                        if number and number>=n.min and number<=n.max then
                            n.last=nil
                            v.dispatch(n.action,{id=n.setting,value=number})
                            return
                        end
                        n.obj:SetText(FText(n.last))
                    end
                elseif val:match("^[1-9]%d*$") and tonumber(val)<=999 then
                    n.last=val; v.dispatch("quantity",tonumber(val)); return
                else
                    local cancelled=false
                    for _,key in ipairs({"spawn.hit","spawn.fitting.hit"}) do
                        local spawn=v.nodes[key]
                        if spawn and valid(spawn.obj) and spawn.readChecked(spawn.obj) then
                            spawn.obj:SetIsChecked(false)
                            cancelled=true
                        end
                    end
                    if cancelled then
                        n.obj:SetText(FText(n.last))
                        n.obj:SetKeyboardFocus()
                        return
                    end
                    if val~="" or not n.obj:HasKeyboardFocus() then n.obj:SetText(FText(n.last)) end
                end
            end
        end
    end
    for k,n in pairs(v.nodes) do
        if n.input=="hit" and n.ready~=false and valid(n.obj) then
            if n.readChecked(n.obj) then
                n.obj:SetIsChecked(false)
                if n.action=="_scroll" then
                    v.nodes.scroll.obj:SetScrollOffset(n.value*v.geo.scale)
                    render(v)
                elseif n.action=="_picker" then
                    v.picker=n.value
                    render(v)
                elseif n.action=="_choose" then
                    local action=v.picker
                    v.picker=nil
                    if action then v.dispatch(action,n.value) end
                else v.dispatch(n.action,n.value) end
                return
            end
            local edge=v.nodes[k:gsub("%.hit$",".edge")]
            if edge and not edge.hoverFailed then
                local ok,why=pcall(updateHover,n,edge)
                if not ok then
                    edge.hoverFailed=true
                    if not v.hoverReported then
                        print("[ZoneIndexer] Hover outline unavailable: "..tostring(why).."\n")
                        v.hoverReported=true
                    end
                end
            end
        elseif n.input=="source" and valid(n.obj) then
            local checked=n.readChecked(n.obj)
            if checked~=n.last then n.last=checked; v.dispatch(n.action,n.value); return end
        elseif n.input=="slider" and valid(n.obj) then
            local val=math.floor(n.obj:GetValue()+.5)
            if val~=n.last then n.last=val; v.dispatch(n.action,val); return end
        elseif n.input=="setting_slider" and n.ready~=false and valid(n.obj) then
            if pollSettingSlider(v,n) then return end
        end
    end
    local picker=v.pickerScroll
    if picker and valid(picker.obj) then
        local offset=picker.obj:GetScrollOffset()/v.geo.scale
        if layout.rows(picker.count,offset,picker.height,picker.row)~=picker.first then render(v); return end
    end
    local scroll=v.nodes.scroll
    if scroll and valid(scroll.obj) then
        local offset=scroll.obj:GetScrollOffset()/v.geo.scale
        if layout.rows(scroll.count,offset,scroll.height,scroll.row)~=scroll.first then render(v); return end
    end
    v.ticks=v.ticks+1
    if v.ticks%15==0 then
        local px=v.metrics:GetViewportSize(v.pc)
        if px.X~=v.pixels.X or px.Y~=v.pixels.Y or v.dpi~=v.metrics:GetViewportScale(v.pc) then render(v); return end
        for _,image in pairs(v.previewTextures) do
            if valid(image.texture) and (image.texture:Blueprint_GetSizeX()~=image.width
                    or image.texture:Blueprint_GetSizeY()~=image.height) then
                render(v)
                return
            end
        end
    end
end
function M.refresh()
    if active then render(active) end
end
function M.open(snapshot,dispatch,observe)
    if active then return true end
    local v={snapshot=snapshot, dispatch=dispatch, observe=observe, nodes={}, assets={}, ticks=0}
    active=v
    local stage="checking the player controller"
    local ok,err=pcall(function()
        v.pc=helpers.GetPlayerController()
        assert(valid(v.pc),"Local player controller unavailable")
        assert(not v.pc.bShowMouseCursor,"Close the active game menu first")
        stage="resolving widget libraries"
        v.registry=object("/Script/AssetRegistry.Default__AssetRegistryHelpers")
        v.textureClass=object("/Script/Engine.Texture2D")
        v.metrics=object("/Script/UMG.Default__WidgetLayoutLibrary")
        v.ui=object("/Script/UMG.Default__WidgetBlueprintLibrary")
        -- A private instance of the shipped passive UserWidget supplies a world and GC owner.
        stage="creating the private widget tree"
        local class=asset(v,"/Game/GameLite/FPS_Game/UIRemaster/HUD/W_Background.W_Background_C")
        assert(valid(class),"W_Background widget class unavailable")
        v.host=v.ui:Create(v.pc,class,v.pc)
        assert(valid(v.host) and valid(v.host.WidgetTree),"Cannot create private menu widget tree")
        v.tree=v.host.WidgetTree
        v.root=make("CanvasPanel",v.tree)
        v.tree.RootWidget=v.root
        stage="drawing the menu"
        v.font=asset(v,layout.font)
        render(v)
        stage="adding the menu to the viewport"
        v.host:AddToViewport(1000)
        v.added=true
        assert(v.host:IsInViewport(),"Game rejected viewport widget")
        stage="setting menu input focus"
        local focus=v.nodes["tab.browse.hit"].obj
        v.cursor=v.pc.bShowMouseCursor
        local manager,reason=require("stash").activeUIManager()
        v.manager=manager
        if not manager and not reason then v.manager=uniqueInWorld("UIManagerEx",v.pc) end
        v.initialViews={}
        nativeCursorTakeover(v,true)
        v.pointer=makePointer(v)
        v.host:SetCursor(CURSOR_NONE)
        v.root:SetCursor(CURSOR_NONE)
        v.inputOwned=true
        v.ui:SetInputMode_UIOnlyEx(v.pc,focus,0,true)
        v.pc.bShowMouseCursor=true
        focus:SetKeyboardFocus()
        updatePointer(v)
        print(("[ZoneIndexer] Menu cursor drawn (%s).\n"):format(v.pointer.parts and "built-in arrow" or "stock art"))
        stage="starting menu input polling"
        local queued, queueFailed=false,false
        LoopAsync(16,function()
            if active~=v then return true end
            if not queued then
                queued=true
                local scheduled,reason=pcall(ExecuteInGameThread,function()
                    if active~=v then queued=false; return end
                    local good,why=pcall(poll,v)
                    queued=false
                    if not good then
                        print("[ZoneIndexer] View input: "..tostring(why).."\n")
                        M.close()
                        dispatch("close")
                    end
                end)
                if not scheduled then
                    queued=false
                    if not queueFailed then
                        print("[ZoneIndexer] Could not queue menu input polling: "..tostring(reason).."\n")
                    end
                end
                queueFailed=not scheduled
            end
            return false
        end)
    end)
    if not ok then M.close(); return false,("Menu failed while %s: %s"):format(stage,tostring(err)) end
    return true
end
return M
