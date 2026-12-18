-- Calls the retail-only selected-item helper on the same game thread as the PDA.
local measure = require("technician_timing").measure
local selected = {}
local worker

local function loop(invoke)
    local args = coroutine.yield()
    while true do args = coroutine.yield(invoke(table.unpack(args))) end
end

function selected.start()
    if worker then return true end
    local script = debug.getinfo(1,"S").source
    local folder = script:match("^@(.+[\\/])[^\\/]+$")
    if not folder then return false end
    local path = folder .. "ZoneIndexerSelected.dll"
    local create = package.loadlib(path, "ZoneIndexerCreateWorker")
    local invoke = package.loadlib(path, "ZoneIndexerChangeSelected")
    if not create or not invoke then return false end
    local thread, ref = create(loop)
    if type(thread) ~= "thread" then return false end
    if ref then debug.getregistry()[ref] = nil end
    if not coroutine.resume(thread, invoke) or coroutine.status(thread) ~= "suspended" then return false end
    worker = thread
    return true
end

function selected.available() return worker ~= nil end

local function addPath(args, obj)
    -- UE4SS gives "Class /Package.Object:Child". Unreal resolves the path and checks its class again.
    local path = type(obj) == "string" and obj or obj:GetFullName():match("^%S+ (/.+)$")
    if not path or #path > 768 then return false end
    for i = #path, 1, -1 do args[#args+1] = path:byte(i) end
    args[#args+1] = #path
    return true
end

local function invoke(op, args)
    if not worker then return false, "The selected-item helper is unavailable for this build." end
    args[#args+1] = op
    if coroutine.status(worker) ~= "suspended" then return false, "The selected-item helper is busy." end
    local ok, result, serial = coroutine.resume(worker,args)
    if not ok then worker=nil; return false,"The selected-item helper stopped." end
    return true, result, serial
end

local function submit(menu, op, key)
    local args = key and {key} or {}
    if menu and not addPath(args,menu) then return false, "The selected item is unavailable." end
    return invoke(op,args)
end

local function change(menu,slot,pawn,key,serial)
    pawn = pawn or menu:GetOwningPlayerPawn()
    if not pawn or not pawn:IsValid() then return false, "Skif is unavailable." end
    -- The reflected wallet getter returns a float. Above this range a one-coupon debit can round away.
    local before = pawn:GetMoney()
    if type(before) ~= "number" or not (before >= 0 and before < 16777216) then
        return false, "Skif's wallet could not be checked."
    end
    local address = menu:GetAddress()
    local delivered,result
    if slot then
        if math.type(key) ~= "integer" or math.type(serial) ~= "integer" then
            return false, "The selected slot is unavailable."
        end
        delivered,result = measure("native.apply",invoke,1,{key,serial,slot:GetAddress(),address})
    else
        delivered,result = measure("native.repair",invoke,2,{address})
    end
    if not delivered then return false,result end
    if result == -2 then return false, slot and "Already installed." or "Already repaired." end
    if result == -4 then return false, "Install the required upgrade first." end
    if result == -5 then return false, "An active upgrade requires this part." end
    if result == -6 then return false, "This part is factory installed." end
    if result ~= 1 and result ~= 2 and result ~= 3 then return false, "The game did not confirm the change." end
    if pawn:GetMoney() ~= before then return false, "The item changed, but the wallet balance also changed." end
    measure("native.success_log",print,("[ZoneIndexer] Technician %s; selected item read back; coupons %d -> %d\n")
        :format(({[1]="installed or activated",[2]="deactivated module",[3]="repaired"})[result],before,before))
    return true
end

local function stashUID(widget, op, address)
    local delivered, uid = submit(widget, op, address)
    if delivered and math.type(uid) == "integer" and uid >= 0x38000000 and uid <= 0x3fffffff then return uid end
end

function selected.personalStashUID() return stashUID(nil, 5) end
function selected.visibleLootUID(widget)
    local address
    if type(widget) ~= "string" then
        address = widget:GetAddress()
        local delivered, uid = submit(nil,16,address)
        if not delivered then return nil end
        if uid ~= -2 then
            if math.type(uid) == "integer" and uid >= 0x38000000 and uid <= 0x3fffffff then return uid end
            return nil
        end
    end
    return stashUID(widget, 6, address)
end
function selected.isActiveUIManager(manager)
    local delivered, active = invoke(7,{manager:GetAddress()})
    if delivered and (active == 1 or active == 0) then return active == 1 end
end

local function binOperation(op, view)
    local ok, result = submit(view,op)
    if ok and math.type(result) == "integer" then return result end
end
function selected.disposalBin() return binOperation(10) end
function selected.disposalCount() return binOperation(11) end
function selected.disposalDestroy() return binOperation(12) end
function selected.disposalCapabilities() return binOperation(13) end
function selected.disposalReset() return binOperation(14) end
function selected.disposalReturn(view) return binOperation(15,view) end

local function menuOperation(menu, cachedOp, pathOp)
    local address = menu:GetAddress()
    local ok, result = invoke(cachedOp,{address})
    if not ok or result ~= -2 then return ok, result end
    return measure("native.bind_menu",invoke,pathOp,{address})
end

function selected.canEdit(menu)
    local delivered,result = menuOperation(menu,17,4)
    return delivered and result == 5
end
function selected.selection(menu)
    local delivered,uid=invoke(19,{menu:GetAddress()})
    if delivered and math.type(uid)=="integer" and uid>=0x30000000 and uid<=0x37ffffff then return uid end
end
function selected.clearClicks() return invoke(9,{}) end
function selected.clickKey(menu, slot)
    local ok,key,serial = measure("native.capture",invoke,8,{slot:GetAddress(),menu:GetAddress()})
    if ok and math.type(key) == "integer" and key ~= 0 and math.type(serial) == "integer" and serial > 0 then
        return key,serial
    end
end
function selected.apply(menu, slot, pawn, key, serial) return change(menu, slot, pawn, key, serial) end
function selected.repair(menu, pawn) return change(menu, nil, pawn) end
function selected.refresh(menu) return measure("native.restore_page",menuOperation,menu,18,3) end
return selected
