-- Boss Rematch: a rematch after its graft has loaded. Ticked on the game thread with the menu's choice as its plan.
--   loading  -> the field is back (a player pawn): the rematch's difficulty is set (the in-memory override, never the
--               player's Options value or common.sav), then
--   step     -> (a memory with step_after) the game's own ChangeChapter moves the story to that row of the same chapter,
--               behind the loading screen, for a checkpoint that stands scenes or puzzles before the fight (turn 27:
--               Galian Beast from 11_550, Chapt_0011_560, the fight about 12 s later); it ends when the battle starts,
--               or once the row's step is set and the party has stood STEP_SETTLE seconds, then
--   arrive   -> (a memory with an arrival point) the party is placed where the fight starts, behind the game's
--               loading screen, which comes down after ARRIVE_SETTLE seconds (owner, 2026-11-28: arrive at the fight,
--               not a walk or a puzzle away from it), then
--   field    -> the boss fight starts (the memory's fighter is in the battle): for a later phase, the boss's HP is set
--               just under that phase's threshold for this difficulty. The phase change itself comes with the next
--               hit, cutscene included (seen 2026-11-25: setting HP alone doesn't change phase), then
--   fighting -> the fight ends (won, or the party fell and the game's own Retry runs it again).
-- The difficulty is cleared by the return (and dropped by a restart).
--
-- deps.game: pawn() -> bool, in_battle() -> bool, boss(spec) -> enemy or nil, hp_percent(e), set_hp_percent(e, pct),
-- set_difficulty(name) -> ok, why, cover(on) -> ok, why, teleport(at) -> ok, why, face(at) -> ok, why and
-- release_face() -> ok, why (optional: the camera behind the party from the placement until the cover comes down). deps.log(...).
-- deps.frames (optional): a frame_meter fed from the game thread; with it the cover is held through the load's hitches
-- (see HOLD_QUIET) and the hitches after the lift are logged. Pure logic; tested offline.
local M = {}
M.__index = M

-- Under the threshold by this much (percent of max HP), so a later phase starts on the next hit.
M.UNDER = 1
-- Seconds the boss is looked for once the battle starts (its spawn can lag the battle flag).
M.BOSS_WAIT = 20
-- Lead-in fights (owner, 2026-11-26: "Yeah shorten them"): for a memory with shorten_before (Aps at the end of the
-- colosseum gauntlet, Rufus after the Turks), a battle without the memory's boss has its enemies' HP set to this
-- percent, so the player reaches the chosen boss quickly. The game's own flow, prompts and transitions stay as they are.
-- Re-applied at most once a second while such a battle runs, for enemies that spawn later.
M.SHORTEN = 1
M.SHORTEN_EVERY = 1
-- A lead-in whose end waits for a phase change (the colosseum Turks before Rufus: the fight ends only after Rude's 60 %
-- change, EV_GOLDE_8710, turn-10 review) takes its HP in steps (memory.shorten_steps, e.g. {59, 1}): each step holds
-- SHORTEN_STEP_WAIT seconds, so the next hit starts the change and its scene plays, before the next step.
M.SHORTEN_STEP_WAIT = 25
-- The arrival: the party must stand within ARRIVE_NEAR (cm) of the point for ARRIVE_SETTLE seconds before the
-- loading screen comes down. A point far from where the save loads may have no floor yet: the party falls through
-- (turn 26, the Junon lever), so it is put back on the point every ARRIVE_RETRY seconds until the floor has streamed
-- in; after ARRIVE_MAX seconds the cover comes down whatever happens.
M.ARRIVE_SETTLE = 3
M.ARRIVE_NEAR = 300
M.ARRIVE_RETRY = 1
M.ARRIVE_MAX = 60
-- ... and the area must have streamed in (game.streaming, optional): a native field load shows the old world's last
-- frame, frozen and fading, well after the party stands (Lost Number's Begin, 2026-12-05: 24 s after "arrival
-- settled"). Streamed in: the streaming-level counts unchanged STREAM_QUIET seconds, the visible levels within STREAM_GAP
-- of those that should be loaded (the Story Steps core's test). After STREAM_MAX seconds of standing, the cover comes
-- down anyway if that gap is closed (or the counts can't be read), and the note says so; with it open, at ARRIVE_MAX. A memory without an arrival point holds the cover the same way (state "reveal").
M.STREAM_QUIET = 5
M.STREAM_GAP = 2
M.STREAM_MAX = 30
-- And the cover never comes down while the game is still setting the world up (game.world_up), for at most WORLD_MAX seconds.
M.WORLD_MAX = 120

-- A streaming-level watch: w:settled(now) is true once the counts read() gives have held STREAM_QUIET seconds with the
-- gap closed. read() -> {sig, visible, should} | nil, read at most once a second. No read function: settled at once.
function M.stream_watch(read)
    local w = {sig = nil, since = nil, read_at = nil, closed = false, last = "unread"}
    function w:settled(now)
        if not read then return true end
        if self.read_at == nil or now - self.read_at >= 1 then
            self.read_at = now
            local s = read()
            if not s then
                self.sig, self.since, self.last = nil, nil, "unreadable"
            elseif s.sig ~= self.sig then
                self.sig, self.since, self.last = s.sig, now, s.sig
                self.closed = math.abs((s.should or 0) - (s.visible or 0)) <= M.STREAM_GAP
            end
        end
        return self.since ~= nil and self.closed and now - self.since >= M.STREAM_QUIET
    end
    return w
end
-- The hitches after a load. Turn 2 (2026-12-05, audit): the cover came down onto Reno and Rude's lead-in fight, then
-- the picture froze 0.3-1.1 s at a time for several seconds. Once the arrival (or the reveal) would take the cover
-- down, it stays up until HOLD_QUIET seconds pass with no game-thread gap of LONG_FRAME or more, at most HOLD_MAX
-- seconds (the fight or scene runs on under it). Every gap of SPIKE or more in the AFTER_LOG seconds after the lift is
-- logged, so the frames after the lift have numbers.
M.LONG_FRAME = 0.2
M.HOLD_QUIET = 1
M.HOLD_MAX = 5
M.SPIKE = 0.15 -- normal gaps reach ~0.1 s: the 30 ms cadence plus up to one frame (20-27 fps here)
M.AFTER_LOG = 20
M.SPIKES_KEPT = 200

-- Game-thread gaps: sample() is called on the game thread, about every 30 ms while a run wants it (main.lua); the
-- time between two calls is how long the game thread went without serving one, so a frame that held it 0.5 s shows
-- as a 0.5 s gap. clock() is the same clock the samples use (os.clock: wall time in UE4SS on Windows).
function M.frame_meter(clock)
    -- cost: seconds spent inside the meter's own game-thread calls (main.lua adds them); stopped: set once, after which
    -- no call is made (wants_frames() is false), and late counts any that still arrive.
    local m = {clock = clock, n = 0, first = nil, last = nil, last_long = nil, spikes = {}, cost = 0, stopped = nil, late = 0}
    function m:sample(at)
        at = at or self.clock()
        if self.last then
            local gap = at - self.last
            if gap >= M.SPIKE and #self.spikes < M.SPIKES_KEPT then self.spikes[#self.spikes + 1] = {at = at, gap = gap} end
            if gap >= M.LONG_FRAME then self.last_long = at end
        else
            self.first = at
        end
        self.last, self.n = at, self.n + 1
    end
    -- Seconds since the last long gap (or since sampling began); 0 with no samples yet.
    function m:quiet_for(at)
        at = at or self.clock()
        local from = self.last_long or self.first
        return from and at - from or 0
    end
    -- "N gaps >= SPIKE s since t0, longest X s: +a.a s 0.31, ..." (offsets from t0, at most 12 listed).
    function m:summary(t0)
        local list, longest = {}, 0
        for _, s in ipairs(self.spikes) do
            if s.at >= t0 then
                longest = math.max(longest, s.gap)
                if #list < 12 then list[#list + 1] = string.format("+%.1f s %.2f", s.at - t0, s.gap) end
            end
        end
        local n = 0
        for _, s in ipairs(self.spikes) do if s.at >= t0 then n = n + 1 end end
        return string.format("%d gaps >= %.2f s, longest %.2f s%s%s", n, M.SPIKE, longest, n > 0 and ": " or "",
            table.concat(list, ", "))
    end
    return m
end

-- Seconds in a memory's arrive_via box before going on to the arrival (its overlap fires on the next frames).
M.VIA_WAIT = 2
-- The story step: the row's step (rswChapterProgress) must be set and the party standing STEP_SETTLE seconds; after
-- STEP_MAX seconds the cover comes down whatever happens. ChangeChapter takes the pawn away for a few seconds.
M.STEP_SETTLE = 3
M.STEP_MAX = 60

-- "Chapt_0011_560" -> 11560; nil for a row with no step number.
function M.row_step(row)
    local c, n = tostring(row or ""):match("^Chapt_(%d+)_(%d+)")
    return c and tonumber(c) * 1000 + tonumber(n) or nil
end

function M.threshold(memory, phase, difficulty)
    for _, p in ipairs(memory.phases or {}) do
        if p.phase == phase then
            if difficulty == "Hard" then return p.hp_percent_hard or p.hp_percent end
            if difficulty == "Easy" then return p.hp_percent_easy or p.hp_percent end
            return p.hp_percent
        end
    end
    return nil
end

function M.new(plan, memory, deps)
    return setmetatable({plan = plan, memory = memory, game = deps.game, log = deps.log or function() end,
        frames = deps.frames, state = "loading", events = {}}, M)
end

-- The cover comes down: held first while the load still hitches (frames), else at once.
function M:lift(now)
    local g = self.game
    if self.covered and self.frames then
        self.hold = {at = self.frames.clock()}
        return
    end
    if self.covered and g.cover then g.cover(false) end
    self.covered = false
end

-- Timed by the meter's clock (wall time), not the loop's count, which falls behind when the game thread hitches.
function M:tend_hold()
    local h, f, g = self.hold, self.frames, self.game
    local t = f.clock()
    local held, quiet = t - h.at, f:quiet_for(t)
    local why = (f.n > 0 and quiet >= M.HOLD_QUIET and string.format("%.1f s without a gap of %.1f s", quiet, M.LONG_FRAME))
        or (f.n == 0 and held >= M.HOLD_QUIET and "no frame samples")
        or (held >= M.HOLD_MAX and ("after " .. M.HOLD_MAX .. " s, still hitching"))
    if not why then return end
    if g.cover then g.cover(false) end
    self.covered, self.hold = false, nil
    self.lifted_at = t
    self:note("cover down after the hold", why, string.format("held %.1f s", held), f:summary(h.at))
end

-- The meter stops (once): "meter stopped <why>, N calls, X ms of game-thread time in them".
function M:stop_frames(why)
    local f = self.frames
    if not f or f.stopped then return end
    f.stopped = why
    self:note("meter stopped", why, string.format("%d calls, %.1f ms of game-thread time in them", f.n, f.cost * 1000))
end

-- True while the frame meter should be fed: from the load until AFTER_LOG seconds after the cover came down.
function M:wants_frames()
    if not self.frames or self.frames.stopped or self.after_logged then return false end
    if self.lifted_at then return true end
    return self.covered == true or self.hold ~= nil or self.state == "loading"
end

function M:note(what, ...)
    self.events[#self.events + 1] = what
    self.log("rematch", what, ...)
end

-- The camera behind the party at the arrival point (game.face, optional): the game's look-at layer, held from the
-- placement until the cover comes down. "camera set" or why not, for the log.
function M:face(at)
    local g = self.game
    if not g.face then return "" end
    local ok, why = g.face(at)
    self.faced = self.faced or ok
    return ok and "camera set" or ("camera not set: " .. tostring(why))
end

-- The look-at layer off again (game.release_face), once a face was set: "camera released" or why not.
function M:release_face()
    local g = self.game
    if not (self.faced and g.release_face) then return "" end
    self.faced = nil
    local ok, why = g.release_face()
    return ok and "camera released" or ("camera not released: " .. tostring(why))
end

-- After the difficulty (and the story step, if any): the arrival point, or straight to the field. A cover still up from
-- the story step stays up for the arrival, or comes down here.
function M:after_step(now)
    local g = self.game
    -- The step row's own party set-up (turn 28: Scarlet's 9_630 graft kept the 9620 party, Cait Sith beside Tifa):
    -- the game's Action row, run once the story step is in.
    if self.memory.party_action and g.run_action and not self.party_done then
        self.party_done = true
        local ran, rwhy = g.run_action(self.memory.party_action)
        self:note(ran and "party set" or "party not set", self.memory.party_action, tostring(rwhy or ""))
    end
    local at = self.memory.arrive
    -- A trigger box the story waits for before the arrival's (turn 29: the Forgotten Capital's last-shop box before the
    -- altar, Lifeclinger): the party passes through it under the cover, then on to the arrival VIA_WAIT seconds later.
    local via = self.memory.arrive_via
    if at and via and g.teleport and not self.via_done then
        self.via_done = true
        local covered = self.covered or (g.cover and g.cover(true))
        local passed, vwhy = g.teleport(via)
        self:note(passed and "passed through" or "not passed through", string.format("%.0f %.0f %.0f", via.x, via.y, via.z),
            tostring(vwhy or ""))
        self.via_started, self.covered = now, covered
        self.state = "via"
        return self.state
    end
    if at and g.teleport then
        local covered = self.covered or (g.cover and g.cover(true))
        local placed, pwhy = g.teleport(at)
        self:note(placed and "arrived" or "not placed", string.format("%.0f %.0f %.0f", at.x, at.y, at.z),
            covered and "covered" or "no cover", tostring(pwhy or ""), placed and self:face(at) or "")
        self.arrive_started, self.arrive_last, self.arrive_tries, self.covered = now, now, 1, covered
        self.stable_since = nil
        self.state = "arrive"
        return self.state
    end
    if self.covered then
        self.reveal_started, self.stream = now, M.stream_watch(g.streaming)
        if not self.stream:settled(now) then
            self.state = "reveal"
            return self.state
        end
    end
    self:lift(now)
    self.state = "field"
    return self.state
end

function M:world_coming(now, since)
    local up = self.game.world_up
    return up ~= nil and not up() and now - since < M.WORLD_MAX
end

function M:tick(now)
    local g = self.game
    if self.hold then self:tend_hold() end
    if self.lifted_at and not self.after_logged and self.frames.clock() - self.lifted_at >= M.AFTER_LOG then
        self.after_logged = true
        self:note("frames after the lift", self.frames:summary(self.lifted_at))
        self:stop_frames(M.AFTER_LOG .. " s after the lift")
    end
    if self.state == "loading" then
        if not g.pawn() then return self.state end
        local ok, why = g.set_difficulty(self.plan.difficulty)
        self:note(ok and "difficulty set" or "difficulty not set", tostring(self.plan.difficulty), tostring(why or ""))
        local row = self.memory.step_after
        if row and g.change_chapter then
            local covered = self.covered or (g.cover and g.cover(true))
            local moved, cwhy = g.change_chapter(row)
            self:note(moved and "story step" or "story step failed", row, covered and "covered" or "no cover",
                tostring(cwhy or ""))
            if moved then
                self.step_started, self.covered, self.stable_since = now, covered, nil
                self.state = "step"
                return self.state
            end
            self.covered = covered -- kept up: after_step places the party or holds it until the area streams in
        end
        return self:after_step(now)
    elseif self.state == "step" then
        local want = M.row_step(self.memory.step_after)
        -- The row's step, or a later one: the story may run on at once (turn 28: Chapt_0014_060 went on to 14600).
        local now_step = g.step and g.step()
        local standing = g.pawn() and (want == nil or now_step == nil or now_step >= want)
        if g.in_battle() then
            self:note("story step reached", "the battle began", string.format("%.0f s", now - self.step_started))
            self:lift(now)
            self.state = "field"
            return self.state
        end
        if standing then self.stable_since = self.stable_since or now else self.stable_since = nil end
        local settled = self.stable_since and now - self.stable_since >= M.STEP_SETTLE
        if not settled and now - self.step_started < M.STEP_MAX then return self.state end
        self:note(settled and "story step reached" or "story step not reached",
            "step " .. tostring(g.step and g.step()), string.format("%.0f s", now - self.step_started))
        return self:after_step(now)
    elseif self.state == "via" then
        if now - self.via_started < M.VIA_WAIT then return self.state end
        return self:after_step(now)
    elseif self.state == "arrive" then
        local at = self.memory.arrive
        local pos = g.location and g.location()
        -- Only a fall puts the party back. The point is where the fight starts, so its scene may move the party, take
        -- the pawn away or start the battle (turn 26, Demon Gate): any of those ends the arrival at once.
        local started = g.in_battle() or (g.location and pos == nil)
        local falling = pos ~= nil and pos.z < at.z - M.ARRIVE_NEAR
        if falling then
            self.stable_since = nil
            if now - self.arrive_last >= M.ARRIVE_RETRY then
                self.arrive_last, self.arrive_tries = now, self.arrive_tries + 1
                g.teleport(at)
            end
        else
            self.stable_since = self.stable_since or now
        end
        self.stream = self.stream or M.stream_watch(g.streaming)
        local streamed = self.stream:settled(now)
        -- STREAM_MAX of standing ends the wait only once the visible levels are within STREAM_GAP of those that should
        -- be loaded (the counts may still move) or the counts can't be read. With the gap still open, the old world can
        -- still be what draws: Lost Number's first arrival (cover turn 3, 2026-12-06) lifted at 30 s with 249 of 296
        -- levels visible onto the player's own field, half drawn, for ~10 s. Then the cover waits for the scene, the
        -- battle, the gap or ARRIVE_MAX.
        local drawn = self.stream.closed or self.stream.sig == nil
        local stood = self.stable_since ~= nil and now - self.stable_since >= M.ARRIVE_SETTLE
            and (streamed or (now - self.stable_since >= M.STREAM_MAX and drawn))
        local settled = started or stood
        if not settled and now - self.arrive_started < M.ARRIVE_MAX then return self.state end
        if self:world_coming(now, self.arrive_started) then return self.state end
        -- The look-at layer comes off just before the cover comes down (also when the fight has started), so the player
        -- has the camera, now behind the party.
        local faced = self:release_face()
        self:lift(now)
        -- Which rule ended it. Turn 2 (2026-12-05): all three arrivals ended because the memory's scene or lead-in
        -- battle began (Lost Number's scene, Reno and Rude's lead-in fight), with the streaming counts still moving,
        -- and the note only said "streaming not settled".
        local why = (started and (g.in_battle() and "the battle began" or "a scene took the party"))
            or (stood and (streamed and "stood, streamed in" or ("stood " .. M.STREAM_MAX .. " s, streaming not settled")))
            or ("after " .. M.ARRIVE_MAX .. " s" .. (drawn and "" or ", levels still not visible"))
        self:note(settled and "arrival settled" or "arrival not settled", why, self.arrive_tries .. " placements",
            string.format("%.0f s", now - self.arrive_started), faced,
            "streaming " .. (streamed and "settled " or "not settled ") .. tostring(self.stream.last))
        self.state = "field"
    elseif self.state == "reveal" then
        -- No arrival point: the cover from Begin (or the story step) stays until the party stands and the area has
        -- streamed in, the battle starts, a scene takes the pawn, or STREAM_MAX seconds.
        self.stream = self.stream or M.stream_watch(g.streaming)
        local streamed = self.stream:settled(now)
        local started = g.in_battle() or not g.pawn()
        if not (streamed or started) and now - self.reveal_started < M.STREAM_MAX then return self.state end
        if self:world_coming(now, self.reveal_started) then return self.state end
        self:lift(now)
        self:note(self.hold and "cover to come down" or "cover down", started and "the scene or battle began" or (streamed and "streamed in" or ("after " .. M.STREAM_MAX .. " s, streaming not settled")),
            string.format("%.0f s", now - self.reveal_started), tostring(self.stream.last))
        self.state = "field"
    elseif self.state == "field" then
        if not g.in_battle() then
            self.battle_since, self.shortened_at, self.shorten_stage, self.stage_at = nil, nil, nil, nil
            -- A battle after the boss's fight that ended before the boss could be looked for (turn 28: Rufus after Rude
            -- and Elena) is the story going on too: the memory is over.
            if self.retried then
                self.retried, self.done = nil, true
                self:note("fight over", "a later battle ended")
                self.state = "after"
            end
            return self.state
        end
        self.battle_since = self.battle_since or now
        local boss = g.boss(self.memory.spec)
        if not boss and self.memory.shorten_before and g.shorten_enemies
            and (not self.shortened_at or now - self.shortened_at >= M.SHORTEN_EVERY) then
            self.shortened_at = now
            local steps = self.memory.shorten_steps or {M.SHORTEN}
            self.shorten_stage, self.stage_at = self.shorten_stage or 1, self.stage_at or now
            if self.shorten_stage < #steps and now - self.stage_at >= M.SHORTEN_STEP_WAIT then
                self.shorten_stage, self.stage_at = self.shorten_stage + 1, now
            end
            local pct = steps[self.shorten_stage]
            local n = g.shorten_enemies(pct)
            if n and n > 0 then self:note("lead-in fight shortened", n .. " enemies", pct .. "%") end
        end
        if not boss then
            if now - self.battle_since > M.BOSS_WAIT and not self.no_boss then
                self.no_boss = true
                self:note("boss not in this battle", self.memory.spec)
                -- After the boss's own fight, a battle without the boss is the story going on (turn 28: Rude and
                -- Elena, then Rufus), not a Retry: the memory is over, and the offer comes once the field is quiet.
                if self.retried then
                    self.retried, self.done = nil, true
                    self:note("fight over", "a later battle without the boss")
                    self.state = "after"
                end
            end
            return self.state
        end
        self.retried = nil
        local phase = self.plan.phase or 1
        if phase > 1 then
            local t = M.threshold(self.memory, phase, self.plan.difficulty)
            if t then
                local pct = math.max(1, t - M.UNDER)
                g.set_hp_percent(boss, pct)
                self:note("phase start", "phase " .. phase, "hp " .. pct .. "%", "now " .. tostring(g.hp_percent(boss)))
            else
                self:note("no threshold", "phase " .. phase)
            end
        else
            self:note("fight from the start")
        end
        self.state = "fighting"
    elseif self.state == "fighting" then
        if not g.in_battle() then
            -- A memory with until_defeated (Grasptropod, turn 28: the warm-up with the chosen team has Grasptropod in
            -- it and ends with the drones, Grasptropod at ~15 %) is over only once its boss was seen down; a battle
            -- that ends with the boss standing goes back to waiting for the boss's next battle.
            if self.memory.until_defeated and self.boss_hp and self.boss_hp > 0 then
                self:note("battle over, the boss still standing", string.format("%.0f%%", self.boss_hp))
                self.state, self.battle_since, self.no_boss, self.boss_hp, self.hp_at = "field", nil, nil, nil, nil
                return self.state
            end
            self:note("fight over")
            self.state = "after"
        elseif self.memory.until_defeated and (not self.hp_at or now - self.hp_at >= 1) then
            self.hp_at = now
            local boss = g.boss(self.memory.spec)
            local hp = boss and g.hp_percent(boss)
            if hp then self.boss_hp = hp elseif self.boss_hp then self.boss_hp = 0 end -- gone from the battle: down
        end
    end
    return self.state
end

-- After the fight (owner, 2026-11-28): once the field has been back and quiet for OFFER_AFTER seconds (a victory's
-- cutscene runs first; a game over's own Retry keeps the battle on), the mod offers Fight again / Return to your game.
-- Called each tick with whether the field is quiet (a party pawn, no battle, not paused); true once, when it is due.
M.OFFER_AFTER = 3
-- A memory with no_offer (the finale chain, turn 28) never offers: the game's own ending, or System > Title Screen,
-- brings the return.
function M:offer_due(now, quiet)
    if self.state ~= "after" or self.offered then return false end
    if self.memory.no_offer then
        if not self.no_offer_noted then self.no_offer_noted = true; self:note("no offer", "the chain runs on") end
        return false
    end
    if not quiet then self.quiet_since = nil; return false end
    self.quiet_since = self.quiet_since or now
    if now - self.quiet_since < M.OFFER_AFTER then return false end
    self.offered = true
    return true
end

-- A Retry after a game over runs the fight again from the battle start: the phase start applies again.
function M:on_retry()
    if self.done then return end -- the memory ended with a later battle: no Retry of the boss's fight comes after it
    if self.state == "fighting" or self.state == "after" then
        self.state, self.no_boss, self.offered, self.quiet_since = "field", nil, nil, nil
        self.battle_since, self.retried = nil, true
    end
end

return M
