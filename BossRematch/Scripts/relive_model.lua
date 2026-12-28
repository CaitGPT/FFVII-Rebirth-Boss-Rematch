-- Relive Memories: the menu's screens and choices, with no game calls (tested offline by
-- tests/machine/relive_model_test.lua). relive_menu.lua shows each screen in the game's own choice window, which
-- gives keyboard and pad their usual keys (cursor, confirm, cancel); this module only says what each screen holds and
-- what a choice leads to.
--
-- Owner, 2026-11-28: one long list ran off the screen, and starting took too many steps. So every window stays short:
--   chapters   one row per chapter with memories, CHAPTERS_PER_PAGE to a page (a chapter with one boss names it)
--   bosses     that chapter's bosses, when it has more than one
--   start      Begin first (the cursor opens on it), then "Start: ..." and "Difficulty: ..." rows, then Back
--   pick_start / pick_difficulty   a short list; a choice returns to the start screen
-- So the common case is: chapter -> Begin. Defaults: from the start, the player's own difficulty when it is offered.
-- Cancel (B, Esc, Backspace) goes back one screen; on the chapters screen it closes the menu.
local texts = require("texts")

local M = {}
M.__index = M

M.DIFFICULTY_NAMES = {Easy = 0, Normal = 1, Hard = 2, Dynamic = 3}
M.CHAPTERS_PER_PAGE = 7

