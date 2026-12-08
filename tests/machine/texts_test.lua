-- The menu's words in the game's text language (texts.lua over game_lang.lua): English exactly as before and never
-- fetched; Japanese from the game's keys (a fake GetString answering as the Japanese game does) or our own words; row
-- widths on the chapter list; difficulty IDs unchanged behind the shown words.
local texts = require("texts")
local game_lang = require("game_lang")
local model = require("relive_model")
local memories = require("memories")

local function eq(a, b, what) if a ~= b then error(what .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
local function has(s, part, what) if not tostring(s):find(part, 1, true) then error(what .. ": '" .. tostring(s) .. "' lacks '" .. part .. "'", 2) end end

-- What the Japanese game's GetString gives for the keys texts.lua uses (game text 1.005, Text/JP; button tags as the
-- game has them). Any other key echoes back, as GetString does for a key it doesn't know.
local JP = {
    ["$menu_pause_0007_0001"] = "はい",
    ["$en_Aps_Standard"] = "アプス",
    ["$en_BiologicalBoss_Standard"] = "サンプル：Ｈ１０２４",
    ["$en_BizarroSephiroth_Standard"] = "リバース＝セフィロス",
    ["$en_BottomSwell_Standard"] = "ボトムスウェル",
    ["$en_CatchMech_Standard"] = "セイザースネイル",
    ["$en_DarkNation_Standard"] = "ダークネイション",
    ["$en_DemonsGate_Standard"] = "デモンズゲイト",
    ["$en_Dyne_Standard"] = "ダイン",
    ["$en_Elena_Standard"] = "イリーナ",
    ["$en_GiNattak_Standard"] = "ギ・ナタタク",
    ["$en_Gigatolis_Standard"] = "ギガトリス",
    ["$en_HeliGunnerCustom_Standard"] = "ヘリガンナーカスタム",
    ["$en_JenovaBirth_Standard"] = "ジェノバ Birth",
    ["$en_JenovaLife_Standard"] = "ジェノバ Life",
    ["$en_LostNumber_Standard"] = "ロストナンバー",
    ["$en_MateriaKeeper_Standard"] = "マテリアキーパー",
    ["$en_MidgarZolom_Standard"] = "ミドガルズオルム",
    ["$en_MythrilGolem_Standard"] = "ミスリルゴーレム",
    ["$en_PalmerMech_Standard"] = "トードエボルブ",
    ["$en_RedDragon_Standard"] = "レッドドラゴン",
    ["$en_Reno_Standard"] = "レノ",
    ["$en_Rude_Standard"] = "ルード",
    ["$en_Rufus_Standard"] = "ルーファウス",
    ["$en_ScrMagArmorCustom_Standard"] = "クリムゾン・メア改",
    ["$en_Soldier3rd_Locche"] = "ローチェ",
    ["$en_Tseng_Standard"] = "ツォン",
    ["$en_VincentValentine_Standard"] = "ガリアンビースト",
    ["$map1230"] = "ミスリルマイン",
    ["$map1350"] = "ジュノン",
    ["$map2610"] = "ニブルヘイム",
    ["$map3110"] = "古代種の神殿",
    ["$menu_Colosseum_Difficulty_MenuTitle"] = "難易度選択",
    ["$menu_button_guide_00_130_001"] = "<button=cancel> 戻る",
    ["$menu_button_guide_00_130_010"] = "<button=cancel> 閉じる",
    ["$menu_mainmenu_0001_0000"] = "SYSTEM",
    ["$menu_mainmenu_0001_0005"] = "TITLE",
    ["$menu_options_0002_0010"] = "EASY",
    ["$menu_options_0002_0011"] = "NORMAL",
    ["$menu_options_0002_0012"] = "HARD",
    ["$menu_options_0002_0034"] = "ADVANCED",
    ["$minigame_cardgame_cardbout_cannot_start_yes"] = "ＯＫ",
    ["$name_plm"] = "パルマー",
    ["$name_scr"] = "スカーレット",
    ["$name_vin"] = "ヴィンセント",
    ["$sys_confirm_window_cancel_button"] = "キャンセル",
}
for n = 1, 14 do JP[string.format("$chapter_number_%04d", n)] = "CHAPTER " .. n end

