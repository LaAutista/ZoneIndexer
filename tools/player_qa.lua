-- QA only, never packaged. Opens runtime/player.lua's reviewed allowlist for the probe and the tests,
-- from outside the module: the shipped module itself has no bypass.
--     local close = require("player_qa")(player)   -- every candidate reachable
--     close()                                       -- allowlist back to what shipped
local CANDIDATES = {"max_health", "stamina_capacity", "jump_height", "full_heal", "clear_radiation",
    "clear_bleeding", "refill_stamina"}

local function allowlist(fn, seen)
    for i = 1, math.huge do
        local name, value = debug.getupvalue(fn, i)
        if not name then return nil end
        if name == "ALLOW" then return value end
        if type(value) == "function" and not seen[value] then
            seen[value] = true
            local found = allowlist(value, seen)
            if found then return found end
        end
    end
end

return function(player)
    local allow = assert(allowlist(player.snapshot, {}), "player.lua has no ALLOW upvalue")
    local shipped = {}
    for id, on in pairs(allow) do shipped[id] = on end
    for _, id in ipairs(CANDIDATES) do allow[id] = true end
    return function()
        for id in pairs(allow) do allow[id] = nil end
        for id, on in pairs(shipped) do allow[id] = on end
    end
end
