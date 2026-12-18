-- Run from the project root against the packaged Default-profile snapshot.
package.path = "runtime/?.lua;" .. package.path
local catalog = require("catalog")
local rows = {}
for _, row in ipairs(catalog.list()) do
    assert(not rows[row.sid], row.sid)
    rows[row.sid] = row
end
assert(rows.GunPM_HG.name == "PTM" and rows.GunAK74_ST.name == "AKM-74S")
assert(rows.GunPM_MagIncreased.subtype == "Magazine")
assert(rows.Gun_Zvirolov_SR.typeLabel == "Sniper rifle" and rows.GunAK74_ST.typeLabel == "Assault rifle")
assert(rows.GunBucket_PP.typeLabel == "SMG" and rows.GunRpg7_GL.typeLabel == "Launcher")
assert(rows.GunGlock17_HG.typeLabel == "Pistol" and rows.GunAKS74N_G2_ST.typeLabel == "Assault rifle")
assert(rows.A545D.typeLabel == "Standard" and rows.A545A.typeLabel == "Armor-piercing")
assert(rows.Bread.typeLabel == "Food" and rows.Medkit.typeLabel == "Medicine")
assert(rows.EArtifactFlash.typeLabel == "Common")
assert(rows.KpLootCaseMilitary.icon:match("CrateIPSF$"))
assert(rows.KpLootCaseMilitary.fallbackIcon:match("CaseISPF$"))
assert(rows.GunSVU_CQB_SP.fallbackIcon:match("T_inv_w_svu_body$"))
assert(not rows.KpWallet.fallbackIcon)
assert(rows.BanditBag.origin == "Backpacks")
assert(rows.GunAKS74N_G2_ST.kind == "weapon")
assert(catalog.fits("GunPM_HG", "GunPM_MagIncreased"))
assert(catalog.fits("GunUDP_HG", "GunUDP_MagIncreased"))
assert(not catalog.fits("GunUDP_HG", "GunPM_MagIncreased"))
assert(not catalog.fits("Missing", "GunPM_MagIncreased"))
assert(not rows.GuardGunPM_HG and not rows.Gun_SkifGun_HG and not rows.MoneyCommon)
-- Every row carries one of the six agreed families; origin keeps the real introducing source.
local families = {["Base Game"]=0, Preorder=0, Deluxe=0, Ultimate=0, ["Cost of Hope"]=0, ["Modded items"]=0}
for sid, row in pairs(rows) do
    assert(families[row.family], sid .. " has family " .. tostring(row.family))
    families[row.family] = families[row.family] + 1
    assert(type(row.origin) == "string" and row.origin ~= "", sid)
end
for name, count in pairs(families) do assert(count > 0, name .. " is empty") end
assert(rows.A012A.family == "Base Game" and rows.A012A.origin == "Base Game")
assert(rows.Gun_Veteran_AR.family == "Preorder" and rows.Zorya_Tourist_Armor.family == "Preorder")
assert(rows.Gun_Gabion_AR.family == "Deluxe" and rows.HeavyAnomaly_SIRCA_Armor.family == "Deluxe")
assert(rows.Gun_Margach_SG.family == "Ultimate" and rows.HeavyExoskeleton_Varta_Armor.family == "Ultimate")
assert(rows.GunSVU_CQB_SP.family == "Cost of Hope" and rows.GunSVU_CQB_SP.origin == "DLC1")
-- A mod that patches an official item does not take it over; a mod's own item is modded and keeps its creator.
assert(rows.Gun_Cavalier_SR.family == "Base Game")
assert(rows.BanditBag.family == "Modded items" and rows.BanditBag.origin == "Backpacks")
print("catalog: profile IDs, language, accessory types, disjoint fits, exclusions and source families passed")
