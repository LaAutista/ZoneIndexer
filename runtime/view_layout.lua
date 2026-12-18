-- Geometry is in logical UMG units. The viewport scale already includes the game's DPI curve.
local M = {}
function M.viewport(pixels, dpi)
    assert(dpi > 0 and pixels.X > 0 and pixels.Y > 0, "Viewport is unavailable")
    local w, h = pixels.X / dpi, pixels.Y / dpi
    local scale = math.min(w / 1250, h / 700)
    local width, height = math.min(w / scale * .94, 1450), h / scale * .96
    return { scale = scale, width = width, height = height,
        x = (w / scale - width) / 2, y = (h / scale - height) / 2 }
end

function M.rows(count, offset, height, rowHeight)
    local maxOffset = math.max(0, count * rowHeight - height)
    local start = math.floor(math.min(math.max(0, offset), maxOffset) / rowHeight) + 1
    return start, math.min(count, start + math.ceil(height / rowHeight)), maxOffset
end

-- Keep two cards together when both their logical text width and the rendered
-- space permit it. Small output surfaces use one column and vertical scrolling.
function M.tuningColumns(width, pixelsPerUnit)
    return width >= 680 and width*pixelsPerUnit >= 1050 and 2 or 1
end

local remaster = "/Game/GameLite/FPS_Game/UIRemaster/"
local badges = remaster .. "UITextures/PDA/Rewards2/T_reward_icon_"
M.font = remaster .. "Fonts/Oswald.Oswald"
local function texture(path)
    return path .. "." .. path:match("[^/]+$")
end
M.icons = {
    ["All Items"] = texture(remaster .. "UITextures/PDA/Notes/T_all_category_ico"),
    Weapons = texture(badges .. "weapon"),
    Attachments = "/Slate/ZoneIndexer/AttachmentScope.png",
    Armor = texture(badges .. "armor"),
    Ammo = texture(badges .. "ammo"),
    Consumables = texture(badges .. "medecine"),
    Artifacts = texture(badges .. "artifact"),
    Equipment = texture(badges .. "detector"),
    Miscellaneous = texture(badges .. "random"),
}
local function uiIcon(path) return texture(remaster .. "UITextures/" .. path) end
local function statIcon(name) return uiIcon("Inventory/Tooltip/Icons/"..name) end
M.tuningIcons = {
    Overview=M.icons["All Items"],
    Cheats=statIcon("T_Icon_Invulnerability"),
    Player=uiIcon("WorldMap/T_player_marker"),
    Combat=statIcon("T_Icon_Accurancy"),
    ["Weapons & Ballistics"]=uiIcon("HUD/Ammo/AmmoTypeIcons/T_Icon_AmmoType_Default"),
    NPCs=uiIcon("Dialogue/ImportantAnswerIcons/T_choice_logo_stalker_w"),
    Mutants=uiIcon("PDA/Stats/Icons/T_PDA_Icon_Headshot"),
    Economy=uiIcon("Dialogue/AnswerIcons/T_Dialogue_Action_ICO_Money"),
    Inventory=uiIcon("Dialogue/AnswerIcons/T_Dialogue_Action_ICO_Item"),
    World=uiIcon("Dialogue/AnswerIcons/T_Dialogue_Action_ICO_TravelToPoint"),
    ["Input & Keybindings"]=uiIcon("HintV2/Windows/T_Enter_button"),
}
M.controlIcons = {
    max_health=statIcon("T_Icon_HP"), stamina_capacity=statIcon("T_QS_Icon_Stamina"),
    full_heal=statIcon("T_Icon_HPRegen"), refill_stamina=statIcon("T_Icon_EnergyRegen"),
    clear_radiation=statIcon("T_Icon_Radiation"), clear_bleeding=statIcon("T_Icon_Bleeding"),
    jump_height=uiIcon("Inventory/Tooltip/TooltipV3/artifact_tooltip/T_arrow_up_1"),
    reload_speed=M.tuningIcons["Weapons & Ballistics"],
    ads_time=statIcon("T_Icon_Accurancy"),
    equip_speed=statIcon("T_Icon_Handling"),
    holster_speed=statIcon("T_Icon_Handling"),
}
return M
