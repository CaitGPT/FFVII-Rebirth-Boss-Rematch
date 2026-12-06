-- sound_reset.lua: one reset of the sound categories whenever a cover that raised our loading screen ends; and every
-- way a cover ends in rematch_game/main reaches it (Begin's lift, Fight again, Return's field back, the title way).
package.loaded["sound_reset"] = nil
local sr = require("sound_reset")

local function eq(a, b, what) if a ~= b then error(what .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end

local function setup(ok)
    local s = {calls = {}, lines = {}}
    s.sound = sr.new{
        reset = function(fade)
            s.calls[#s.calls + 1] = fade
            if ok == false then return false, "boom" end
            return true
        end,
        log = function(...) s.lines[#s.lines + 1] = table.concat({...}, "|") end,
    }
    return s
end

-- Nothing raised: nothing reset, nothing logged (a scene's own mix is left alone).
do
    local s = setup()
    eq(s.sound:ended("cover down"), nil, "no reset owed")
    eq(#s.calls, 0, "no call")
    eq(#s.lines, 0, "no line")
end

-- Raised, then ended: one reset at 0.5 s, logged; a second end resets nothing.
do
    local s = setup()
    s.sound:raised()
    eq(s.sound:ended("cover down"), true, "reset made")
    eq(#s.calls, 1, "one call")
    eq(s.calls[1], 0.5, "the core's fade")
    eq(s.lines[1], "sound categories reset|cover down|true|1 of 1 raises", "the line")
    eq(s.sound:ended("cover down"), nil, "ended twice: one reset")
    eq(#s.calls, 1, "still one call")
end

-- Raised twice (Begin's cover at the choice, then again at the load) before one end: one reset.
do
    local s = setup()
    s.sound:raised(); s.sound:raised()
    s.sound:ended("cover down")
    eq(#s.calls, 1, "one reset for one cover")
    eq(s.lines[1], "sound categories reset|cover down|true|1 of 2 raises", "raises counted")
end

-- Each cover owes its own reset (Begin, Fight again, Return in one rematch: three).
do
    local s = setup()
    for _ = 1, 3 do s.sound:raised(); s.sound:ended("cover down") end
    eq(#s.calls, 3, "one per cover")
    eq(s.sound.resets, 3, "three resets")
end

-- A failed reset is logged and not retried by the same end; the next raise owes one again.
do
    local s = setup(false)
    s.sound:raised()
    eq(s.sound:ended("at the title"), false, "failed")
    eq(s.lines[1], "sound categories reset|at the title|failed boom|0 of 1 raises", "the failure line")
    eq(s.sound:ended("at the title"), nil, "not retried")
    eq(s.sound.failures, 1, "one failure")
end

-- The log can be set after creation (main.lua sets it after requiring rematch_game).
do
    local calls = 0
    local s = sr.new{reset = function() calls = calls + 1; return true end}
    local got
    s.log = function(...) got = table.concat({...}, "|") end
    s:raised(); s:ended("x")
    eq(calls, 1, "reset made without a deps log")
    eq(got, "sound categories reset|x|true|1 of 1 raises", "the later log")
end

-- Wiring, from the sources: the loading screen's raise is recorded and the cover's end resets; the title way settles.
local function read(name)
    local f = assert(io.open(assert(package.searchpath(name, package.path)), "r"))
    local src = f:read("a"); f:close(); return src
end
do
    local rg = read("rematch_game")
    assert(rg:find('require%("sound_reset"%)'), "rematch_game uses sound_reset")
    assert(rg:find('"/Script/SQEXSEAD%.Default__SQEXSEADStatics"', 1), "the SEAD statics CDO")
    assert(rg:find("ResetAllCategoryTemporarySettings%(fade%)"), "the core's call")
    local raise = rg:find("ShowLoadingScreen%(p, FName%(\"None\"%), false%) end%)\n%s*if ok then M%.sound:raised%(%) end")
    assert(raise, "a raised loading screen is recorded")
    local hide = rg:find("HideLoadingScreen%(%) end%)\n%s*M%.sound:ended%(\"cover down\"%)")
    assert(hide, "every cover(false) ends it")
    assert(rg:find("function M%.sound_settle%(why%) return M%.sound:ended%(why%) end"), "sound_settle")
    local _, shows = rg:gsub(":ShowLoadingScreen%(", "")
    eq(shows, 1, "one place raises the loading screen")
    local _, hides = rg:gsub(":HideLoadingScreen%(%)", "")
    eq(hides, 1, "one place takes it down")

    local main = read("main")
    assert(main:find('rematch_game%.sound%.log = function%(%.%.%.%) log%("rematch", %.%.%.%) end'), "main logs resets")
    local _, settles = main:gsub('put_back%(leaving and "Return to your game" or "returned to the title"%)\n%s*rematch_game%.sound_settle%("at the title"%)', "")
    eq(settles, 2, "both title-way put_backs settle the reset")
    -- Every way a cover ends goes through rematch_game.cover(false): Begin (cover_down), Fight again, Return (uncover)
    -- and the run's lift (rematch_run's g.cover(false)).
    assert(main:find('local function cover_down%(why%).-rematch_game%.cover%(false%)'), "Begin's cover down")
    assert(main:find('again cover down'), "Fight again's cover down")
    assert(main:find('local function uncover%(why%)\n%s*local ok, err = rematch_game%.cover%(false%)'), "Return's cover down")
    local run = read("rematch_run")
    assert(run:find("g%.cover%(false%)"), "the run's lift")
    assert(not main:find(":ShowLoadingScreen%(") and not run:find(":ShowLoadingScreen%("), "no other raise")
end

print("sound_reset_test ok")
