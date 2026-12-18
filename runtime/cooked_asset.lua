-- UE5.5's registry takes a package name and an export name. LoadAsset takes the package path.
local function resolve(path, registry)
    local object = StaticFindObject(path)
    if object and object:IsValid() then return object end
    local packageName, exportName = path:match("^(.+)%.([^./]+)$")
    if not packageName then return nil end
    registry = registry or StaticFindObject("/Script/AssetRegistry.Default__AssetRegistryHelpers")
    if registry and registry:IsValid() then
        local ok, asset = pcall(function()
            return registry:GetAsset({PackageName=FName(packageName), AssetName=FName(exportName)})
        end)
        if ok and asset and asset:IsValid() then return asset end
    end
    pcall(LoadAsset, packageName)
    object = StaticFindObject(path)
    if object and object:IsValid() then return object end
end

return resolve
