-- title_watch: a title-screen widget, taken as the game makes it. Two watches use it: the title's menu (UEndStartMenu,
-- Startmenu_00_C: Continue into the graft, the return, the player's Continue) and the title's "press any button" splash
-- (UEndTitleMenu: the way by the title presses past it).
--
-- Why (cover turn 3, 2026-12-06): main.lua looked for it with FindFirstOf("EndStartMenu") once a second for the whole
-- rematch. In the game there is no such menu, so each look walked the whole object array and held the game thread
-- 360-610 ms: a hitch about every 1.2 s in every memory, fights and scenes alike, none on the field with no rematch.
-- The first fix (stall A/B, 2026-12-06) looked only while no party pawn stood. In the game the lookups went on through
-- the memory (275 in 11 min) and so did the hitches: the party check reads false there much of the time.
--
-- Now the menu is taken as the game makes it (NotifyOnNewObject on the native class: the Blueprint menu is one), and
-- only that object's validity and visibility are read, at most once per LOOK_EVERY seconds. The object array is walked
-- at most once per game session: if nothing has been caught yet when no party stands (a menu made before the mod
-- loaded). If the notification can't be registered, the earlier way stays: at most one look a second, none while a
-- party stands.
--
-- Stall A/B 2 (2026-12-06): with the menu caught, the splash was still looked for with FindFirstOf("EndTitleMenu")
-- twice in one tick each second whenever the party check read false, which it does while a memory's scene holds the party: the
-- hitch every ~1.1 s stayed. The splash now uses a watch of its own (SPLASH_CLASS), the same way.
--
-- deps: find() -> object|nil (FindFirstOf), valid(o) -> bool, visible(o) -> bool|nil, party() -> bool,
-- class (optional, default CLASS): the native class path the notification watches.
-- watch:caught(o) is the notification's callback; watch:notifying(ok) says whether it was registered.
local M = {}
M.__index = M
M.LOOK_EVERY = 1 -- seconds between visibility reads (main.lua's clock)
M.CLASS = "/Script/EndGame.EndStartMenu"
M.SPLASH_CLASS = "/Script/EndGame.EndTitleMenu"

function M.new(deps)
    return setmetatable({class = deps.class or M.CLASS, find = deps.find, valid = deps.valid, visible = deps.visible,
        party = deps.party, obj = nil, next_look = 0, cached = nil, looks = 0, caught_count = 0, seeded = false, notify = nil}, M)
end

-- The registration's outcome: true (menus arrive through caught), false (fall back to looking).
function M:notifying(ok)
    self.notify = ok and true or false
end

-- A new title menu was made. Only the reference is kept: no game call here (the callback runs as the object is built).
function M:caught(o)
    self.obj = o
    self.caught_count = self.caught_count + 1
    self.next_look = 0 -- read its visibility at the next ask
end

local function shown(self)
    return self.valid(self.obj) and self.visible(self.obj) == true
end

-- The title's menu if it is showing now, or nil. now: seconds (main.lua's loop count).
function M:menu(now)
    if self.notify then
        if not self.seeded and self.caught_count == 0 and not self.valid(self.obj) and not self.party() then
            -- Once per session, for a menu made before the mod loaded. Never again: later menus arrive by caught.
            self.seeded = true
            self.obj = self.find()
            self.looks = self.looks + 1
            self.next_look = 0
        end
        if now < self.next_look then return self.cached end
        self.next_look = now + M.LOOK_EVERY
        self.cached = shown(self) and self.obj or nil
        return self.cached
    end
    -- No notification: look, but never while a party stands, and at most once per LOOK_EVERY.
    if self.party() then self.cached = nil; return nil end
    if now < self.next_look then return self.cached end
    self.next_look = now + M.LOOK_EVERY
    if not self.valid(self.obj) then self.obj = self.find(); self.looks = self.looks + 1 end
    self.cached = shown(self) and self.obj or nil
    return self.cached
end

-- For the log: how menus arrive, and the counts.
function M:summary()
    return string.format("%s, caught %d, looks %d", self.notify and "notify" or "looking", self.caught_count, self.looks)
end

return M
