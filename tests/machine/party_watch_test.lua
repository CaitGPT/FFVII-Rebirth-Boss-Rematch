-- party_watch.lua: during a rematch, one log line per change of the party check, with the pawn's class; capped.
package.loaded["party_watch"] = nil
local pw = require("party_watch")

local function eq(a, b, what) if a ~= b then error(what .. ": expected " .. tostring(b) .. ", got " .. tostring(a), 2) end end

local function setup()
    local s = {party = true, why = "PC0000_00_Cloud_C @1000", lines = {}}
    s.watch = pw.new{
        read = function() return s.party, s.why end,
        log = function(...) s.lines[#s.lines + 1] = table.concat({...}, "|") end,
    }
    return s
end

-- Only changes are logged, each with the class and stage.
do
    local s = setup()
    for _ = 1, 40 do s.watch:tick("running", 1.5) end
    eq(#s.lines, 1, "the first reading")
    eq(s.lines[1], "rematch|party check|true|PC0000_00_Cloud_C @1000|running|t=1.50", "the line")
    s.party, s.why = false, "EndBattleCameraPawn_C @2000"
    for _ = 1, 40 do s.watch:tick("running") end
    eq(#s.lines, 2, "one line for the change")
    assert(s.lines[2]:find("false|EndBattleCameraPawn_C @2000|running", 1, true), "the class of the non-party pawn")
    s.party, s.why = nil, "no pawn"
    s.watch:tick("running")
    eq(#s.lines, 2, "nil reads as false: no change")
end

-- Capped per rematch; reset starts again.
do
    local s = setup()
    for i = 1, pw.CAP + 30 do
        s.party = (i % 2 == 0)
        s.watch:tick("running")
    end
    eq(#s.lines, pw.CAP + 1, "CAP change lines and one cap line")
    assert(s.lines[#s.lines]:find("more changes not logged", 1, true), "the cap line")
    s.watch:reset()
    s.watch:tick("ready")
    eq(#s.lines, pw.CAP + 2, "after reset the first reading is logged again")
end

-- main.lua: the watch ticks during a rematch and resets after; rematch_game gives the class.
do
    local path = assert(package.searchpath("main", package.path), "main.lua on the path")
    local f = assert(io.open(path, "r"))
    local src = f:read("a")
    f:close()
    assert(src:find('require%("party_watch"%)'), "main.lua uses party_watch")
    assert(src:find("party_watch:tick%(rematch%.stage"), "ticked with the stage")
    assert(src:find("party_watch:reset%(%)"), "reset when no rematch runs")
    assert(src:find("rematch_game%.pawn_why%(%)"), "the reason comes from rematch_game")
    local rg = assert(io.open(assert(package.searchpath("rematch_game", package.path)), "r"))
    local rsrc = rg:read("a")
    rg:close()
    assert(rsrc:find("function M%.pawn_why%("), "rematch_game.pawn_why")
    assert(rsrc:find('last_why = "no pawn"'), "no pawn recorded")
    assert(rsrc:find('last_why = "no engine"'), "no engine recorded")
end
