package.path = "runtime/?.lua;" .. package.path
local store = require("tuning_store")
local open, getenv = io.open, os.getenv
local a, b = os.tmpname(), os.tmpname()
os.remove(a); os.remove(b)
local paths = {
    ["isolated-test/Stalker2/Saved/ZoneIndexer-Tuning-A.ini"]=a,
    ["isolated-test/Stalker2/Saved/ZoneIndexer-Tuning-B.ini"]=b,
}
local writes, interrupt = 0, false
os.getenv = function(key) assert(key == "LOCALAPPDATA"); return "isolated-test" end
io.open = function(path, mode)
    local real = assert(paths[path], "unexpected preference destination")
    if mode == "wb" then
        writes=writes+1
        if interrupt then
            local f=assert(open(real,"wb"))
            return {write=function(_, text) f:write(text:sub(1,-8)); return nil,"interrupted" end,
                close=function() return f:close() end}
        end
    end
    return open(real, mode)
end
local function directly(path, text)
    local f=assert(open(path, "wb")); assert(f:write(text)); assert(f:close())
end
local function run()
    assert(not next(store.load()) and store.save({no_spread=false, ads_time=1}) and writes==0)
    local settings={no_spread=true, god_mode=true, ads_time=.75, jump_height=910.125, equip_speed=1.75}
    assert(store.save(settings) and writes==1)
    local loaded=store.load()
    for key, value in pairs(settings) do assert(loaded[key]==value) end
    assert(store.save(loaded) and writes==1)
    settings.no_spread=false; settings.ads_time=1; settings.jump_height=1000
    assert(store.save(settings) and writes==2)
    loaded=store.load()
    assert(loaded.no_spread==nil and loaded.ads_time==nil and loaded.jump_height==1000)
    for _, bad in ipairs({{noclip=1}, {noclip="true"}, {full_heal=true}, {profile=true}, {reload_speed=1.2},
        {holster_speed=3}, {jump_height=0/0}, {jump_height=math.huge}, {jump_height=-1}, {jump_height=1e250}}) do
        assert(not store.save(bad) and writes==2)
    end
    interrupt=true
    local ok,err=store.save({noclip=true})
    assert(not ok and err=="interrupted" and store.load().jump_height==1000)
    interrupt=false
    for _, damaged in ipairs({
        "ZoneIndexerTuning 1 9\ngod_mode=true\n", "ZoneIndexerTuning 1 9\ngod_mode=true\nend 8\n",
        "ZoneIndexerTuning 1 9\nfull_heal=true\nend 9\n", "ZoneIndexerTuning 1 9\nads_time=0.7\nend 9\n",
        "ZoneIndexerTuning 1 9\ngod_mode=true\ngod_mode=true\nend 9\n",
        "ZoneIndexerTuning 1 9\njump_height=1e9000\nend 9\n",
        "ZoneIndexerTuning 1 9\njump_height=os.execute('bad')\nend 9\n", string.rep("x", 8192),
    }) do
        directly(a, damaged); assert(store.load().jump_height==1000)
    end
    assert(store.save({})); assert(not next(store.load()))
    assert(store.save({}) and writes==4)
    directly(a, "corrupt"); directly(b, "corrupt")
    local empty,reason=store.load(); assert(not next(empty) and reason)
    assert(store.save({}) and not next(store.load()))
    os.getenv=function() return nil end
    empty,reason=store.load(); assert(not next(empty) and reason)
    ok,err=store.save({noclip=true}); assert(not ok and err)
end
local ok, reason = xpcall(run, debug.traceback)
io.open, os.getenv = open, getenv
os.remove(a); os.remove(b)
assert(ok, reason)
print("tuning_store_test: bounded preference snapshots, corrupt and interrupted recovery, reset and no-op writes passed")
