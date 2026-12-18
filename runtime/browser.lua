local Browser = {}
Browser.__index = Browser

local categories = {
    "All Items", "Weapons", "Armor", "Ammo", "Consumables", "Artifacts",
    "Attachments", "Equipment",
}
local allTypes = "All types"
local attachmentLabels = {
    Scope="Optics", Silencer="Suppressors", Magazine="Magazines", Muzzle="Muzzle devices",
    Grip="Grips", Lasersight="Laser sights", LaserSight="Laser sights", WeaponFlashlight="Weapon lights",
    GrenadeLauncher="Grenade launchers", Shotgun="Underbarrel shotguns", FlashSuppressor="Flash hiders",
    IronSight="Iron sights", PlankScope="Scope rails", Stock="Stocks", Buttstock="Stocks",
}
local function attachmentType(row)
    return attachmentLabels[row.subtype] or row.subtype or "Other attachments"
end
local rarityRank = {Common=1, Uncommon=2, Rare=3, Epic=4}
function Browser.columnValue(row, category)
    if category == "All Items" then return row.category end
    if row.category == "Attachments" then return attachmentType(row) end
    return row.typeLabel or "Unspecified"
end
local function nameLess(a,b)
    local x,y = a.name:lower(),b.name:lower()
    if x == y then return a.sid < b.sid end
    return x < y
end
local families = {"Base Game", "Preorder", "Deluxe", "Ultimate", "Cost of Hope", "Modded items"}
local function family(row)
    if row.family then return row.family end
    -- Older generated catalogs used the retail depot name for Cost of Hope.
    if row.origin == "DLC1" then return "Cost of Hope" end
    return (row.origin == nil or row.origin == "Base Game") and "Base Game" or "Modded items"
end
local cheatRows = {
    {"god_mode", "God Mode"}, {"noclip", "Noclip"}, {"no_recoil", "No Recoil"},
    {"no_spread", "No Spread"}, {"no_hunger", "No Hunger"},
    {"no_thirst", "No Thirst"}, {"no_radiation", "No Radiation"},
}
local tuningSections = {
    "Overview", "Cheats", "Player", "Combat", "Weapons & Ballistics", "NPCs",
    "Mutants", "Economy", "Inventory", "World", "Input & Keybindings",
}
local weatherPresets = {{"clear","Clear"}, {"cloudy","Cloudy"}, {"fog","Fog"}, {"rain","Rain"}}
local timePresets = {0, 3, 6, 9, 12, 15, 18, 21}
local function draft(category)
    return {category=category, query="", mode="contains", condition=100}
end
local function integer(value, lo, hi)
    return type(value) == "number" and value >= lo and value <= hi and value == math.floor(value)
