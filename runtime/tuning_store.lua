-- Global Tuning preferences. A complete newer generation wins; the previous file survives an interrupted write.
local store = {}
local kinds = {
    god_mode="toggle", noclip="toggle", no_recoil="toggle", no_spread="toggle",
    no_hunger="toggle", no_thirst="toggle", no_radiation="toggle",
    jump_height="jump", reload_speed="speed", ads_time="speed", equip_speed="speed", holster_speed="speed",
}
local maxSize = 4096

local function valid(kind, value)
    if kind == "toggle" then return type(value) == "boolean" end
    if type(value) ~= "number" then return false end
    if kind == "speed" then return value >= 0.5 and value <= 2 and value * 4 % 1 == 0 end
    -- The live range is relative to the current pawn's baseline and is checked again by player.set.
    return kind == "jump" and value > 0 and value <= 3.4028234663852886e38
end

local function encode(values)
    if type(values) ~= "table" then return nil, "Expected Tuning settings." end
    local rows = {}
    for id, value in pairs(values) do
        local kind = kinds[id]
        if not valid(kind, value) then return nil, "Invalid Tuning setting: " .. tostring(id) end
        if value ~= false and not (kind == "speed" and value == 1) then
            rows[#rows+1] = id .. "=" .. (kind == "toggle" and "true" or ("%.17g"):format(value)) .. "\n"
        end
    end
    table.sort(rows)
    return table.concat(rows)
end

local function readSlot(path)
    local f, err, code = io.open(path, "rb")
    if not f then return {path=path, readError=code ~= 2 and err or nil} end
    local text, readError = f:read(maxSize + 1)
    f:close()
    if readError then return {path=path, readError=readError} end
    local bad = {path=path, invalid=true}
    if not text or #text > maxSize then return bad end
    local first, rows, last = text:match("^ZoneIndexerTuning 1 (%d+)\n(.*)end (%d+)\n$")
    if not first or first ~= last or #first > 14 or tonumber(first) < 1 then return bad end
    if rows ~= "" and rows:sub(-1) ~= "\n" then return bad end
    local values = {}
    for line in rows:gmatch("([^\n]*)\n") do
        local id, field = line:match("^([a-z_]+)=([^\n]+)$")
        local kind = kinds[id]
        local value
        if field == "true" then value = true
        elseif field and field:match("^%d[%d.eE+%-]*$") then value = tonumber(field) end
        if not valid(kind, value) or values[id] ~= nil or (kind == "speed" and value == 1) then return bad end
        values[id] = value
    end
    return {path=path, generation=tonumber(first), values=values}
end

local function slots()
    local root = os.getenv("LOCALAPPDATA")
    if not root or root == "" then return nil, nil, "LOCALAPPDATA is unavailable." end
    local prefix = root .. "/Stalker2/Saved/ZoneIndexer-Tuning-"
    local a, b = readSlot(prefix .. "A.ini"), readSlot(prefix .. "B.ini")
    if (b.generation or 0) > (a.generation or 0) then a, b = b, a end
    return a, b
end

function store.load()
    local newest, other, err = slots()
    if not newest then return {}, err end
    if newest.values then return newest.values end
    return {}, newest.readError or other.readError or ((newest.invalid or other.invalid) and "Invalid Tuning preferences." or nil)
end

function store.save(values)
    local rows, err = encode(values)
    if not rows then return nil, err end
    local newest, other, reason = slots()
    if not newest then return nil, reason end
    if newest.readError or other.readError then return nil, newest.readError or other.readError end
    if newest.values and rows == encode(newest.values) then return true end
    if not newest.values and rows == "" and not newest.invalid and not other.invalid then return true end
    local generation = (newest.generation or 0) + 1
    if generation > 99999999999999 then return nil, "Tuning generation limit reached." end
    local target = newest.generation and other.path or newest.path
    local f, openError = io.open(target, "wb")
    if not f then return nil, openError end
    local written, writeError = f:write(("ZoneIndexerTuning 1 %d\n%send %d\n"):format(generation, rows, generation))
    local closed, closeError = f:close()
    if not written or not closed then return nil, writeError or closeError end
    local checked = readSlot(target)
    if checked.generation ~= generation or encode(checked.values) ~= rows then
        return nil, checked.readError or "Could not verify saved Tuning preferences."
    end
    return true
end

return store
