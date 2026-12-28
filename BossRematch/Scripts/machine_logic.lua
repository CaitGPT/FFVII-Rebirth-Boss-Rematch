-- Game-free rules for the machine beside Chadley, tested offline (tests/machine/machine_logic_test.lua).
-- From Simulator Upgrade's machine part (commit ecdb3f7); the swap is gone.
local M = {}

-- Chadley's character specs: his usual clothes, the Gilgamesh Island hologram and the Tonberry costume
-- (ChadleySpec.ClothingCharaSpec_Array). A class name starting with one of these is Chadley.
M.CHADLEY_PREFIXES = {"NP0067_", "NP0147_01_KigurumiTonberry_Chadley"}

-- Chadley stands about 0.6 m from his machine (Costa del Sol, 2026-11-20). Anyone further away is not standing
-- beside it.
M.PAIR_DISTANCE_CM = 200

function M.is_chadley(class_name)
    if type(class_name) ~= "string" then return false end
    for _, prefix in ipairs(M.CHADLEY_PREFIXES) do
        if class_name:sub(1, #prefix) == prefix then return true end
    end
    return false
end

function M.distance(a, b)
    local dx, dy, dz = a.X - b.X, a.Y - b.Y, a.Z - b.Z
    return math.sqrt(dx * dx + dy * dy + dz * dz)
end

function M.distance_2d(a, b)
    local dx, dy = a.X - b.X, a.Y - b.Y
    return math.sqrt(dx * dx + dy * dy)
end

-- The nearest Chadley within PAIR_DISTANCE_CM of the machine, from a list of {class=, location=, actor=}.
function M.pick_chadley(machine_location, candidates)
    local best, best_distance = nil, M.PAIR_DISTANCE_CM
    for _, c in ipairs(candidates) do
        if M.is_chadley(c.class) then
            local d = M.distance_2d(machine_location, c.location)
            if d <= best_distance then best, best_distance = c, d end
        end
    end
    return best
end

-- When the machine offers Relive Memories: once the story has introduced Chadley's simulator. Its scene's flag,
-- stfComn_ChadleyVR_First, is missing from most saves that are well past it (668 of 816 in the save library,
-- 2026-11-26, post-game ones among them), so the simulator tutorial's flag also counts, and so does any save from
-- Chapter 3 on (the scene is in Chapter 2). `has_flag(name)` asks the game; `step` is GetChapterProgress (3080 =
-- Chapter 3, step 080).
M.UNLOCK_FLAGS = {"stfComn_ChadleyVR_First", "stfComn_Disped_Tutorial_VR_0010"}

-- The press through the game's own prompt (since 2026-11-27): no actor is spawned.
-- A spawned field action that became the player's prompt stays registered after it is destroyed, through loads, and
-- takes the next Talk press (turn 16: Dio's talk ran our point's row). Instead the mod shows the HUD's field-action
-- prompt (UEndMenuAPI.BPShowFieldAction) while the player stands at the machine's front spot, and reads the interact
-- key itself (UEndSystemAPI.IsInputKeyDown): E on the keyboard, the top face button on a pad (Y / triangle).
-- The spot is where the point stood: out from the machine, away from Chadley. Nibelheim, turn 16: the old point
-- showed Operate with Cloud 120 cm from it.
-- Owner, 2026-12-01 (turn 32): the zone is measured from the machine itself, and never where the game offers Chadley's
-- Talk, since both take the same button and one press did both (our menu, then his Talk when it closed). The tour
-- of 8 machines found Talk offered up to 2.25 m from Chadley and never from 2.36 m: so Operate needs Cloud within
-- 3 m of the machine and at least 2.45 m from Chadley, a band just beyond the machine on the side away from him. The
-- old spot (1 m out, 1.5 m radius) could not be reached at Cosmo Canyon (nearest ground 2.3 m from the machine).
M.PROMPT_RADIUS_CM = 150          -- with no Chadley beside the machine: within this of the machine
M.PROMPT_MACHINE_CM = 300         -- with Chadley: within this of the machine ...
M.PROMPT_CLEAR_OF_CHADLEY_CM = 245 -- ... and at least this far from him (his Talk reaches 225 cm)
M.PROMPT_HEIGHT_CM = 150
M.PRESS_KEYS = {"E", "Gamepad_FaceButton_Top"}

-- spot: {X, Y, Z} = the machine (Z its feet), with .chadley = Chadley's location when he stands beside it.
function M.at_prompt(pawn, spot)
    if not (pawn and spot) then return false end
    if math.abs((pawn.Z or 0) - (spot.Z or 0)) > M.PROMPT_HEIGHT_CM then return false end
    local d = M.distance_2d(pawn, spot)
    if not spot.chadley then return d <= M.PROMPT_RADIUS_CM end
    return d <= M.PROMPT_MACHINE_CM and M.distance_2d(pawn, spot.chadley) >= M.PROMPT_CLEAR_OF_CHADLEY_CM
end

-- A press is a key going down while the prompt shows. `held` is whether any press key was down at the last read; a key
-- already down when the prompt appears (or held since the menu closed) doesn't count until it is let go.
function M.press_edge(held, down_now)
    return down_now and not held
end
M.UNLOCK_STEP = 3000
function M.unlocked(has_flag, step)
    if type(step) == "number" and step >= M.UNLOCK_STEP then return true end
    for _, flag in ipairs(M.UNLOCK_FLAGS) do
        if has_flag(flag) then return true end
    end
    return false
end

-- The black cover is a fade filter: it shows only once a frame has drawn after it went up. Work that holds the game
-- thread (Begin's graft and backup, 7-15 s; Return's file copies) waits until the loop has come round COVER_DRAW_CALLS
-- times (separate game-thread calls, frames between them) and COVER_DRAW_S seconds have passed. Turn 2 (2026-12-05):
-- done in the same call, the black came 12-15 s late at Begin and up to 2.5 s late at Return.
M.COVER_DRAW_CALLS = 2
M.COVER_DRAW_S = 0.25
function M.cover_drawn(calls, elapsed)
    return calls >= M.COVER_DRAW_CALLS and elapsed >= M.COVER_DRAW_S
end

return M
