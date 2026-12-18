-- Run from the project root: lua tests/native_test.lua
package.path = "runtime/?.lua;" .. package.path
local native = require("native")

local ev, closed, session_cb, opts
local function driver()
    return {
        open_stash = function() ev[#ev + 1] = "stash"; return true, "opened" end,
        open_technician = function() ev[#ev + 1] = "tech"; return true, "opened" end,
        disposal_create = function()
            if opts.no_create then return nil, "no container" end
            ev[#ev + 1] = "create"; return { id = #ev }
        end,
        disposal_open = function(c, on_closed)
            if opts.no_open then return false, "invisible" end
            closed = on_closed; ev[#ev + 1] = "open"
            if opts.sync_close then on_closed(true) end -- the game reports a close before open returns
            return not opts.late_fail
        end,
        disposal_items = function(c)
            if opts.no_items then return nil, "unreadable" end
            return opts.items
        end,
        disposal_delete = function(c, items)
            if opts.no_delete then return false, "refused" end
            ev[#ev + 1] = "delete:" .. table.concat(items, ","); return true
        end,
        disposal_discard = function(c)
            ev[#ev + 1] = "discard"
            if opts.no_discard then return false, "refused" end
        end,
        on_session_change = function(cb) session_cb = cb end,
    }
end
local function fresh(o) ev, closed, opts = {}, nil, o or {}; opts.items = opts.items or { "a", "b" }; native.bind(driver()) end
local function has(s, n) local c = 0; for _, e in ipairs(ev) do if e:find(s, 1, true) then c = c + 1 end end return c >= (n or 1) end

-- no driver, unknown action, plain handoffs
native.bind(nil); assert(native.open("stash") == false)
fresh(); assert(native.open("shop") == false)
assert(native.open("stash") and native.open("technician") and has("stash") and has("tech"))

-- missing entry points report the spec's unavailable text
native.bind({}); local ok, reason = native.open("stash"); assert(not ok and reason == "Skif's Stash unavailable")
ok, reason = native.open("disposal"); assert(not ok and reason == "Disposal unavailable")

-- genuine close deletes exactly what remained, once
fresh(); assert(native.open("disposal"))
closed(true); assert(has("delete:a,b"))
local n = #ev; closed(true); assert(#ev == n)

-- an empty bin deletes nothing but is still cleaned up through the same call
fresh({ items = {} }); native.open("disposal"); closed(true); assert(has("delete:"))

-- non-genuine close, unreadable contents: nothing deleted, the bin is discarded non-destructively
fresh(); native.open("disposal"); closed(false); assert(not has("delete") and has("discard"))
fresh({ no_items = true }); native.open("disposal"); closed(true); assert(not has("delete") and has("discard"))

-- a close reported before the open is confirmed never deletes, whether open then succeeds or fails
fresh({ sync_close = true }); assert(native.open("disposal") == false and not has("delete") and has("discard"))
fresh({ sync_close = true, late_fail = true }); assert(native.open("disposal") == false and not has("delete") and has("discard"))
closed(true); assert(not has("delete"))

-- failure to create or open never deletes; a failed open discards the unused bin
fresh({ no_create = true }); assert(native.open("disposal") == false and not has("delete"))
fresh({ no_open = true }); assert(native.open("disposal") == false and has("discard") and not has("delete"))

-- one session at a time; a session change forgets the bin and a late close deletes nothing
fresh(); native.open("disposal"); assert(native.open("disposal") == false)
session_cb(); assert(has("discard")); closed(true); assert(not has("delete"))
assert(native.open("disposal"))

-- a failed delete falls back to the non-destructive discard
fresh({ no_delete = true }); native.open("disposal"); closed(true)
assert(not has("delete") and has("discard") and not native.disposal_stuck())

-- a bin that cannot be cleaned stays owned, blocks a new Disposal, and is retried without deleting
fresh({ no_discard = true }); native.open("disposal"); closed(false)
assert(native.disposal_stuck())
local ok2, why2 = native.open("disposal"); assert(not ok2 and why2:find("previous bin") and not has("create", 2))
opts.no_discard = false; assert(native.open("disposal") and not native.disposal_stuck() and not has("delete"))

-- a deferred stash handoff passes the callback through and returns nil, "pending" untouched
local later
native.bind({ open_stash = function(on_result) later = on_result; return nil, "pending" end })
local got
local a, b = native.open("stash", function(ok, why) got = { ok, why } end)
assert(a == nil and b == "pending" and got == nil)
later(true, "observed"); assert(got[1] == true and got[2] == "observed")

print("native_test: ok")
