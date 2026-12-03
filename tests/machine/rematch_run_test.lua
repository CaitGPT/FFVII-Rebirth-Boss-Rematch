-- A rematch after its graft loaded (rematch_run.lua): difficulty once the field is back, the phase start when the
-- memory's boss is in the fight, the threshold for the chosen difficulty, a Retry starting the phase again.
package.loaded["rematch_run"] = nil
local run = require("rematch_run")

local function eq(a, b, what) if a ~= b then error(what .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end

local golem = {spec = "EB2030_00_MythrilGolem_Standard",
    phases = {{phase = 2, hp_percent = 70, hp_percent_hard = 85, hp_percent_easy = 70, start = "hp"}}}

local function fake()
    local g = {pawn_up = false, battle = false, boss_here = false, hp = 100, difficulty = nil, set_calls = 0}
    g.pawn = function() return g.pawn_up end
    g.in_battle = function() return g.battle end
    g.boss = function(spec) return (g.boss_here and spec == golem.spec) and "boss" or nil end
    g.hp_percent = function() return g.hp end
    g.set_hp_percent = function(_, pct) g.hp = pct; g.set_calls = g.set_calls + 1 end
    g.set_difficulty = function(name) g.difficulty = name; return true end
    return g
end

-- 1. Phase 2 on Hard: Hard's threshold (85 %), one under.
local g = fake()
local r = run.new({memory = "Chapt_0003_080", phase = 2, difficulty = "Hard"}, golem, {game = g})
eq(r:tick(0), "loading", "waits for the field"); eq(g.difficulty, nil, "nothing set while loading")
g.pawn_up = true
eq(r:tick(1), "field", "field back"); eq(g.difficulty, "Hard", "difficulty set")
eq(r:tick(2), "field", "no battle yet")
g.battle = true
eq(r:tick(3), "field", "battle, boss not spawned yet"); eq(g.set_calls, 0, "no HP set without the boss")
g.boss_here = true
eq(r:tick(4), "fighting", "boss found"); eq(g.hp, 84, "Hard threshold 85, one under")
eq(r:tick(5), "fighting", "still fighting")
g.battle, g.boss_here = false, false
eq(r:tick(6), "after", "fight over")

-- 2. A Retry runs the phase start again.
r:on_retry(); g.battle, g.boss_here, g.hp = true, true, 100
eq(r:tick(7), "fighting", "again"); eq(g.hp, 84, "phase start again"); eq(g.set_calls, 2, "set twice in all")

-- 3. From the start: HP untouched; Normal's threshold is what Normal and Dynamic use.
g = fake(); g.pawn_up, g.battle, g.boss_here = true, true, true
r = run.new({phase = 1, difficulty = "Easy"}, golem, {game = g})
r:tick(0); r:tick(1)
eq(g.set_calls, 0, "no HP change from the start"); eq(r.state, "fighting", "fighting")
eq(run.threshold(golem, 2, "Dynamic"), 70, "Dynamic uses Normal's"); eq(run.threshold(golem, 2, "Easy"), 70, "Easy")
eq(run.threshold(golem, 3, "Hard"), nil, "no such phase")

-- 4. Another battle on the way (no boss) is left alone, and noted once after a while.
g = fake(); g.pawn_up, g.battle = true, true
r = run.new({phase = 2, difficulty = "Normal"}, golem, {game = g})
r:tick(0); r:tick(1); r:tick(30); r:tick(31)
eq(g.set_calls, 0, "no HP set in another battle")
local noted = 0
for _, e in ipairs(r.events) do if e == "boss not in this battle" then noted = noted + 1 end end
eq(noted, 1, "noted once")

-- 5. Lead-in fights (shorten_before): a battle without the boss has its enemies shortened, at most once a second, and
-- again in the next lead-in battle; the boss's own fight gets the usual phase start and no shortening.
local aps = {spec = "EB0007_10_Aps_ColosseumEnd2", shorten_before = true,
    phases = {{phase = 2, hp_percent = 50, hp_percent_hard = 70, hp_percent_easy = 50, start = "hp"}}}
g = fake(); g.pawn_up, g.battle = true, true
g.shortened = 0
g.shorten_enemies = function(pct) g.shortened = g.shortened + 1; g.short_pct = pct; return 3 end
g.boss = function(spec) return (g.boss_here and spec == aps.spec) and "boss" or nil end
r = run.new({phase = 2, difficulty = "Normal"}, aps, {game = g})
r:tick(0); r:tick(1)
eq(g.shortened, 1, "lead-in shortened"); eq(g.short_pct, run.SHORTEN, "to SHORTEN percent")
r:tick(1.5); eq(g.shortened, 1, "not again within a second")
r:tick(2.1); eq(g.shortened, 2, "again after a second (late spawns)")
g.battle = false; r:tick(3); g.battle = true; r:tick(4)
eq(g.shortened, 3, "next lead-in battle shortened at once")
g.battle = false; r:tick(5); g.battle, g.boss_here = true, true
eq(r:tick(6), "fighting", "the boss's fight"); eq(g.shortened, 3, "the boss's fight isn't shortened")
eq(g.hp, 49, "Aps from phase 2 on Normal: 50, one under")

-- 6. Without shorten_before a lead-in battle is untouched even when the game offers shortening.
g = fake(); g.pawn_up, g.battle = true, true
g.shortened = 0; g.shorten_enemies = function() g.shortened = g.shortened + 1; return 1 end
r = run.new({phase = 2, difficulty = "Normal"}, golem, {game = g})
r:tick(0); r:tick(1); r:tick(5)
eq(g.shortened, 0, "no shortening for an ordinary memory")

-- 9. Arrival: placed at the point behind the loading screen; the cover comes down once the party has stood there
--    ARRIVE_SETTLE seconds. A fall (no floor yet) puts them back each ARRIVE_RETRY seconds; ARRIVE_MAX ends it anyway.
do
    local g = fake()
    local covers, placed, at_now = {}, 0, nil
    local m = {spec = golem.spec, phases = golem.phases, arrive = {x = 1000, y = 2000, z = 300, yaw = 90}}
    g.cover = function(on) covers[#covers + 1] = on; return true end
    g.teleport = function(at) placed = placed + 1; at_now = {x = at.x, y = at.y, z = at.z + 90}; return true end
    g.location = function() return at_now end
    local r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    g.pawn_up = true
    eq(r:tick(10), "arrive", "arriving"); eq(placed, 1, "placed"); eq(covers[1], true, "cover up")
    eq(r:tick(11), "arrive", "standing"); eq(r:tick(13), "arrive", "two seconds")
    at_now = {x = 1000, y = 2000, z = -9000} -- fell through: no floor yet
    eq(r:tick(13.5), "arrive", "falling"); eq(placed, 2, "put back at once")
    at_now = {x = 1000, y = 2000, z = -9000} -- still falling
    eq(r:tick(14), "arrive", "falling"); eq(placed, 2, "not again before ARRIVE_RETRY")
    eq(r:tick(14.5), "arrive", "put back again"); eq(placed, 3, "placed again")
    eq(r:tick(15), "arrive", "standing again"); eq(r:tick(17.9), "arrive", "not yet settled")
    eq(r:tick(18), "field", "settled"); eq(covers[2], false, "cover down"); eq(r.events[#r.events], "arrival settled", "noted")
    g.battle, g.boss_here = true, true
    eq(r:tick(20), "fighting", "the fight as usual")

    -- The fight's own scene moves the party off the point (not a fall), or starts the battle: the arrival ends.
    g = fake(); covers, placed = {}, 0
    g.cover = function(on) covers[#covers + 1] = on; return true end
    g.teleport = function(at) placed = placed + 1; at_now = {x = at.x, y = at.y, z = at.z + 90}; return true end
    g.location = function() return at_now end
    r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    g.pawn_up = true; r:tick(0)
    at_now = {x = 1600, y = 2500, z = 390} -- walked by the scene, same floor
    eq(r:tick(1), "arrive", "not a fall"); eq(placed, 1, "not put back")
    g.battle = true
    eq(r:tick(1.5), "field", "the battle began: arrival over"); eq(covers[2], false, "cover down")
    eq(placed, 1, "never put back during the scene")

    g = fake(); covers, placed = {}, 0
    g.cover = function(on) covers[#covers + 1] = on; return true end
    g.teleport = function() placed = placed + 1; return false, "teleport refused" end
    at_now = {x = 0, y = 0, z = -9000} -- refused: the party is elsewhere, falling
    g.location = function() return at_now end
    r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    g.pawn_up = true
    eq(r:tick(0), "arrive", "arriving even if refused"); eq(r.events[#r.events - 0], "not placed", "noted")
    eq(r:tick(run.ARRIVE_MAX - 1), "arrive", "still trying")
    eq(r:tick(run.ARRIVE_MAX), "field", "given up"); eq(covers[2], false, "cover down after ARRIVE_MAX")
    eq(r.events[#r.events], "arrival not settled", "noted")

    g = fake() -- a memory without a point: straight to the field, no cover
    r = run.new({phase = 1, difficulty = "Easy"}, golem, {game = g})
    g.pawn_up = true; eq(r:tick(0), "field", "no arrival point")
end

-- 10. The offer after the fight: once the field has been quiet for OFFER_AFTER seconds, once; a Retry resets it.
do
    local g = fake()
    local r = run.new({phase = 1, difficulty = "Easy"}, golem, {game = g})
    g.pawn_up = true; r:tick(0)
    g.battle, g.boss_here = true, true; r:tick(1)
    g.battle = false; eq(r:tick(2), "after", "over")
    eq(r:offer_due(2, false), false, "a cutscene: not quiet")
    eq(r:offer_due(3, true), false, "quiet just now")
    eq(r:offer_due(3 + run.OFFER_AFTER, true), true, "due")
    eq(r:offer_due(10, true), false, "only once")
    r:on_retry(); eq(r.offered, nil, "a Retry resets the offer")
    eq(r:offer_due(11, true), false, "not while back in the field state")
end

-- 11. The story step (step_after): ChangeChapter to the row behind the loading screen once the field is back; the step
--     ends when the battle begins (Galian, turn 27), or once the row's step is set and the party has stood STEP_SETTLE
--     seconds; then the arrival point, if any, under the same cover. A refused call goes on as if there were no step.
do
    eq(run.row_step("Chapt_0011_560"), 11560, "row step"); eq(run.row_step("Chapt_0013_440"), 13440, "row step 2")
    eq(run.row_step("Chapt_0012_138debug1"), 12138, "a debug row keeps its number"); eq(run.row_step(nil), nil, "none")

    local function stepper(m)
        local g = fake()
        g.covers, g.rows, g.progress = {}, {}, 11550
        g.cover = function(on) g.covers[#g.covers + 1] = on; return true end
        g.change_chapter = function(row) g.rows[#g.rows + 1] = row; return true end
        g.step = function() return g.progress end
        return g, run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    end
    local galian = {spec = golem.spec, phases = golem.phases, step_after = "Chapt_0011_560"}

    -- The battle begins: the step is over at once, the cover down, the fight as usual.
    local g, r = stepper(galian)
    g.pawn_up = true
    eq(r:tick(0), "step", "stepping"); eq(g.rows[1], "Chapt_0011_560", "ChangeChapter"); eq(g.covers[1], true, "covered")
    eq(g.difficulty, "Easy", "difficulty first")
    g.pawn_up = false; eq(r:tick(3), "step", "the pawn goes away")
    g.battle, g.boss_here = true, true
    eq(r:tick(12), "field", "the battle began"); eq(g.covers[2], false, "cover down")
    eq(r.events[#r.events], "story step reached", "noted")
    eq(r:tick(12.5), "fighting", "the fight as usual")

    -- No battle: the row's step must be set and the party standing STEP_SETTLE seconds.
    g, r = stepper(galian)
    g.pawn_up = true; r:tick(0)
    eq(r:tick(2), "step", "pawn still there, step not set yet")
    g.progress = 11560
    eq(r:tick(3), "step", "step set"); eq(r:tick(3 + run.STEP_SETTLE - 0.5), "step", "not settled yet")
    eq(r:tick(3 + run.STEP_SETTLE), "field", "settled"); eq(g.covers[2], false, "cover down")

    -- With an arrival point too: the cover stays up from the step into the arrival.
    local m = {spec = golem.spec, phases = golem.phases, step_after = "Chapt_0010_280",
        arrive = {x = 1, y = 2, z = 3}}
    g, r = stepper(m)
    local placed = 0
    g.teleport = function() placed = placed + 1; return true end
    g.location = function() return {x = 1, y = 2, z = 93} end
    g.pawn_up = true; g.progress = 10270; r:tick(0)
    g.progress = 10280; r:tick(1)
    eq(r:tick(1 + run.STEP_SETTLE), "arrive", "on to the arrival"); eq(placed, 1, "placed")
    eq(#g.covers, 1, "covered once, not again"); eq(r:tick(5), "arrive", "standing")
    eq(r:tick(5 + run.ARRIVE_SETTLE), "field", "arrived")
    eq(g.covers[2], false, "cover down after the arrival")

    -- Nothing happens: STEP_MAX ends it with the cover down.
    g, r = stepper(galian)
    g.pawn_up = true; r:tick(0)
    eq(r:tick(run.STEP_MAX - 1), "step", "still waiting")
    eq(r:tick(run.STEP_MAX), "field", "given up"); eq(r.events[#r.events], "story step not reached", "noted")
    eq(g.covers[2], false, "cover down")

    -- ChangeChapter refused: as if there were no step.
    g, r = stepper(galian)
    g.change_chapter = function() return false, "no field API" end
    g.pawn_up = true
    eq(r:tick(0), "field", "refused: on to the field"); eq(g.covers[2], false, "cover down")
    eq(r.events[#r.events - 0], "story step failed", "noted")
end

-- 12. Staged lead-in (shorten_steps, the Turks before Rufus): the first step holds SHORTEN_STEP_WAIT seconds (Rude's
-- phase change comes with the next hit), then the next step; a new lead-in battle starts again at the first step.
do
    local rufus = {spec = "EB0016_00_Rufus_Standard", shorten_before = true, shorten_steps = {59, 1}, phases = {}}
    local g = fake(); g.pawn_up, g.battle = true, true
    local pcts = {}
    g.shorten_enemies = function(pct) pcts[#pcts + 1] = pct; return 2 end
    g.boss = function(spec) return (g.boss_here and spec == rufus.spec) and "boss" or nil end
    local r = run.new({phase = 1, difficulty = "Easy"}, rufus, {game = g})
    r:tick(0); r:tick(1)
    eq(pcts[#pcts], 59, "first step")
    r:tick(1 + run.SHORTEN_STEP_WAIT - 1); eq(pcts[#pcts], 59, "still the first step")
    r:tick(1 + run.SHORTEN_STEP_WAIT); eq(pcts[#pcts], 1, "the next step after the wait")
    r:tick(1 + run.SHORTEN_STEP_WAIT * 3); eq(pcts[#pcts], 1, "stays on the last step")
    g.battle = false; r:tick(200); g.battle = true; r:tick(201)
    eq(pcts[#pcts], 59, "a new lead-in battle starts at the first step")
    g.battle = false; r:tick(300); g.battle, g.boss_here = true, true
    eq(r:tick(301), "fighting", "Rufus's own fight, not shortened")
end

-- 13. A memory with no_offer (the finale chain, turn 28): never offers, notes it once; a later story step counts.
do
    local fin = {id = "Chapt_0014_060", name = "Jenova Lifeclinger", spec = golem.spec, phases = {}, no_offer = true}
    local g = fake()
    local r = run.new({phase = 1, difficulty = "Easy"}, fin, {game = g})
    g.pawn_up = true; r:tick(0)
    g.battle, g.boss_here = true, true; r:tick(1)
    g.battle = false; eq(r:tick(2), "after", "over")
    eq(r:offer_due(10, true), false, "no offer"); eq(r:offer_due(20, true), false, "still none")
    local n = 0
    for _, e in ipairs(r.events) do if e == "no offer" then n = n + 1 end end
    eq(n, 1, "noted once")
end

-- 14. After the boss's fight, a battle without the boss (the story going on, turn 28: Rude and Elena, then Rufus) ends
--     the memory: the offer comes once the field is quiet. A real Retry (the boss back in battle) runs the fight again.
do
    local g = fake()
    local r = run.new({phase = 1, difficulty = "Easy"}, golem, {game = g})
    g.pawn_up = true; r:tick(0)
    g.battle, g.boss_here = true, true; r:tick(1)
    g.battle = false; eq(r:tick(2), "after", "over")
    g.battle, g.boss_here = true, false; r:on_retry(); eq(r:tick(3), "field", "a new battle: waiting for the boss")
    eq(r:tick(3 + run.BOSS_WAIT + 1), "after", "no boss: the memory is over")
    g.battle = false
    eq(r:offer_due(30, true), false, "quiet just now"); eq(r:offer_due(30 + run.OFFER_AFTER, true), true, "offered")

    g = fake(); r = run.new({phase = 1, difficulty = "Easy"}, golem, {game = g})
    g.pawn_up = true; r:tick(0); g.battle, g.boss_here = true, true; r:tick(1)
    g.battle = false; r:tick(2)
    g.battle = true; r:on_retry(); eq(r:tick(3), "fighting", "a Retry: the boss is back, the fight runs again")
end

-- 15. until_defeated (Grasptropod, turn 28): a battle that ends with the boss standing (the warm-up) goes back to
--     waiting; the boss's own battle, ended with the boss down or gone, is the fight's end.
do
    local m = {id = "Chapt_0006_0600", name = "Grasptropod", spec = golem.spec, phases = {}, until_defeated = true}
    local g = fake(); local hp = 15
    g.hp_percent = function() return hp end
    local r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    g.pawn_up = true; r:tick(0)
    g.battle, g.boss_here = true, true; eq(r:tick(1), "fighting", "the warm-up: the boss is in it")
    r:tick(2)
    g.battle = false; eq(r:tick(3), "field", "warm-up over, the boss still standing: waiting")
    g.battle = true; eq(r:tick(10), "fighting", "the boss's own battle")
    hp = 40; r:tick(11); hp = 0; r:tick(12)
    g.battle = false; eq(r:tick(13), "after", "the boss down: over")

    g = fake(); hp = 50; g.hp_percent = function() return hp end
    r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    g.pawn_up = true; r:tick(0); g.battle, g.boss_here = true, true; r:tick(1); r:tick(2)
    g.boss_here = false; r:tick(3)
    g.battle = false; eq(r:tick(4), "after", "the boss gone from the battle counts as down")
end

-- 16. A later battle that ends within BOSS_WAIT (turn 28: Rufus after Rude and Elena) still ends the memory, and the
--     main loop's on_retry each tick of that battle doesn't flip it back.
do
    local g = fake()
    local r = run.new({phase = 1, difficulty = "Easy"}, golem, {game = g})
    g.pawn_up = true; r:tick(0)
    g.battle, g.boss_here = true, true; r:tick(1)
    g.battle = false; eq(r:tick(2), "after", "over")
    g.battle, g.boss_here = true, false; r:on_retry(); eq(r:tick(3), "field", "a new battle")
    g.battle = false; eq(r:tick(10), "after", "it ended before the boss wait: over")
    g.battle = true; r:on_retry(); eq(r.state, "after", "no flip back in a later battle")
    g.battle = false; eq(r:offer_due(40, true), false, "quiet just now"); eq(r:offer_due(40 + run.OFFER_AFTER, true), true, "offered")
end

-- 17. A memory's party_action runs once, after the story step (turn 28: Scarlet's 9_630).
do
    local m = {id = "Chapt_0009_630", name = "Crimson Mare", spec = golem.spec, phases = {}, step_after = "Chapt_0009_630",
        party_action = "act2400_PartySet_Ch09_050"}
    local g = fake(); local ran = {}
    g.change_chapter = function() return true end
    g.step = function() return 9630 end
    g.run_action = function(name) ran[#ran + 1] = name; return true end
    local r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    g.pawn_up = true
    eq(r:tick(0), "step", "the story step")
    eq(#ran, 0, "not before the step is in")
    r:tick(1); r:tick(1 + run.STEP_SETTLE + 1)
    eq(ran[1], "act2400_PartySet_Ch09_050", "the party action ran"); eq(#ran, 1, "once")
end

-- 18. arrive_via: the party passes through a trigger box under the cover, then VIA_WAIT seconds later the arrival
--     (turn 29: the Forgotten Capital's last-shop box before the altar, Lifeclinger).
do
    local m = {spec = golem.spec, phases = golem.phases, arrive = {x = 1000, y = 2000, z = 300},
        arrive_via = {x = -500, y = 700, z = 100}}
    local g = fake(); local covers, spots, at_now = {}, {}, nil
    g.cover = function(on) covers[#covers + 1] = on; return true end
    g.teleport = function(at) spots[#spots + 1] = at.x; at_now = {x = at.x, y = at.y, z = at.z + 90}; return true end
    g.location = function() return at_now end
    local r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    g.pawn_up = true
    eq(r:tick(0), "via", "through the box first"); eq(spots[1], -500, "at the via point"); eq(covers[1], true, "cover up")
    eq(r:tick(run.VIA_WAIT - 0.5), "via", "still in the box")
    eq(r:tick(run.VIA_WAIT), "arrive", "on to the arrival"); eq(spots[2], 1000, "at the arrival"); eq(#covers, 1, "covered once")
    eq(r:tick(run.VIA_WAIT + 1), "arrive", "standing"); eq(r:tick(run.VIA_WAIT + 1 + run.ARRIVE_SETTLE), "field", "arrived")
    eq(covers[2], false, "cover down"); eq(#spots, 2, "two placements")
end

-- 19. The camera (2026-12-03, Lifeclinger arrivals pitched at the sky): the game's look-at layer is set after the
--     placement and released just before the cover comes down, also when the fight has started; a failure is
--     logged, never fatal; a refused placement sets nothing.
do
    local calls, at_now
    local function game()
        local g = fake()
        g.cover = function(on) calls[#calls + 1] = on and "cover up" or "cover down"; return true end
        g.teleport = function(at) calls[#calls + 1] = "teleport"; at_now = {x = at.x, y = at.y, z = at.z + 90}; return true end
        g.face = function(at) calls[#calls + 1] = "face " .. tostring(at.yaw); return true end
        g.release_face = function() calls[#calls + 1] = "release"; return true end
        g.location = function() return at_now end
        return g
    end
    local m = {spec = golem.spec, phases = golem.phases, arrive = {x = 1000, y = 2000, z = 300, yaw = 90}}

    calls, at_now = {}, nil
    local g = game()
    local r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    g.pawn_up = true
    eq(r:tick(0), "arrive", "arriving")
    eq(table.concat(calls, ","), "cover up,teleport,face 90", "camera set after the placement")
    eq(r:tick(1), "arrive", "standing"); eq(r:tick(1 + run.ARRIVE_SETTLE), "field", "settled")
    eq(table.concat(calls, ","), "cover up,teleport,face 90,release,cover down", "released before the cover comes down")

    -- The fall's put-backs keep the look-at; it is released once.
    calls, at_now = {}, nil
    g = game(); r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    g.pawn_up = true; r:tick(0)
    at_now = {x = 1000, y = 2000, z = -9000}; r:tick(1.5)
    r:tick(2); r:tick(2 + run.ARRIVE_SETTLE)
    eq(table.concat(calls, ","), "cover up,teleport,face 90,teleport,release,cover down", "one look-at, one release")

    -- The battle began during the arrival: the look-at is still released.
    calls, at_now = {}, nil
    g = game(); r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    g.pawn_up = true; r:tick(0); g.battle = true
    eq(r:tick(0.5), "field", "battle: arrival over")
    eq(table.concat(calls, ","), "cover up,teleport,face 90,release,cover down", "released when the fight started")

    -- Refused: noted on the arrival line, nothing to release, the arrival goes on as usual.
    calls, at_now = {}, nil
    local lines = {}
    g = game(); g.face = function() calls[#calls + 1] = "face"; return false, "no camera API" end
    r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g, log = function(...) lines[#lines + 1] = table.concat({...}, "|") end})
    g.pawn_up = true
    eq(r:tick(0), "arrive", "arriving"); eq(r:tick(1), "arrive", "standing")
    eq(r:tick(1 + run.ARRIVE_SETTLE), "field", "settled anyway")
    eq(table.concat(lines, " ; "):find("camera not set: no camera API", 1, true) ~= nil, true, "the failure is in the log")
    eq(table.concat(calls, ","), "cover up,teleport,face,cover down", "nothing released")

    -- A placement that was refused sets no camera.
    calls, at_now = {}, nil
    g = game(); g.teleport = function() return false, "teleport refused" end
    g.location = function() return {x = 0, y = 0, z = -9000} end
    r = run.new({phase = 1, difficulty = "Easy"}, m, {game = g})
    g.pawn_up = true; r:tick(0)
    eq(table.concat(calls, ","), "cover up", "no camera for a refused placement")
end
