local data = require("data.items")
local resolve = require("cooked_asset")
local catalog = {}
local baseRows, baseFits, cachedRows = {}, {}, {}
local legacyAkType
local function ownedIcon(row)
    return type(row.icon) == "string" and row.icon:match("^/ReArmament/")
end
local function rearmamentRow(row)
    -- Fluorine can label the source after a user-renamed mod folder.
    return row.origin == "ReArmament" or (ownedIcon(row) and row.sid:match("^GunRA_"))
end
for _, row in ipairs(data.items) do
    if row.sid == "GunAK74_ST" then legacyAkType = row.typeLabel end
    if rearmamentRow(row) then
        cachedRows[#cachedRows+1] = row
    else
        baseRows[#baseRows+1] = row
        baseFits[row.sid] = data.fits[row.sid]
    end
end

local function copyRow(row)
    local copy = {}
    for key, value in pairs(row) do copy[key] = value end
    return copy
end

local activeFits = {}
function catalog.list()
    -- A profile snapshot can outlive its enabled ReArmament package.
    local ok, source = pcall(require, "ReArmamentCatalog")
    if not (ok and type(source) == "table" and type(source.items) == "table" and type(source.fits) == "table") then
        source = {items=cachedRows, fits=data.fits}
    end
    activeFits = {}
    local itemIcons = type(source.itemIcons) == "table" and source.itemIcons or {}
    if #source.items == 0 and next(itemIcons) == nil then return baseRows end
    local rows = table.move(baseRows, 1, #baseRows, 1, {})
    for i, original in ipairs(baseRows) do
        local path = itemIcons[original.sid]
        if type(path) == "string" and path:match("^/ReArmament/") then
            local okIcon, texture = pcall(resolve, path)
            if okIcon and texture then
                local presented = copyRow(original)
                local name = type(source.itemNames) == "table" and source.itemNames[original.sid]
                if type(name) == "string" and name ~= "" then
                    presented.name = name
                elseif original.sid == "A545D" then
                    presented.name = "5.45x39mm FMJ (Wolf, 60 gr)"
                end
                presented.searchAlias = ("ReArmament " .. original.name):lower()
                presented.origin, presented.family = "ReArmament", "Modded items"
                presented.icon, presented.fallbackIcon = path, original.icon
                rows[i] = presented
            end
        end
    end
    for _, row in ipairs(source.items) do
        if rearmamentRow(row) and ownedIcon(row) then
            local loaded, icon = pcall(resolve, row.icon)
            if loaded and icon then
                local presented = row
                -- The first beta sidecar predates type labels; both its source CFGs inherit GunAK74_ST.
                if row.sid == "GunRA_AK74_ST" and not row.typeLabel then
                    presented = copyRow(row)
                    presented.typeLabel = legacyAkType
                end
                rows[#rows+1] = presented
                activeFits[row.sid] = source.fits[row.sid]
            end
        end
    end
    return rows
end

function catalog.fits(weaponSid, attachmentSid)
    local compatible = activeFits[weaponSid] or baseFits[weaponSid]
    return compatible ~= nil and compatible[attachmentSid] == true
end

return catalog
