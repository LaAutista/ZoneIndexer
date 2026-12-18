local function check(armed, private)
    local writes, tick, reads = {}, 0, 0
    local env=setmetatable({io={},os={clock=function() return tick end}}, {__index=_G})
    env.io.open=function(path,mode)
        if mode=="r" then
            reads=reads+1
            if path=="runtime/technician-timing.enabled" and armed then
                return {read=function() return "private technician timing" end,close=function() end}
            end
            if path=="Z:/zi/zi-perf-private" and private then
                return {read=function() return "isolated-perf" end,close=function() end}
            end
            return nil
        end
        assert(mode=="a" and path=="Z:/zi/perf/technician-timing.tsv")
        return {write=function(_,s) writes[#writes+1]=s end,close=function() end}
    end
    local timing=assert(loadfile("runtime/technician_timing.lua","t",env))()
    local a,b,c=timing.measure("exact",function() tick=.002; return nil,"pending",42 end)
    assert(a==nil and b=="pending" and c==42)
    assert(timing.measure("slow",function() tick=.005; return true end))
    tick=.101; timing.measure("exact_again",function() tick=.103 end)
    assert(#writes==0)
    timing.flush(); timing.flush()
    if armed and private then
        assert(#writes==1 and writes[1]=="clock_ms\tphase\telapsed_ms\n2.000\tslow\t3.000\n")
    else
        assert(#writes==0)
    end
    assert(reads==(armed and 2 or 1))
end
check(false,false)
check(true,false)
check(true,true)
print("technician_timing_test: private opt-in, threshold and buffered writes passed")
