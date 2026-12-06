-- title_watch.lua: the lookups for the title's menu during a rematch. Cover turn 3 (2026-12-06): one
-- FindFirstOf("EndStartMenu") each second of every memory held the game thread 360-610 ms. Stall A/B (2026-12-06):
-- gating the look on the party check left 275 lookups in an 11-minute memory, since the check read false there.
-- Now the menu arrives through NotifyOnNewObject (watch:caught), with one seed look per game session at most.
-- The ticks are main.lua's: 4 a second (PRESS_POLL_MS 250), and tick_rematch asks up to twice a tick.
package.loaded["title_watch"] = nil
local tw = require("title_watch")

local function eq(a, b, what) if a ~= b then error(what .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end

local function setup(notify)
    local s = {party = true, title = nil, finds = 0, per_second = {}, now = 0, visible_reads = 0}
    s.watch = tw.new{
        find = function()
            s.finds = s.finds + 1
            local sec = math.floor(s.now)
            s.per_second[sec] = (s.per_second[sec] or 0) + 1
            return s.title
        end,
        valid = function(o) return o ~= nil and not o.dead end,
        visible = function(o) s.visible_reads = s.visible_reads + 1; return o.shown end,
        party = function() return s.party end,
    }
    if notify ~= nil then s.watch:notifying(notify) end
    -- Seconds of main.lua's loop: 4 ticks a second, two asks a tick.
    function s.run(seconds)
        local last
        for _ = 1, seconds * 4 do
            s.now = s.now + 0.25
            last = s.watch:menu(s.now); last = s.watch:menu(s.now)
        end
        return last
    end
    function s.max_per_second()
        local m = 0
        for _, n in pairs(s.per_second) do m = math.max(m, n) end
        return m
    end
    return s
end

eq(tw.CLASS, "/Script/EndGame.EndStartMenu", "the native class the notification watches")
eq(tw.SPLASH_CLASS, "/Script/EndGame.EndTitleMenu", "the splash's native class (UEndTitleMenu, EndGame.hpp)")
eq(tw.new{}.class, tw.CLASS, "a watch watches the menu by default")
eq(tw.new{class = tw.SPLASH_CLASS}.class, tw.SPLASH_CLASS, "the splash watch's class")

-- Notify: a memory with a party standing and nothing caught: no lookup at all.
do
    local s = setup(true)
    eq(s.run(300), nil, "no title in the memory")
    eq(s.finds, 0, "lookups in 300 s of a memory with a party standing")
end

-- Notify: the stall A/B case, a memory where the party check reads false (no menu anywhere): one seed look, never more.
do
    local s = setup(true)
    s.party = false
    eq(s.run(300), nil, "no title")
    eq(s.finds, 1, "one seed look in 300 s with no party and nothing caught")
    s.party = true; s.run(30); s.party = false; s.run(300)
    eq(s.finds, 1, "still one: the seed is once per game session")
end

-- Notify: a menu caught as the game makes it: no lookup ever, with or without a party; only visibility is read,
-- at most once a LOOK_EVERY.
do
    local s = setup(true)
    local m = {shown = false}
    s.watch:caught(m)
    s.party = false
    eq(s.run(60), nil, "caught but hidden: not the title")
    s.party = true
    s.run(60)
    s.party = false
    m.shown = true
    eq(s.run(2), m, "the caught menu once it shows")
    eq(s.finds, 0, "no lookup once a menu is caught")
    local reads = s.visible_reads
    s.run(10)
    assert(s.visible_reads - reads <= 11, "visibility read at most once a second, got " .. (s.visible_reads - reads))
    -- It goes away: nil until a new one is caught, and still no lookup.
    m.dead = true
    eq(s.run(3), nil, "a dead menu is not the title")
    eq(s.finds, 0, "a dead caught menu is not looked for (the next one arrives by caught)")
    local m2 = {shown = true}
    s.watch:caught(m2)
    eq(s.watch:menu(s.now), m2, "a newly caught menu is read at the next ask")
    eq(s.finds, 0, "still no lookup")
    eq(s.watch:summary(), "notify, caught 2, looks 0", "the summary for the Return log")
end

-- Notify: a menu made before the mod loaded is found by the seed look, then kept.
do
    local s = setup(true)
    s.party = false
    s.title = {shown = true}
    eq(s.run(1), s.title, "the title found by the seed")
    eq(s.run(30), s.title, "still the title")
    eq(s.finds, 1, "one seed look")
    s.title.dead = true
    s.run(30)
    eq(s.finds, 1, "the seed is not repeated when it dies")
end

-- No notification (registration failed): the earlier way. None while a party stands, at most one a second without.
do
    local s = setup(false)
    s.run(300)
    eq(s.finds, 0, "fallback: no lookup with a party standing")
    s.party = false
    s.run(20)
    eq(s.max_per_second(), 1, "fallback: lookups a second with no party and no title")
    s.title = {shown = true}
    s.run(2)
    local found_at = s.finds
    eq(s.run(30), s.title, "fallback: the title kept")
    eq(s.finds, found_at, "fallback: kept once found")
    eq(s.watch:summary():sub(1, 8), "looking,", "fallback summary")
end

-- Unset (notifying never called): behaves as the fallback.
do
    local s = setup(nil)
    s.party = false
    s.run(5)
    assert(s.finds >= 4, "unset: falls back to looking")
end

-- main.lua: the notification on the native class, one FindFirstOf("EndStartMenu") (the seed), title_watch in use.
do
    local path = assert(package.searchpath("main", package.path), "main.lua on the path")
    local f = assert(io.open(path, "r"))
    local src = f:read("a")
    f:close()
    local function count(pat) local n = 0; for _ in src:gmatch(pat) do n = n + 1 end; return n end
    eq(count('FindFirstOf%("EndStartMenu"%)'), 1, "FindFirstOf(\"EndStartMenu\") in main.lua (the title_watch seed only)")
    eq(count('FindFirstOf%("EndTitleMenu"%)'), 1, "FindFirstOf(\"EndTitleMenu\") in main.lua (the splash watch's seed only)")
    assert(src:find('require%("title_watch"%)'), "main.lua uses title_watch")
    assert(src:find("class = title_watch%.SPLASH_CLASS"), "main.lua watches the splash's class")
    assert(src:find("pcall%(NotifyOnNewObject, watch%.class"), "main.lua registers the notification per watch")
    assert(src:find("watch:notifying%(ok%)"), "main.lua tells each watch whether it registered")
    assert(src:find("watch:caught%(obj%)"), "the callback hands the object to its watch")
    assert(src:find('watch_new%(title, "title menu"%)'), "the title menu is watched")
    assert(src:find('watch_new%(splash, "title splash"%)'), "the splash is watched")
    assert(not src:find("next_title_look"), "the old once-a-second look is gone")
    -- The splash branch reads the watch, and every press passes the caught splash (no FindFirstOf fallback).
    eq(count("title_splash_shown%("), 0, "main.lua no longer asks title_splash_shown (it searched)")
    eq(count("press_title_splash%(%)"), 0, "press_title_splash is never called without the caught splash")
    eq(count("press_title_splash%(shown%)"), 2, "both presses use the caught splash")
    assert(src:find("local shown = splash:menu%(now%)"), "the splash branch reads the watch")
    -- No ExecuteInGameThread around the registration (main.lua's start-up rule).
    local reg = src:match("local function watch_new.-\nend\n")
    assert(reg, "the registration function")
    assert(not reg:find("ExecuteInGameThread"), "no ExecuteInGameThread at registration")
    local blk = src:match("do%s+%-%- Registered at load.-\nend\n")
    assert(blk and not blk:find("ExecuteInGameThread"), "the registration block, with no ExecuteInGameThread")
end

-- The splash watch (stall A/B 2's case): a memory where the party check reads false costs one seed look per game
-- session, not one or two a second; a splash caught at the title is returned once it shows, with no search.
do
    local s = setup(true)
    s.party = false
    eq(s.run(600), nil, "no splash in a 10-minute memory")
    eq(s.finds, 1, "one seed look in 10 minutes with no party")
    local sp = {shown = false}
    s.watch:caught(sp)
    eq(s.run(5), nil, "caught at the title but not shown yet")
    sp.shown = true
    eq(s.run(1), sp, "the splash once it shows")
    eq(s.finds, 1, "no search at the title")
end
