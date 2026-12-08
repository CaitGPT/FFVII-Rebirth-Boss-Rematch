-- Relive Memories: the short menu (chapters -> bosses -> start screen with Begin first), pickers, the Hard rule.
local model = require("relive_model")
local texts = require("texts")

local function eq(a, b, what) if a ~= b then error(what .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
local function has(s, part, what) if not tostring(s):find(part, 1, true) then error(what .. ": '" .. tostring(s) .. "' lacks '" .. part .. "'", 2) end end

local memories = {
    {id = "Chapt_0002_180", chapter = 2, name = "Midgardsormr", phases = {{phase = 2, hp_percent = 80}, {phase = 3, hp_percent = 40}}},
    {id = "Chapt_0003_040", chapter = 3, name = "Rude and Elena", phases = {}},
    {id = "Chapt_0003_080", chapter = 3, name = "Mythril Golem", phases = {}},
}

-- 1. The first screen: one row per chapter (a one-boss chapter names its boss), then Close.
local m = model.new(memories, {difficulties = {"Easy", "Normal", "Dynamic"}, current = "Easy"})
local w = m:window()
eq(w.screen, "chapters", "first screen"); eq(#w.options, 3, "rows: two chapters and Close")
eq(w.options[1], "Chapter 2: Midgardsormr", "one-boss chapter names the boss")
eq(w.options[2], "Chapter 3 (2 bosses)", "chapter with two bosses")
eq(w.options[3], texts.t("CLOSE"), "close row")

-- 2. A one-boss chapter goes straight to the start screen: Begin first, from the start, the player's difficulty.
eq(m:choose(0).kind, "show", "chapter chosen")
w = m:window()
eq(w.screen, "start", "start screen"); eq(w.options[1], texts.t("BEGIN"), "Begin first")
eq(w.options[2], "Start: From the start", "start row"); eq(w.options[3], "Difficulty: Easy", "player's difficulty")
eq(w.options[4], texts.t("BACK"), "back row"); has(w.body, "Midgardsormr", "boss named"); has(w.body, texts.t("PRACTICE_SHORT"), "note")
local r = m:choose(0)
eq(r.kind, "start", "Begin at once"); eq(r.phase, 1, "from the start"); eq(r.difficulty, "Easy", "own difficulty")
eq(r.memory, "Chapt_0002_180", "memory")

-- 3. The pickers return to the start screen with the new value.
m = model.new(memories, {difficulties = {"Easy", "Normal", "Dynamic"}, current = "Easy"})
m:choose(0); m:choose(1) -- Midgardsormr, Start row
w = m:window(); eq(w.screen, "pick_start", "start picker"); eq(#w.options, 4, "start, two phases, Back")
eq(w.options[3], "From phase 3 (40% HP)", "phase label")
m:choose(2); w = m:window()
eq(w.screen, "start", "back to start"); eq(w.options[2], "Start: From phase 3 (40% HP)", "phase shown")
m:choose(2); w = m:window(); eq(w.screen, "pick_difficulty", "difficulty picker")
eq(w.options[1], "Easy (your setting)", "own setting marked")
for _, o in ipairs(w.options) do if o:find("Hard") then error("Hard offered without the unlock") end end
m:choose(2); w = m:window(); eq(w.options[3], "Difficulty: Dynamic", "difficulty shown")
r = m:choose(0)
eq(r.phase, 3, "phase"); eq(r.difficulty, "Dynamic", "difficulty"); eq(r.difficulty_value, 3, "EDifficultyType value")

-- 4. A chapter with two bosses lists them; a boss without phases has no Start row.
m = model.new(memories, {})
m:choose(1); w = m:window()
eq(w.screen, "bosses", "bosses screen"); eq(#w.options, 3, "two bosses and Back"); eq(w.options[2], "Mythril Golem", "boss row")
m:choose(1); w = m:window()
eq(w.screen, "start", "start"); eq(#w.options, 3, "Begin, Difficulty, Back"); eq(w.options[2], "Difficulty: Normal", "Normal when no setting")
m:choose(1); eq(m.screen, "pick_difficulty", "row 2 is difficulty without phases")

-- 5. Hard with the unlock; the player's Hard is the default.
m = model.new(memories, {difficulties = {"Easy", "Normal", "Dynamic", "Hard"}, current = "Hard"})
m:choose(0); r = m:choose(0)
eq(r.difficulty, "Hard", "Hard by default"); eq(r.difficulty_value, 2, "Hard value")
m = model.new(memories, {difficulties = {"Easy", "Normal", "Dynamic"}, current = "Hard"})
m:choose(0); r = m:choose(0); eq(r.difficulty, "Normal", "Hard not offered: Normal")

-- 6. Back: pickers -> start -> bosses (two-boss chapter) -> chapters -> close; one-boss start -> chapters.
m = model.new(memories, {})
m:choose(1); m:choose(0); m:choose(1)
eq(m.screen, "pick_difficulty", "at picker")
eq(m:choose(nil).kind, "show", "cancel"); eq(m.screen, "start", "back to start")
eq(m:choose(2).kind, "show", "Back row"); eq(m.screen, "bosses", "back to bosses")
eq(m:choose(-1).kind, "show", "cancel -1"); eq(m.screen, "chapters", "back to chapters")
eq(m:choose(nil).kind, "close", "cancel on the first screen closes")
m = model.new(memories, {}); m:choose(0); m:choose(nil); eq(m.screen, "chapters", "one-boss start goes back to chapters")
m = model.new(memories, {}); eq(m:choose(2).kind, "close", "Close row")

-- 7. Pages: 11 chapters -> 7 chapters, More chapters, Close; then the other 4, Earlier chapters, Close.
local many = {}
for c = 1, 11 do many[#many + 1] = {id = "m" .. c, chapter = c, name = "Boss " .. c, phases = {}} end
m = model.new(many, {})
w = m:window(); eq(#w.options, 9, "page 1 rows"); eq(w.options[8], texts.t("MORE_CHAPTERS"), "next page row")
m:choose(7); w = m:window(); eq(#w.options, 6, "page 2: 4 chapters, Earlier, Close")
eq(w.options[1], "Chapter 8: Boss 8", "page 2 starts at chapter 8"); eq(w.options[5], texts.t("EARLIER_CHAPTERS"), "previous row")
m:choose(0); r = m:choose(0); eq(r.memory, "m8", "a chapter on page 2 starts")
m = model.new(many, {}); m:choose(7); m:choose(4); eq(m.page, 1, "back to page 1")

-- 8. No memories: the note, and only Close.
m = model.new({}, {})
w = m:window(); eq(#w.options, 1, "only Close"); has(w.body, texts.t("NO_MEMORIES"), "note")
eq(m:choose(0).kind, "close", "Close")
