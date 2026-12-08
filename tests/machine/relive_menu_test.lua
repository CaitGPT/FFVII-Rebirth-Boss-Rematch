-- Relive Memories menu: windows shown, choices read, the pad's B and the keyboard's back keys, pausing, refusals.
package.loaded["relive_menu"] = nil
local menu_module = require("relive_menu")
local texts = require("texts")

local function eq(a, b, what) if a ~= b then error(what .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end

-- A fake game: one window at a time; the test closes it with a row (as Enter/A does) or holds B.
local function fake()
    local g = {shown = {}, paused_state = false, b_down = false, pause_menu = false}
    function g.paused() return g.paused_state end
    function g.pause(on) g.paused_state = on; return true end
    function g.difficulty() return "Easy" end
    function g.show(body, options)
        g.current = {body = body, options = options, closed = false, selected = nil}
        g.shown[#g.shown + 1] = g.current
        return g.current
    end
    function g.closed(w) return w.closed end
    function g.selected(w) return w.selected end
    function g.hide(w) w.closed = true end
    function g.system_keys_down() return g.b_down and {Gamepad_FaceButton_Right = true} or {} end
    function g.pause_menu_open() return g.pause_menu end
    function g.hide_pause_menu() g.pause_menu = false end
    function g.pick(row) g.current.closed = true; g.current.selected = row end
    return g
end

local memories = {{id = "Chapt_0002_180", chapter = 2, name = "Midgardsormr", phases = {{phase = 2, hp_percent = 80}}}}

-- 1. The whole way through: chapter (one boss: straight to its start screen), the start picker, the difficulty
--    picker, Begin. The game is paused while it is open, and unpaused after.
local g = fake()
local started
local m = menu_module.new{game = g, memories = memories, on_start = function(c) started = c end,
    difficulties = function() return {"Easy", "Normal", "Dynamic", "Hard"} end}
m:open()
eq(m:is_open(), true, "open"); eq(g.paused_state, true, "paused while open"); eq(#g.shown, 1, "first window")
local t = 0
local function step(row) g.pick(row); t = t + 0.25; m:tick(t) end
step(0) eq(g.current.options[1], texts.t("BEGIN"), "start screen shown, Begin first")
step(1) eq(g.current.options[2], "From phase 2 (80% HP)", "start picker")
step(1) eq(g.current.options[2], "Start: From phase 2 (80% HP)", "back on the start screen")
step(2) eq(#g.current.options, 5, "difficulty picker with Hard")
step(3) eq(g.current.options[3], "Difficulty: Hard", "Hard chosen")
step(0)
eq(m:is_open(), false, "closed after Begin"); eq(g.paused_state, false, "unpaused")
eq(started.memory, "Chapt_0002_180", "memory handed over"); eq(started.phase, 2, "phase"); eq(started.difficulty, "Hard", "Hard")

-- 2. B on the pad goes back one screen (pressed after being up, acted on after the back delay and gap).
g = fake(); m = menu_module.new{game = g, memories = memories}
m:open(); t = 0
step(0) eq(#g.shown, 2, "on the start screen")
t = t + 0.25; m:tick(t)                 -- B up: remembered as up
g.b_down = true; t = t + 0.25; m:tick(t) -- B pressed
t = t + 0.3; m:tick(t)                  -- after the back delay: our window is hidden, the gap starts
eq(g.shown[2].closed, true, "window hidden by back")
g.pause_menu = true                     -- the game's own menu opened by the key: closed in the gap
t = t + 0.25; m:tick(t)
eq(g.pause_menu, false, "game menu closed in the gap")
t = t + 0.5; m:tick(t)
eq(#g.shown, 3, "previous screen shown again"); eq(g.current.options[1], "Chapter 2: Midgardsormr", "back on the list")
eq(g.paused_state, true, "still paused")

-- 3. The keyboard's Esc/Backspace (registered key binds call back()) do the same. On the first screen, Esc also
--    opened the game's Main Menu, which nothing in Lua closes (2026-11-26): our menu closes and the game's menu takes
--    over with the pause; the game is unpaused only if it is still paused once that menu has closed.
g.b_down = false
local hides = 0
g.hide_pause_menu = function() hides = hides + 1 end -- live: the hide never takes
local shown_before = #g.shown
m:back(); t = t + 0.3; m:tick(t)                 -- our window hidden, gap starts
g.pause_menu = true
t = t + 0.25; m:tick(t)
eq(m:is_open(), false, "Esc that opened the game's menu closes ours"); eq(#g.shown, shown_before, "nothing shown again")
eq(hides, 0, "the game's menu is never hidden on the first screen")
eq(g.paused_state, true, "the game's menu keeps the pause"); eq(m:busy(), true, "watching the game's menu")
t = t + 5; m:tick(t); eq(g.paused_state, true, "still paused while it is open")
g.pause_menu = false; t = t + 0.25; m:tick(t)
eq(g.paused_state, false, "unpaused once the game's menu closed"); eq(m:busy(), false, "done")

-- 3-bis. Reopened from the field: for 3a.
g.hide_pause_menu = function() g.pause_menu = false end
m:open(); t = t + 0.25; m:tick(t)

-- 3a. A back key that opened no game menu (Backspace, pad B) closes from the first screen, holding the pause a moment
--     and still hiding a late game menu (the 2026-11-25 fix).
m:back(); t = t + 0.3; m:tick(t); t = t + 0.6; m:tick(t)
eq(m:is_open(), false, "Backspace closes from the first screen")
eq(g.paused_state, true, "still paused just after closing"); eq(m:busy(), true, "still finishing the close")
g.pause_menu = true                               -- a late Main Menu while we hold the pause: it takes over
t = t + 0.25; m:tick(t); eq(g.pause_menu, true, "not hidden during the hold"); eq(m:busy(), true, "handed over")
t = t + 5; m:tick(t); eq(g.paused_state, true, "paused while the game's menu is open")
g.pause_menu = false; t = t + 0.25; m:tick(t)
eq(g.paused_state, false, "unpaused once it closed"); eq(m:busy(), false, "done")
-- 3a'. Without a game menu: unpaused after the hold.
m:open(); t = t + 0.25; m:tick(t)
m:back(); t = t + 0.3; m:tick(t); t = t + 0.6; m:tick(t)
eq(m:is_open(), false, "closed again"); eq(g.paused_state, true, "held")
t = t + 0.8; m:tick(t); eq(g.paused_state, false, "unpaused after the hold")
t = t + 0.7; m:tick(t); eq(m:busy(), false, "done")
g.pause_menu = true; t = t + 0.25; m:tick(t); eq(g.pause_menu, true, "the player's own Esc later is left alone")
g.pause_menu = false

-- 3b. Opening again during the hold finishes the old close first.
g = fake(); m = menu_module.new{game = g, memories = memories}
m:open(); t = 0; m:tick(t); m:back(); t = t + 0.3; m:tick(t); t = t + 0.6; m:tick(t)
eq(m:busy(), true, "closing"); m:open(); eq(m:is_open(), true, "open again"); eq(g.paused_state, true, "paused")

-- 4. A pending return refuses with a notice and nothing else; closing the notice closes the menu.
g = fake(); started = nil
m = menu_module.new{game = g, memories = memories, allows = function() return false, "return_pending" end,
    on_start = function(c) started = c end}
m:open()
eq(#g.current.options, 1, "only Close"); assert(g.current.body:find(texts.t("RETURN_PENDING"), 1, true), "notice text")
step(0)
eq(m:is_open(), false, "closed"); eq(started, nil, "nothing started")

-- 5. A window the game won't show closes the menu cleanly.
g = fake(); g.show = function() return nil, "no party leader" end
m = menu_module.new{game = g, memories = memories}
m:open()
eq(m:is_open(), false, "not open without a window"); eq(g.paused_state, false, "not left paused")
