-- In CI the optional module is represented by one real-shaped row. With a staged
-- ReArmament build, pass its shared Lua file to exercise the actual generated data.
package.path = "runtime/?.lua;" .. package.path
local base = require("data.items")
local sid = "GunRA_AK74_ST"
local donor = "GunAK74_ST"
local name, icon = "AK-74", "/ReArmament/Weapons/AK74/Textures/T_RA_AK74_Inventory.T_RA_AK74_Inventory"
local data = arg[1] and assert(loadfile(arg[1]))() or {
    items={{sid=sid, name=name, origin="ReArmament", family="Modded items", icon=icon,
            category="Weapons", kind="weapon", weight=3.3}},
    fits={[sid]={RU_X4Scope_1=true, RU_Silen_2=true}},
}
local ammoIcon = "/ReArmament/Ammo/545x39/Textures/T_RA_545_Inventory.T_RA_545_Inventory"
local natoIcon = "/ReArmament/Ammo/556x45/Textures/T_RA_556_Inventory.T_RA_556_Inventory"
local natoName = "5.56x45mm FMJ-BT (PMC X-TAC, 55 gr)"
if not arg[1] then
    data.itemIcons = {A545D=ammoIcon, A556D=natoIcon}
    data.itemNames = {A556D=natoName}
end
local function checkAmmo(catalog, expected)
    local count,found = 0
    for _,item in ipairs(catalog.list()) do
        if item.sid == "A545D" then
            count,found = count+1,item
        elseif item.sid == "A545A" or item.sid == "A545E" then
            assert(item.icon:sub(1,6) == "/Game/")
        end
    end
    assert(count == 1 and found.category == "Ammo")
    assert((found.icon == ammoIcon) == expected)
    if expected then
        assert(found.name == "5.45x39mm FMJ (Wolf, 60 gr)")
        assert(found.origin == "ReArmament" and found.family == "Modded items")
        assert(found.fallbackIcon:sub(1,6) == "/Game/")
    else
        assert(found.name == "5.45x39mm PS" and found.origin == "Base Game" and found.family == "Base Game")
    end
end
local row = assert(data.items[1])
assert(row.sid == sid and row.name ~= sid and row.icon == icon)
local cached = {sid=sid, name="Stale name", icon=row.icon, origin="Renamed ReArmament folder",
                family="Modded items", kind="weapon", category="Weapons"}
table.insert(base.items,cached)
base.fits[sid] = {GunPM_MagIncreased=true}
local mounted = false
local received = {}
local mountedIcons = {[row.icon]=true}
for _, path in pairs(data.itemIcons or {}) do mountedIcons[path] = true end
StaticFindObject = function(path)
    if mounted and mountedIcons[path] then return {IsValid=function() return true end} end
end
local catalog = require("catalog")
local Browser = require("browser")
local inv = {spawn=function(...)
    received = {...}
    return true
end}
local function browse()
    local browser = Browser.new(catalog, inv)
    browser:act("category", "Weapons")
    browser:act("mode", "exact")
    browser:act("query", sid)
    return browser
end

-- Absent plugin, including a stale row in a pre-generated Default snapshot.
checkAmmo(catalog,false)
local b = browse()
assert(#b.items == 0 and not catalog.fits(sid, "GunPM_MagIncreased"))
mounted = true
b = browse()
assert(#b.items == 1 and b.selected.origin == cached.origin)
mounted = false
package.preload.ReArmamentCatalog = function() return data end
b = browse()
assert(#b.items == 0 and not catalog.fits(sid, "RU_X4Scope_1"))
assert(catalog.fits(donor, "RU_X4Scope_1"))

-- Mounted package: Search and Spawn follow native entry points, fit list uses
-- the new weapon's table even if the donor or a stale snapshot disagrees.
mounted = true
checkAmmo(catalog,data.itemIcons ~= nil)
local nato = Browser.new(catalog, inv)
nato:act("category", "Ammo")
nato:act("query", "PMC X-TAC")
if data.itemIcons and data.itemIcons.A556D then
    assert(#nato.items == 1 and nato.selected.name == natoName and nato.selected.sid == "A556D")
    nato:act("spawn")
    assert(received[1] == "A556D" and received[2] == 1)
else
    assert(#nato.items == 0)
end
local ammoBrowser = Browser.new(catalog, inv)
ammoBrowser:act("category", "Ammo")
ammoBrowser:act("source", "Base Game")
ammoBrowser:act("modSource", "ReArmament")
for _, text in ipairs({"Wolf", "FMJ", "60 gr", "Armament", "ReArmament", "5.45", "5.45x39mm PS"}) do
    ammoBrowser:act("query", text)
    local matches = {}
    for _, item in ipairs(ammoBrowser.items) do matches[item.sid] = true end
    assert(matches.A545D, text)
    local shared = text == "FMJ" or text == "Armament" or text == "ReArmament"
    local alsoNato = shared and data.itemIcons and data.itemIcons.A556D
    local expected = alsoNato and 2 or 1
    for other, label in pairs(data.itemNames or {}) do
        if other ~= "A545D" and other ~= "A556D" then
            local allModAmmo = text == "Armament" or text == "ReArmament"
            if allModAmmo or label:lower():find(text:lower(),1,true) then
                assert(matches[other], other .. " missing for " .. text)
                expected = expected + 1
            end
        end
    end
    assert(#ammoBrowser.items == expected, text)
    if alsoNato then assert(matches.A556D, text) end
end
for other, label in pairs(data.itemNames or {}) do
    ammoBrowser:act("query", label)
    assert(#ammoBrowser.items == 1 and ammoBrowser.selected.sid == other)
    ammoBrowser:act("spawn")
    assert(received[1] == other and received[2] == 1)
end
ammoBrowser:act("mode", "exact")
ammoBrowser:act("query", "A545D")
assert(#ammoBrowser.items == 1 and ammoBrowser.selected.sid == "A545D")
ammoBrowser:act("quantity", 5)
ammoBrowser:act("spawn")
assert(received[1] == "A545D" and received[2] == 5)
b = browse()
assert(#b.items == 1 and b.selected.name == row.name and b.selected.origin == "ReArmament")
assert(b.selected.typeLabel == (row.typeLabel or "Assault rifle"))
b:act("spawn")
assert(received[1] == sid and received[2] == 1 and received[3] == 100)
b:act("mode", "contains")
b:act("query", row.name:lower())
assert(b.knownMods.ReArmament)
b:act("modSource", "ReArmament")
assert(#b.items == 1 and b.items[1].sid == sid)
b:act("source", "Modded items")
assert(#b.items == 0)
b:act("source", "Modded items")
b:act("modSource", "")
b:act("select", sid)
b:act("attachments")
assert(b.onlyFits and b.weapon.sid == sid and #b.items >= 2)
local found = {}
for _, item in ipairs(b.items) do
    assert(data.fits[sid][item.sid], item.sid)
    found[item.sid] = true
end
assert(found.RU_X4Scope_1 and found.RU_Silen_2 and not found.GunPM_MagIncreased and not found.RU_SinMuz_2)
assert(not catalog.fits(sid,"GunPM_MagIncreased"))
mounted = false
checkAmmo(catalog,false)
assert(#browse().items == 0 and not catalog.fits(sid,"RU_X4Scope_1"))
print("ReArmament optional catalog, exact/name search, spawn SID and weapon-specific attachment filtering passed")
