local timing = {}

local function flag(path)
    local file = io.open(path, "r")
    if not file then return end
    local value = file:read("*l")
    file:close()
    return value
end

local source = debug.getinfo(1, "S").source
local folder = source:match("^@(.+[\\/])[^\\/]+$")
local enabled = folder and flag(folder .. "technician-timing.enabled") == "private technician timing"
    and flag("Z:/zi/zi-perf-private") == "isolated-perf"
local rows = enabled and {"clock_ms\tphase\telapsed_ms\n"} or nil

local function record(phase, started, ...)
    local us = math.floor((os.clock() - started) * 1000000 + .5)
    if rows and us > 2000 then rows[#rows+1] = ("%.3f\t%s\t%.3f\n"):format(started * 1000, phase, us / 1000) end
    return ...
end

function timing.measure(phase, fn, ...)
    if not rows then return fn(...) end
    return record(phase, os.clock(), fn(...))
end

-- The Technician clock calls this outside ExecuteInGameThread.
function timing.flush()
    if not rows or #rows == 0 then return end
    local file = io.open("Z:/zi/perf/technician-timing.tsv", "a")
    if not file then rows = nil return end
    file:write(table.concat(rows))
    file:close()
    rows = {}
end

return timing