end
function Browser.new(catalog, inventory, cheats, player, deps)
    local self = setmetatable({
        catalog=catalog, inventory=inventory, cheats=cheats, player=player, deps=deps, tuningSection="Player", bySid={}, weapons={},
        categories={}, rows={}, page="browse", browse=draft("All Items"), quantity=1,
        enabledFamilies={}, modSources={}, knownMods={}, modSource="", sourceRevision=0,
        attachments=draft("Attachments"), filter="all", onlyFits=false, attachmentType=allTypes,
        attachmentTypes={"Stocks"}, knownTypes={[allTypes]=true, Stocks=true},
    }, Browser)
    for _, name in ipairs(families) do self.enabledFamilies[name] = true end
    local known = {}
    for _, category in ipairs(categories) do
        self.categories[#self.categories+1] = category
        known[category] = true
    end
    for _, row in ipairs(catalog.list()) do
        self.rows[#self.rows+1] = row
        self.bySid[row.sid] = row
        if row.category == "Attachments" then
            local label = attachmentType(row)
            if not self.knownTypes[label] then
                self.knownTypes[label] = true
                self.attachmentTypes[#self.attachmentTypes+1] = label
            end
        end
        if family(row) == "Modded items" and row.origin and not self.knownMods[row.origin] then
            self.knownMods[row.origin] = true
            self.modSources[#self.modSources+1] = row.origin
        end
        if not known[row.category] then
            known[row.category] = true
            self.categories[#self.categories+1] = row.category
        end
    end
    table.sort(self.attachmentTypes)
    table.insert(self.attachmentTypes,1,allTypes)
    table.sort(self.modSources)
    table.sort(self.rows, nameLess)
    for _, row in ipairs(self.rows) do
        if row.kind == "weapon" then self.weapons[#self.weapons+1] = row end
    end
    self:filterRows()
    return self
end
function Browser:active()
    return self.page == "attachments" and self.attachments or self.browse
end
function Browser:sourceFilters()
    if self.page == "attachments" and self.attachmentSources then return self.attachmentSources end
    return self
end
function Browser:allAttachmentSources()
    local enabled = {}
    for _, name in ipairs(families) do enabled[name] = true end
    self.attachmentSources = {enabledFamilies=enabled, modSource=""}
    self.sourceRevision = self.sourceRevision + 1
end
function Browser:filterRows()
    local d = self:active()
    local filters = self:sourceFilters()
    local q = d.query:lower()
    local items, selected = {}, nil
    for _, row in ipairs(self.rows) do
        local source = family(row)
        local sourceOK = filters.enabledFamilies[source] and
            (source ~= "Modded items" or filters.modSource == "" or filters.modSource == row.origin)
        local categoryOK = d.category == "All Items" or d.category == row.category
        if self.page == "attachments" then
            categoryOK = row.category == "Attachments"
                and (self.attachmentType == allTypes or self.attachmentType == attachmentType(row))
                and (self.filter == "all" or row.kind == "weapon_attachment")
                and (not self.onlyFits or (self.weapon and self.catalog.fits(self.weapon.sid, row.sid)))
        end
        local match = q == "" or (d.mode == "exact" and q == row.sid:lower())
            or (d.mode == "contains" and (row.name:lower():find(q,1,true) or row.sid:lower():find(q,1,true)
                or (row.searchAlias and row.searchAlias:find(q,1,true))))
        if sourceOK and categoryOK and match then
            items[#items+1] = row
            if row.sid == d.sid then selected = row end
        end
    end
    if d.sortDirection then
        table.sort(items, function(a,b)
            local x,y = Browser.columnValue(a,d.category),Browser.columnValue(b,d.category)
            if x == y then return nameLess(a,b) end
            if x == "Unspecified" then return false end
            if y == "Unspecified" then return true end
            if d.category == "Artifacts" then
                local rx,ry = rarityRank[x] or math.huge,rarityRank[y] or math.huge
                if rx ~= ry then x,y = rx,ry end
            end
            if d.sortDirection == "desc" then return x > y end
            return x < y
        end)
    end
    self.items = items
    self.selected = selected or items[1]
    d.sid = self.selected and self.selected.sid
    self.quantity = 1
end
function Browser:cheatEnabled(id)
    return self.cheats.get(id) or (self.deps and self.deps.pendingCheat and self.deps.pendingCheat(id)) or false
end
function Browser:remember(id, value)
    if not self.deps or not self.deps.remember then return end
    local saved, reason = self.deps.remember(id, value)
    if not saved then self.error = reason end
end
function Browser:canSpawnFitting()
    return self.page == "attachments" and self.onlyFits and self.weapon ~= nil and #self.items > 0
end

function Browser:spawnFitting()
    local spawn=self.inventory.batchSpawner()
    local seen, spawned, refused, partial, unverified = {}, 0, 0, 0, 0
    for _, row in ipairs(self.items) do
        local key = row.sid:lower()
        if not seen[key] then
            seen[key] = true
            local ok, _, added = spawn(row.sid, self.quantity, 100, row.pickupSwitch,
                spawned + partial > 0)
            if ok then spawned = spawned + 1
            elseif added == nil then unverified = unverified + 1
            elseif added > 0 then partial = partial + 1
            else refused = refused + 1 end
        end
    end
    self.notice = ("%d SIDs spawned, %d refused."):format(spawned, refused)
    if partial > 0 then self.notice = self.notice .. (" %d partial."):format(partial) end
    if unverified > 0 then self.notice = self.notice .. (" %d unverified."):format(unverified) end
end

function Browser:snapshot()
    local d = self:active()
    local filters = self:sourceFilters()
    local cheats = {}
    if self.page == "cheats" then
        for _, row in ipairs(cheatRows) do
            cheats[#cheats+1] = {id=row[1], label=row[2], enabled=self:cheatEnabled(row[1]) == true}
        end
    end
    return {
        page=self.page, categories=self.categories, category=d.category, query=d.query, mode=d.mode,
        families=families, enabledFamilies=filters.enabledFamilies, modSources=self.modSources,
        modSource=filters.modSource, sourceRevision=self.sourceRevision,
        selected=self.selected, items=self.items, weapons=self.weapons, weapon=self.weapon,
        attachmentTypes=self.attachmentTypes, attachmentType=self.attachmentType,
        filter=self.filter, onlyFits=self.onlyFits, quantity=self.quantity, condition=d.condition, sortDirection=d.sortDirection,
        fitsSelected=self.page == "attachments" and self.weapon ~= nil and self.selected ~= nil
            and self.catalog.fits(self.weapon.sid,self.selected.sid),
        conditionAvailable=self.selected and (self.selected.kind == "weapon" or self.selected.category == "Armor"),
        cheats=cheats, error=self.error, notice=self.notice, spawnFitting=self:canSpawnFitting(),
        tuningSections=tuningSections, tuningSection=self.tuningSection, weatherPresets=weatherPresets,
        timePresets=timePresets,
        playerControls=self.page=="tuning" and self.tuningSection=="Player" and self.player and self.player.snapshot() or {},
        weaponControls=self.page=="tuning" and self.tuningSection=="Weapons & Ballistics" and self.deps
            and self.deps.weaponControls() or {},
    }
end
function Browser:act(action, value)
    local d = self:active()
    local filters = self:sourceFilters()
    self.error, self.notice = nil, nil
    if action == "tab" and value == "tuning" then
        self.page = self.tuningSection == "Cheats" and "cheats" or "tuning"
        return
    elseif action == "tuning_section" and (self.page=="tuning" or self.page=="cheats") then
        for _,section in ipairs(tuningSections) do
            if section==value then
                self.tuningSection=section
                self.page=section=="Cheats" and "cheats" or "tuning"
                break
            end
        end
        return
    elseif (action == "tab" and value == "browse") or action == "back" then
        self.page = "browse"
    elseif self.page == "tuning" then
        if self.tuningSection == "Player" and self.player then
            local ok, reason, isDefault
            if action == "player_set" and type(value) == "table" then
                ok, reason, isDefault = self.player.set(value.id,value.value)
                if ok then self:remember(value.id, not isDefault and value.value or nil) end
            elseif action == "player_reset" then
                ok, reason = self.player.resetOne(value)
                if ok then self:remember(value, nil) end
            elseif action == "player_action" then
                ok, reason = self.player.act(value)
            else
                return
            end
            if not ok then self.error = reason or "Player control unavailable." end
        elseif self.tuningSection=="Weapons & Ballistics" and self.deps then
            local ok,reason
            if action=="weapon_set" and type(value)=="table" then
                ok,reason=self.deps.weapon_set(value.id,value.value)
                if ok then self:remember(value.id, value.value ~= 1 and value.value or nil) end
            elseif action=="weapon_reset" and type(value)=="string" then
                ok,reason=self.deps.weapon_reset(value)
                if ok then self:remember(value, nil) end
            else
                return
            end
            if not ok then self.error=reason or "Weapon control unavailable." end
        elseif self.tuningSection=="World" and self.deps then
            local ok, reason
            if action=="weather_force" and self.deps.weather_force then
                ok, reason = self.deps.weather_force(value)
                if ok then
                    for _, preset in ipairs(weatherPresets) do
                        if preset[1] == value then self.notice = "Requested weather: " .. preset[2] .. "." end
                    end
                end
            elseif action=="weather_lock" and type(value)=="boolean" and self.deps.weather_lock then
                ok, reason = self.deps.weather_lock(value)
                if ok then self.notice = value and "Requested weather hold." or "Requested dynamic weather." end
            elseif action=="time_set" and self.deps.time_set then
                ok, reason = self.deps.time_set(value)
                if ok then self.notice = ("Requested time of day: %02d:00."):format(value) end
            else
                return
            end
            if not ok then self.error = reason or "World control unavailable." end
        end
        return
    elseif action == "source" and self.page ~= "cheats" and filters.enabledFamilies[value] ~= nil then
        filters.enabledFamilies[value] = not filters.enabledFamilies[value]
        self.sourceRevision = self.sourceRevision + 1
    elseif action == "modSource" and self.page ~= "cheats" and filters.enabledFamilies["Modded items"]
        and (value == "" or self.knownMods[value]) then
        filters.modSource = value
        self.sourceRevision = self.sourceRevision + 1
    elseif action == "category" then
        local found = false
        for _,c in ipairs(self.categories) do if c == value then found = true break end end
        if not found then return end
        if value == "Attachments" then
            if self.page ~= "attachments" then self.attachmentSources = nil end
            if self.selected and self.selected.kind == "weapon" then self.weapon = self.selected end
            self.page = "attachments"
        else
            self.page, self.browse.category = "browse", value
        end
    elseif action == "attachments" and self.selected and self.selected.kind == "weapon" then
        self.weapon = self.selected
        self:allAttachmentSources()
        self.page, self.filter, self.onlyFits = "attachments", "weapon", true
        self.attachments.query, self.attachments.mode, self.attachmentType = "", "contains", allTypes
    elseif action == "sortType" and (self.page == "browse" or self.page == "attachments") then
        d.sortDirection = d.sortDirection == "asc" and "desc" or "asc"
    elseif action == "query" and type(value) == "string" then
        d.query = value
    elseif action == "mode" and (value == "contains" or value == "exact") then
        d.mode = value
    elseif action == "attachmentType" and self.page == "attachments" and self.knownTypes[value] then
        self.attachmentType = value
    elseif action == "filter" and (value == "all" or value == "weapon") then
        self.filter = value
    elseif action == "weapon" and self.bySid[value] and self.bySid[value].kind == "weapon" then
        self.weapon = self.bySid[value]
        if self.onlyFits then self:allAttachmentSources() end
    elseif action == "onlyFits" and type(value) == "boolean" then
        if value and not self.onlyFits then self:allAttachmentSources() end
        self.onlyFits = value
        if value and not self.weapon then self.weapon = self.weapons[1] end
    elseif action == "select" then
        for _, row in ipairs(self.items) do
            if row.sid == value then
                if row ~= self.selected then self.quantity = 1 end
                self.selected, d.sid = row, row.sid
                break
            end
        end
        return
    elseif action == "quantity" and integer(value,1,999) then
        self.quantity = value
        return
    elseif action == "condition" and integer(value,1,100) then
        d.condition = value
        return
    elseif action == "spawn_fitting" and self:canSpawnFitting() then
        self:spawnFitting()
        return
    elseif action == "spawn" and self.page ~= "cheats" and self.selected then
        local conditioned = self.selected.kind == "weapon" or self.selected.category == "Armor"
        local quantity = self.quantity
        self.quantity = 1
        local ok, err, added = self.inventory.spawn(self.selected.sid, quantity,
            conditioned and d.condition or 100, self.selected.pickupSwitch)
        if not ok then
            self.error = added and added > 0 and ("Added %d of %d."):format(added, quantity)
                or err or "Inventory unavailable."
        end
        return
    elseif action == "cheat" and self.page == "cheats" then
        for _, row in ipairs(cheatRows) do
            if row[1] == value then
                local enable = not self:cheatEnabled(value)
                local ok, err = self.cheats.set(value, enable)
                if ok then self:remember(value, enable or nil) end
                if not ok then
                    self.error = err or "Cheat unavailable."
                elseif err and err:find("unconfirmed",1,true) then
                    print("[ZoneIndexer] " .. row[2] .. ": " .. err .. "\n")
                end
                break
            end
        end
        return
    else
        return
    end
    self:filterRows()
end
return Browser
