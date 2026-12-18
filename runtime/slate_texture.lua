-- Slate artwork is shipped as PNG data inside the mounted Content tree.
return function(controller, relative)
    local system = StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    local renderer = StaticFindObject("/Script/Engine.Default__KismetRenderingLibrary")
    if not (system and system:IsValid() and renderer and renderer:IsValid()) then return nil end
    local content = system:GetProjectContentDirectory()
    if type(content) ~= "string" then content = content:ToString() end
    return renderer:ImportFileAsTexture2D(controller, content:gsub("[/\\]+$", "") .. "/Slate/" .. relative)
end