local asked
local function game(answers)
    asked = {}
    return function(key) asked[#asked + 1] = key; return answers[key] or key end
end

-- Every screen of the real menu, for each memory: the windows the model builds.
local function all_windows(difficulties, current)
    local out = {}
    local m = model.new(memories, {difficulties = difficulties, current = current})
    for page = 1, m:pages() do
        m.page = page
        out[#out + 1] = m:window()
    end
    for _, chapter in ipairs(m.chapters) do
        m.screen, m.chapter = "bosses", chapter
        out[#out + 1] = m:window()
        for _, mem in ipairs(m.by_chapter[chapter]) do
            m:open_memory(mem)
            out[#out + 1] = m:window()
            m.screen = "pick_start"; out[#out + 1] = m:window()
            for phase = 2, #m:phases_of(mem) + 1 do m.phase = phase; m.screen = "start"; out[#out + 1] = m:window() end
            m.phase = 1
            m.screen = "pick_difficulty"; out[#out + 1] = m:window()
        end
    end
    return out
end

local NOTICES = {"RETURN_PENDING", "CORE_REFUSED", "READY", "JUMP_FAILED", "NATIVE_MISSING", "START_FAILED",
    "START_CANCELLED", "LEAVE_FAILED", "STAY_NOTE", "FIGHT_AGAIN", "RETURN_TO_GAME", "STAY", "READY_OK", "CANCEL_START"}
local VALUES = {why = "no native helper"}

-- 1. English: exactly the 1.0.3 text, and nothing fetched but the language probe.
texts.setup{lookup = game({["$menu_pause_0007_0001"] = "Yes"})}
eq(texts.language(), "en", "English game")
local m = model.new(memories, {difficulties = {"Easy", "Normal", "Dynamic", "Hard"}, current = "Hard"})
local w = m:window()
eq(w.body, "Relive Memories", "title")
eq(w.options[1], "Chapter 1: Materia Guardian", "one-boss chapter row")
eq(w.options[3], "Chapter 3 (2 bosses)", "chapter with two bosses")
eq(w.options[8], "More chapters", "next page"); eq(w.options[9], "Close", "close")
m:choose(2); w = m:window()
eq(w.body, "Chapter 3", "bosses title"); eq(w.options[1], "Rude and Elena (Mythril Mine)", "boss row as memories.lua")
eq(w.options[3], "Back", "back")
m:choose(0); w = m:window()
eq(w.body, "Chapter 3: Rude and Elena (Mythril Mine)\nPractice only: nothing earned is kept, and progress since your last save is lost.", "start body")
eq(w.options[1], "Begin", "Begin"); eq(w.options[2], "Start: From the start", "start row")
eq(w.options[3], "Difficulty: Hard", "difficulty row")
m:choose(1); w = m:window()
eq(w.body, "Rude and Elena (Mythril Mine)\nWhere to begin?", "pick start body"); eq(w.options[2], "From phase 2 (70% HP)", "phase row")
m:choose(1); m:choose(2); w = m:window()
eq(w.body, "Difficulty", "difficulty title"); eq(w.options[4], "Hard (your setting)", "own setting"); eq(w.options[3], "Dynamic", "Dynamic")
eq(texts.t("AFTER_FIGHT", {boss = texts.boss(memories[27])}), "Sephiroth Reborn: the memory is over.", "after the fight")
eq(texts.t("LEAVE_FAILED", {why = "x"}), "The way back couldn't start: x\nUse the game's menu: System > Title Screen. Your saves come back as they were.", "leave failed")
eq(texts.t("START_FAILED", {why = "50% done"}), "The memory couldn't be prepared: 50% done\nNothing was changed.", "a % in the reason")
eq(texts.t("CORE_REFUSED", {why = "core_too_old"}), "Relive Memories can't start here: core_too_old", "core refusal")
eq(texts.t("READY_OK"), "OK", "OK"); eq(texts.t("CANCEL_START"), "Cancel", "Cancel")
for _, mem in ipairs(memories) do eq(texts.boss(mem), mem.name, "English boss name " .. mem.id) end
for _, win in ipairs(all_windows({"Easy", "Normal", "Dynamic", "Hard"}, "Normal")) do
    for _, o in ipairs(win.options) do assert(not o:find("[{}]"), "unfilled value: " .. o) end
end
for _, key in ipairs(asked) do eq(key, game_lang.PROBE, "English fetches nothing but the probe") end

-- 2. Japanese, from the game's keys: the game's words, ours in between, IDs unchanged.
texts.setup{lookup = game(JP)}
eq(texts.language(), "ja", "Japanese game")
m = model.new(memories, {difficulties = {"Easy", "Normal", "Dynamic", "Hard"}, current = "Hard"})
w = m:window()
eq(w.body, "記憶の追体験", "title")
eq(w.options[1], "CHAPTER 1：マテリアキーパー", "one-boss chapter row")
eq(w.options[3], "CHAPTER 3（ボス2体）", "chapter with two bosses")
eq(w.options[8], "次のチャプター", "next page"); eq(w.options[9], "閉じる", "close: the game's word without its button tag")
m:choose(2); w = m:window()
eq(w.body, "CHAPTER 3", "bosses title: the game's chapter label")
eq(w.options[1], "ルード＆イリーナ（ミスリルマイン）", "pair with place"); eq(w.options[2], "ミスリルゴーレム", "enemy key")
eq(w.options[3], "戻る", "back")
m:choose(0); w = m:window()
eq(w.options[1], "はじめる", "Begin"); eq(w.options[2], "開始：最初から", "start row"); eq(w.options[3], "難易度：HARD", "difficulty row")
has(w.body, "CHAPTER 3：ルード＆イリーナ（ミスリルマイン）\n", "start title"); has(w.body, "練習専用", "practice note")
m:choose(1); w = m:window()
eq(w.options[2], "フェーズ2から（HP 70%）", "phase row"); has(w.body, "どこから始めますか？", "pick start")
m:choose(1); w = m:window(); eq(w.options[2], "開始：フェーズ2から（HP 70%）", "phase chosen")
m:choose(2); w = m:window()
eq(w.body, "難易度選択", "difficulty title"); eq(w.options[1], "EASY", "Easy"); eq(w.options[3], "ADVANCED", "Dynamic")
eq(w.options[4], "HARD（現在の設定）", "own setting")
m:choose(2); local r = m:choose(0)
eq(r.kind, "start", "Begin"); eq(r.difficulty, "Dynamic", "ID stays English"); eq(r.difficulty_value, 3, "Dynamic value")
eq(r.phase, 2, "phase")
local by_id = {}
for _, mem in ipairs(memories) do by_id[mem.id] = mem end
eq(texts.boss(by_id.Chapt_0004_080), "ボトムスウェル", "Bottomswell: the game's name already")
eq(texts.boss(by_id.Chapt_0011_545_Debug), "ロストナンバー", "Lost Number")
eq(texts.boss(by_id.Chapt_0011_560), "ガリアンビースト（ヴィンセント）", "Galian Beast")
eq(texts.boss(by_id.Chapt_0012_138debug2), "ルード＆イリーナ（コロシアム）", "colosseum: ours")
eq(texts.boss(by_id.Chapt_0013_285), "ツォン＆イリーナ（古代種の神殿）", "Temple")
eq(texts.t("AFTER_FIGHT", {boss = texts.boss(by_id.Chapt_0003_080)}), "ミスリルゴーレム：記憶の追体験が終わりました。", "after the fight")
local leave = texts.t("LEAVE_FAILED", {why = "no native helper"})
has(leave, "「SYSTEM」→「TITLE」", "the game's menu words"); has(leave, "\n詳細：no native helper", "reason on its own line")
-- Every memory has a Japanese name; no window holds English words of ours, an unfilled value or a broken character.
for _, mem in ipairs(memories) do
    local name = texts.boss(mem)
    assert(name ~= mem.name and not name:find("[a-z][a-z][a-z]") or name:find("Birth") or name:find("Life"),
        "Japanese boss name for " .. mem.id .. ": " .. name)
end
local widest = {}
for _, win in ipairs(all_windows({"Easy", "Normal", "Dynamic", "Hard"}, "Normal")) do
    for _, text in ipairs({win.body, table.unpack(win.options)}) do
        assert(utf8.len(text), "valid UTF-8: " .. text)
        assert(not text:find("[{}]"), "unfilled value: " .. text)
    end
    for _, o in ipairs(win.options) do
        local cols = game_lang.width(o)
        if cols > (widest[win.screen] or {0})[1] then widest[win.screen] = {cols, o} end
    end
end
for _, name in ipairs(NOTICES) do
    local text = texts.t(name, VALUES)
    assert(utf8.len(text) and not text:find("[{}]"), name .. ": " .. text)
    assert(text ~= texts.words[name].en, name .. " is Japanese")
end
-- 3. Row widths (columns; a full-width character counts 2). The 7-row chapter list stays as narrow as the English
--    one (widest 27: "Chapter 1: Materia Guardian"). Boss rows: the widest English one is 32 columns ("Forgotten
--    Specimen (Lost Number)"); Japanese may reach 34 (17 full-width characters), still no wider on screen, as the
--    game's Latin letters are narrower than half a full-width character.
assert(widest.chapters[1] <= 27, "chapter rows: " .. widest.chapters[2] .. " " .. widest.chapters[1])
assert(widest.bosses[1] <= 34, "boss rows: " .. widest.bosses[2] .. " " .. widest.bosses[1])
assert(widest.start[1] <= 32, "start rows: " .. widest.start[2] .. " " .. widest.start[1])
print(string.format("texts_test: widest Japanese rows: chapters %d (%s), bosses %d (%s), start %d (%s)",
    widest.chapters[1], widest.chapters[2], widest.bosses[1], widest.bosses[2], widest.start[1], widest.start[2]))

-- 4. Japanese with no key answering (a key the game lost): our Japanese words throughout.
local probe_only = {["$menu_pause_0007_0001"] = "はい"}
texts.setup{lookup = game(probe_only)}
eq(texts.t("CLOSE"), "閉じる", "fallback Close"); eq(texts.chapter(12), "CHAPTER 12", "fallback chapter")
eq(texts.difficulty("Dynamic"), "ADVANCED", "fallback difficulty")
eq(texts.boss(by_id.Chapt_0009_630), "クリムゾン・メア改（スカーレット）", "fallback composite name")
eq(texts.boss(by_id.Chapt_0002_180), "ミドガルズオルム", "fallback plain name")
has(texts.t("STAY_NOTE"), "「SYSTEM」→「TITLE」", "fallback menu path")

-- 5. The setting: language = en keeps English on a Japanese game; ja gives Japanese before the game answers.
texts.setup{force = "en", lookup = game(JP)}
eq(texts.t("MENU_TITLE"), "Relive Memories", "forced English"); eq(texts.boss(by_id.Chapt_0003_080), "Mythril Golem", "forced English name")
eq(#asked, 0, "forced English asks nothing")
texts.setup{force = "ja", lookup = game({})}
eq(texts.t("BEGIN"), "はじめる", "forced Japanese"); eq(texts.difficulty("Easy"), "EASY", "forced Japanese difficulty")

-- 6. Another language: the game's words where there is a key, English for the rest.
texts.setup{lookup = game({["$menu_pause_0007_0001"] = "Oui", ["$en_MythrilGolem_Standard"] = "Golem de mithril",
    ["$chapter_number_0003"] = "Chapitre 3", ["$menu_options_0002_0011"] = "Normal"})}
eq(texts.t("MEMORY_ROW", {chapter = texts.chapter(3), boss = texts.boss(by_id.Chapt_0003_080)}), "Chapitre 3: Golem de mithril", "French row")
eq(texts.boss(by_id.Chapt_0003_040), "Rude and Elena (Mythril Mine)", "composite name stays English")
eq(texts.t("BEGIN"), "Begin", "ours stays English")

-- 7. An unknown difficulty ID and a boss outside the table show as they are.
eq(texts.difficulty("Classic"), "Classic", "unknown difficulty")
eq(texts.boss({id = "new", name = "New Boss"}), "New Boss", "unknown memory")

texts.setup() -- back to the game's answer (none offline: English) for the tests after this one
print("texts_test ok")