-- memories: list of {id, chapter, name, phases = {{phase = 2, hp_percent = 80}, ...}} in story order.
-- opts.difficulties: the offered difficulty names (the core's rules.difficulties: Hard only when unlocked).
-- opts.current: the player's own difficulty name (the default when offered).
function M.new(memories, opts)
    opts = opts or {}
    local self = setmetatable({
        memories = memories or {}, difficulties = opts.difficulties or {"Easy", "Normal", "Dynamic"},
        current = opts.current, screen = "chapters", page = 1, chapter = nil, memory = nil, phase = 1,
        difficulty = nil,
    }, M)
    -- Chapters in story order, each with its memories.
    self.chapters, self.by_chapter = {}, {}
    for _, m in ipairs(self.memories) do
        if not self.by_chapter[m.chapter] then
            self.by_chapter[m.chapter] = {}
            self.chapters[#self.chapters + 1] = m.chapter
        end
        table.insert(self.by_chapter[m.chapter], m)
    end
    return self
end

function M:default_difficulty()
    for _, d in ipairs(self.difficulties) do if d == self.current then return d end end
    for _, d in ipairs(self.difficulties) do if d == "Normal" then return d end end
    return self.difficulties[1]
end

-- Whole numbers as %d wrote them (70, not 70.0).
local function int(v) return math.tointeger(v) or v end
local function phase_label(p) return texts.t("PHASE_FROM", {phase = int(p.phase), hp = int(p.hp_percent)}) end

function M:phases_of(memory) return memory and memory.phases or {} end

function M:start_label()
    if self.phase == 1 then return texts.t("FROM_START") end
    return phase_label(self:phases_of(self.memory)[self.phase - 1])
end

function M:pages() return math.max(1, math.ceil(#self.chapters / M.CHAPTERS_PER_PAGE)) end

-- The chapters on the current page, and the rows after them: {kind = "chapter", chapter} | {kind = "next"} |
-- {kind = "previous"} | {kind = "close"}.
function M:chapter_rows()
    local rows = {}
    local first = (self.page - 1) * M.CHAPTERS_PER_PAGE + 1
    for i = first, math.min(first + M.CHAPTERS_PER_PAGE - 1, #self.chapters) do
        rows[#rows + 1] = {kind = "chapter", chapter = self.chapters[i]}
    end
    if self.page < self:pages() then rows[#rows + 1] = {kind = "next"} end
    if self.page > 1 then rows[#rows + 1] = {kind = "previous"} end
    rows[#rows + 1] = {kind = "close"}
    return rows
end

function M:chapter_label(chapter)
    local list = self.by_chapter[chapter]
    if #list == 1 then return texts.t("MEMORY_ROW", {chapter = texts.chapter(chapter), boss = texts.boss(list[1])}) end
    return texts.t("CHAPTER_ROW", {chapter = texts.chapter(chapter), count = #list})
end

-- The window for the current screen: {screen, body, options = {labels}}.
function M:window()
    if self.screen == "chapters" then
        local options = {}
        for _, r in ipairs(self:chapter_rows()) do
            if r.kind == "chapter" then options[#options + 1] = self:chapter_label(r.chapter)
            elseif r.kind == "next" then options[#options + 1] = texts.t("MORE_CHAPTERS")
            elseif r.kind == "previous" then options[#options + 1] = texts.t("EARLIER_CHAPTERS")
            else options[#options + 1] = texts.t("CLOSE") end
        end
        local body = texts.t("MENU_TITLE")
        if #self.memories == 0 then body = body .. "\n" .. texts.t("NO_MEMORIES") end
        return {screen = "chapters", body = body, options = options}
    elseif self.screen == "bosses" then
        local options = {}
        for _, m in ipairs(self.by_chapter[self.chapter]) do options[#options + 1] = texts.boss(m) end
        options[#options + 1] = texts.t("BACK")
        return {screen = "bosses", body = texts.chapter(self.chapter), options = options}
    elseif self.screen == "start" then
        local options = {texts.t("BEGIN")}
        if #self:phases_of(self.memory) > 0 then
            options[#options + 1] = texts.t("START_ROW", {start = self:start_label()})
        end
        options[#options + 1] = texts.t("DIFFICULTY_ROW", {difficulty = texts.difficulty(self.difficulty)})
        options[#options + 1] = texts.t("BACK")
        local body = texts.t("START_TITLE", {chapter = texts.chapter(self.memory.chapter), boss = texts.boss(self.memory)})
            .. "\n" .. texts.t("PRACTICE_SHORT")
        return {screen = "start", body = body, options = options}
    elseif self.screen == "pick_start" then
        local options = {texts.t("FROM_START")}
        for _, p in ipairs(self:phases_of(self.memory)) do options[#options + 1] = phase_label(p) end
        options[#options + 1] = texts.t("BACK")
        return {screen = "pick_start", body = texts.boss(self.memory) .. "\n" .. texts.t("WHERE_TO_BEGIN"), options = options}
    else -- pick_difficulty
        local options = {}
        -- Shown in the player's language; self.difficulties and self.difficulty keep the English IDs.
        for _, d in ipairs(self.difficulties) do
            local word = texts.difficulty(d)
            options[#options + 1] = (d == self.current) and texts.t("DIFFICULTY_CURRENT", {difficulty = word}) or word
        end
        options[#options + 1] = texts.t("BACK")
        return {screen = "pick_difficulty", body = texts.t("DIFFICULTY_TITLE"), options = options}
    end
end

function M:go(screen)
    self.screen = screen
    return {kind = "show"}
end

-- A back here closes the whole menu.
function M:would_close_on_back() return self.screen == "chapters" end

function M:open_chapter(chapter)
    self.chapter = chapter
    local list = self.by_chapter[chapter]
    if #list == 1 then return self:open_memory(list[1]) end
    return self:go("bosses")
end

function M:open_memory(memory)
    self.memory, self.phase = memory, 1
    self.difficulty = self.difficulty or self:default_difficulty()
    return self:go("start")
end

function M:back()
    if self.screen == "chapters" then return {kind = "close"} end
    if self.screen == "pick_start" or self.screen == "pick_difficulty" then return self:go("start") end
    if self.screen == "start" and #self.by_chapter[self.chapter] > 1 then return self:go("bosses") end
    return self:go("chapters")
end

-- choice: the chosen row, 0-based as the game's window reports it; nil (or -1) when cancelled.
-- Returns {kind = "show"} (show the next window), {kind = "close"}, or {kind = "start", memory, phase, difficulty}.
function M:choose(choice)
    if choice == nil or choice < 0 then return self:back() end
    local row = choice + 1
    if self.screen == "chapters" then
        local r = self:chapter_rows()[row]
        if not r or r.kind == "close" then return {kind = "close"} end
        if r.kind == "next" then self.page = self.page + 1; return {kind = "show"} end
        if r.kind == "previous" then self.page = self.page - 1; return {kind = "show"} end
        return self:open_chapter(r.chapter)
    elseif self.screen == "bosses" then
        local m = self.by_chapter[self.chapter][row]
        if not m then return self:back() end
        return self:open_memory(m)
    elseif self.screen == "start" then
        local has_phases = #self:phases_of(self.memory) > 0
        if row == 1 then
            return {kind = "start", memory = self.memory.id, phase = self.phase, difficulty = self.difficulty,
                    difficulty_value = M.DIFFICULTY_NAMES[self.difficulty]}
        end
        if has_phases and row == 2 then return self:go("pick_start") end
        if row == (has_phases and 3 or 2) then return self:go("pick_difficulty") end
        return self:back()
    elseif self.screen == "pick_start" then
        if row > 1 + #self:phases_of(self.memory) then return self:back() end
        self.phase = row -- row 1: from the start (phase 1); row n: the (n-1)th phase change, phase n
        return self:go("start")
    else
        local d = self.difficulties[row]
        if not d then return self:back() end
        self.difficulty = d
        return self:go("start")
    end
end

return M
