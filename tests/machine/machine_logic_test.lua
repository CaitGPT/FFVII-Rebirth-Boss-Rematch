local logic = require("machine_logic")

assert(logic.is_chadley("NP0067_02_ShinraJoshu_End2_C"))
assert(logic.is_chadley("NP0067_03_ShinraJoshu_Hologram_C"))
assert(logic.is_chadley("NP0147_01_KigurumiTonberry_Chadley_C"))
assert(not logic.is_chadley("NP0147_00_KigurumiTonberry_Standard_C"))
assert(not logic.is_chadley("PC0000_00_Cloud_Standard_C"))
assert(not logic.is_chadley(nil))

-- Costa del Sol, measured 2026-11-20: machine on the ground, Chadley's capsule centre 103 cm above it.
local machine = {X = 223023.45, Y = -96630.63, Z = 848.54}
local chadley = {X = 222972.41, Y = -96602.45, Z = 951.54}
local cloud = {class = "PC0000_00_Cloud_Standard_C", location = {X = 222781, Y = -96601, Z = 944}}
local chad = {class = "NP0067_02_ShinraJoshu_End2_C", location = chadley}
assert(logic.pick_chadley(machine, {cloud, chad}) == chad)
local far = {class = "NP0067_02_ShinraJoshu_End2_C", location = {X = machine.X + 500, Y = machine.Y, Z = machine.Z}}
assert(logic.pick_chadley(machine, {far}) == nil, "a Chadley 5 m away is not beside the machine")
assert(logic.pick_chadley(machine, {cloud}) == nil)

-- The unlock.
local function flags(set) return function(name) return set[name] == true end end
assert(logic.unlocked(flags{stfComn_ChadleyVR_First = true}, 2050), "the scene's flag")
assert(logic.unlocked(flags{stfComn_Disped_Tutorial_VR_0010 = true}, 2050), "the tutorial's flag")
assert(logic.unlocked(flags{}, 12980), "post-game without either flag (slot 13)")
assert(logic.unlocked(flags{}, 3080), "Chapter 3")
assert(not logic.unlocked(flags{}, 2040), "Chapter 2 before the scene")
assert(not logic.unlocked(flags{}, nil), "no step read, no flags")

-- The prompt press (no spawned point).
-- Turn 32 (2026-12-01), measured: the Nibelheim machine and Chadley; Talk was offered up to 2.25 m from him.
local spot = {X = -32830.98, Y = -212427.44, Z = 3914.45, chadley = {X = -32878.98, Y = -212375.52, Z = 4002.45}}
assert(logic.at_prompt({X = -32682, Y = -212589, Z = 4001.5}, spot), "the front point: 2.2 m from the machine, 2.9 m from Chadley (no Talk there)")
assert(not logic.at_prompt({X = -32756, Y = -212508, Z = 4003}, spot), "the old stand spot: 1.8 m from Chadley, where Talk showed")
assert(not logic.at_prompt({X = -32954, Y = -212295, Z = 4001.6}, spot), "behind Chadley")
assert(not logic.at_prompt({X = -32682 + 250, Y = -212589 - 250, Z = 4001.5}, spot), "too far from the machine")
assert(not logic.at_prompt({X = -32682, Y = -212589, Z = 4001.5 + 400}, spot), "a floor above")
-- Cosmo Canyon: the nearest ground in front of the machine, 2.3 m from it and 2.8 m from Chadley, is now in the zone.
local cosmo = {X = -166222.23, Y = 50692.83, Z = 21767.74, chadley = {X = -166166.11, Y = 50685.79, Z = 21855.74}}
assert(logic.at_prompt({X = -166425, Y = 50580, Z = 21891.2}, cosmo))
-- Corel Prison (The Dustbowl): the front point, 2.36 m from Chadley, where Talk did not show.
local dust = {X = 54797, Y = -13780, Z = 3107.77, chadley = {X = 54790, Y = -13880, Z = 3195.77}}
assert(not logic.at_prompt({X = 54825, Y = -13646.2, Z = 3196.2}, dust), "2.36 m from Chadley: inside the safety margin")
assert(logic.at_prompt({X = 54830, Y = -13600, Z = 3196.2}, dust), "a step further out")
-- With no Chadley beside it: within 1.5 m of the machine.
local lone = {X = 0, Y = 0, Z = 0}
assert(logic.at_prompt({X = 140, Y = 0, Z = 90}, lone) and not logic.at_prompt({X = 160, Y = 0, Z = 90}, lone))
assert(not logic.at_prompt(nil, spot) and not logic.at_prompt(spot, nil))
assert(logic.press_edge(false, true), "a key goes down")
assert(not logic.press_edge(true, true), "held from before")
assert(not logic.press_edge(false, false) and not logic.press_edge(true, false))
-- The cover has drawn (turn 2, 2026-12-05): work that holds the game thread waits COVER_DRAW_CALLS loop calls and
-- COVER_DRAW_S seconds after the black goes up.
assert(not logic.cover_drawn(0, 1), "the call that put it up")
assert(not logic.cover_drawn(1, 1), "one call later")
assert(not logic.cover_drawn(logic.COVER_DRAW_CALLS, logic.COVER_DRAW_S - 0.01), "too soon")
assert(logic.cover_drawn(logic.COVER_DRAW_CALLS, logic.COVER_DRAW_S), "drawn")
