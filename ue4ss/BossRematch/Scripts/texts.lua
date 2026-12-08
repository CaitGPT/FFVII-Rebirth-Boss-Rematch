-- Boss Rematch: player-facing text, in one place for the Relive Memories menu and its notices.
--
-- Every text follows the game's text language (Options > Language Text & Audio > Text & Subtitles) through game_lang:
-- English is shown exactly as written here (never fetched from the game); Japanese uses the game's own word where the
-- game has one (`key`, fetched by UEndMenuAPI:GetString in the player's language) and our `ja` otherwise; any other
-- language gets the game's words where a key exists and English for the rest. Values are filled by name ({chapter},
-- {boss}, ...) so each language keeps its own word order. Lines marked "-- ours" are our own Japanese, for a native
-- speaker to check. GetString runs on the game thread: call these from game-thread code only (the menu and its notices
-- are all built there).
--
-- Difficulty names stay English inside the mod ("Easy", "Normal", "Hard", "Dynamic": the core's rules, the run and the
-- override use them as IDs); only texts.difficulty() turns one into the word the player sees.
local game_lang = require("game_lang")

local M = {}

M.words = {
    MENU_TITLE = {en = "Relive Memories", ja = "記憶の追体験"}, -- ours
    -- The short menu (owner, 2026-11-28): chapters, then a chapter's bosses, then the start screen with Begin first.
    MEMORY_ROW = {en = "{chapter}: {boss}", ja = "{chapter}：{boss}"},
    CHAPTER_ROW = {en = "{chapter} ({count} bosses)", ja = "{chapter}（ボス{count}体）"}, -- ours
    -- The chapter label alone ("Chapter 3"); in other languages the game's own label ($chapter_number_0003).
    CHAPTER = {en = "Chapter {n}", ja = "CHAPTER {n}"},
    MORE_CHAPTERS = {en = "More chapters", ja = "次のチャプター"}, -- ours
    EARLIER_CHAPTERS = {en = "Earlier chapters", ja = "前のチャプター"}, -- ours
    START_TITLE = {en = "{chapter}: {boss}", ja = "{chapter}：{boss}"},
    START_ROW = {en = "Start: {start}", ja = "開始：{start}"}, -- ours
    DIFFICULTY_ROW = {en = "Difficulty: {difficulty}", ja = "難易度：{difficulty}"}, -- ours (the game's word 難易度)
    PRACTICE_SHORT = {en = "Practice only: nothing earned is kept, and progress since your last save is lost.",
        ja = "練習専用です。ここで得たものは持ち帰れず、最後にセーブしたあとの進行状況は保存されません。"}, -- ours
    NO_MEMORIES = {en = "No memories are ready yet.", ja = "追体験できる記憶はまだありません。"}, -- ours
    CLOSE = {en = "Close", key = "$menu_button_guide_00_130_010", ja = "閉じる"},
    BACK = {en = "Back", key = "$menu_button_guide_00_130_001", ja = "戻る"},
    WHERE_TO_BEGIN = {en = "Where to begin?", ja = "どこから始めますか？"}, -- ours
    FROM_START = {en = "From the start", ja = "最初から"}, -- ours
    PHASE_FROM = {en = "From phase {phase} ({hp}% HP)", ja = "フェーズ{phase}から（HP {hp}%）"}, -- ours
    -- The Colosseum's difficulty picker title (難易度選択): the same kind of screen.
    DIFFICULTY_TITLE = {en = "Difficulty", key = "$menu_Colosseum_Difficulty_MenuTitle", ja = "難易度選択"},
    DIFFICULTY_CURRENT = {en = "{difficulty} (your setting)", ja = "{difficulty}（現在の設定）"}, -- ours
    BEGIN = {en = "Begin", ja = "はじめる"}, -- ours
    RETURN_PENDING = {en = "A rematch's return is still pending. Return to the title screen to finish it first.",
        ja = "前回の追体験から戻る処理が終わっていません。先にタイトル画面に戻って完了させてください。"}, -- ours
    -- {why}: the reason, in English (a diagnostic: it names the failing part, sometimes a file path). Japanese puts it
    -- on its own last line after 詳細 ("details").
    CORE_REFUSED = {en = "Relive Memories can't start here: {why}",
        ja = "ここでは記憶の追体験を始められません。\n詳細：{why}"}, -- ours
    -- Starting: the graft is in the autosave slot, every save file is backed up (machine_press = point only).
    READY = {en = "The memory is ready. Operate the machine again to go to it (by way of the title screen).\n"
            .. "Progress since your last save is not kept: save first if you need it.",
        ja = "記憶の準備ができました。もう一度マシンを操作すると、タイトル画面を経由して移動します。\n"
            .. "最後にセーブしたあとの進行状況は保存されません。必要なら先にセーブしてください。"}, -- ours
    JUMP_FAILED = {en = "The memory couldn't start: {why}\n"
            .. "Your saves are as they were until you cancel or the game returns to the title.",
        ja = "記憶を開始できませんでした。キャンセルするかタイトル画面に戻ると、セーブデータは元に戻ります。\n"
            .. "詳細：{why}"}, -- ours
    NATIVE_MISSING = {en = "Relive Memories can't start a memory here: {why}\nNothing was changed.",
        ja = "ここでは記憶を開始できません。何も変更していません。\n詳細：{why}"}, -- ours
    READY_OK = {en = "OK", key = "$minigame_cardgame_cardbout_cannot_start_yes", ja = "ＯＫ"},
    -- After the fight (owner, 2026-11-28).
    AFTER_FIGHT = {en = "{boss}: the memory is over.", ja = "{boss}：記憶の追体験が終わりました。"}, -- ours
    FIGHT_AGAIN = {en = "Fight again", ja = "もう一度戦う"}, -- ours
    RETURN_TO_GAME = {en = "Return to your game", ja = "自分のゲームに戻る"}, -- ours
    STAY = {en = "Stay here for now", ja = "しばらくここに残る"}, -- ours
    -- {system} and {title}: the game's own main-menu words (SYSTEM, TITLE in Japanese), filled by texts.t.
    LEAVE_FAILED = {en = "The way back couldn't start: {why}\n"
            .. "Use the game's menu: System > Title Screen. Your saves come back as they were.",
        ja = "元のゲームに戻れませんでした。メニューの「{system}」→「{title}」で戻ってください。セーブデータは元に戻ります。\n"
            .. "詳細：{why}", menu_path = true}, -- ours
    STAY_NOTE = {en = "Return any time from the game's menu: System > Title Screen. Your saves come back as they were.",
        ja = "メニューの「{system}」→「{title}」でいつでも戻れます。セーブデータは元に戻ります。", menu_path = true}, -- ours
    CANCEL_START = {en = "Cancel", key = "$sys_confirm_window_cancel_button", ja = "キャンセル"},
    START_FAILED = {en = "The memory couldn't be prepared: {why}\nNothing was changed.",
        ja = "記憶を準備できませんでした。何も変更していません。\n詳細：{why}"}, -- ours
    START_CANCELLED = {en = "Cancelled. Your saves are as they were.",
        ja = "キャンセルしました。セーブデータは元のままです。"}, -- ours
    -- The game's Options difficulty names (EASY, NORMAL, HARD, ADVANCED in Japanese).
    DIFFICULTY_Easy = {en = "Easy", key = "$menu_options_0002_0010", ja = "EASY"},
    DIFFICULTY_Normal = {en = "Normal", key = "$menu_options_0002_0011", ja = "NORMAL"},
    DIFFICULTY_Hard = {en = "Hard", key = "$menu_options_0002_0012", ja = "HARD"},
    DIFFICULTY_Dynamic = {en = "Dynamic", key = "$menu_options_0002_0034", ja = "ADVANCED"},
}

-- The main-menu path in LEAVE_FAILED and STAY_NOTE: the game's System and Title Screen words.
M.MENU_PATH = {system = {"$menu_mainmenu_0001_0000", "SYSTEM"}, title = {"$menu_mainmenu_0001_0005", "TITLE"}}

-- Boss names by memory id. `key`: the game's enemy name ($en_<spec>, BattleCharaSpec TextLabel, Resident table), in
-- every language. A name the game doesn't have as one word is put together for Japanese from the game's words
-- (`ja` pattern; each part {key, Japanese if the key gives nothing}); other languages keep memories.lua's English name.
-- `ja` beside a key is only the fallback when the key gives nothing. Where the game's Japanese enemy name already is the
-- English qualifier (Terror of the Deep = ボトムスウェル, Forgotten Specimen = ロストナンバー) the key alone is enough.
local RUDE, ELENA = {"$en_Rude_Standard", "ルード"}, {"$en_Elena_Standard", "イリーナ"}
local ROCHE = {"$en_Soldier3rd_Locche", "ローチェ"}
local TEMPLE = {"$map3110", "古代種の神殿"}
local COLOSSEUM = {false, "コロシアム"} -- ours: the word the game's own objectives use; the place's key is longer
M.BOSSES = {
    Chapt_0001_070 = {key = "$en_MateriaKeeper_Standard", ja = "マテリアキーパー"},
    Chapt_0002_180 = {key = "$en_MidgarZolom_Standard", ja = "ミドガルズオルム"},
    Chapt_0003_040 = {ja = "{a}＆{b}（{place}）", a = RUDE, b = ELENA, place = {"$map1230", "ミスリルマイン"}},
    Chapt_0003_080 = {key = "$en_MythrilGolem_Standard", ja = "ミスリルゴーレム"},
    Chapt_0004_080 = {key = "$en_BottomSwell_Standard", ja = "ボトムスウェル"},
    Chapt_0004_660 = {ja = "{a}（{place}）", a = ROCHE, place = {"$map1350", "ジュノン"}},
    Chapt_0005_080 = {key = "$en_JenovaBirth_Standard", ja = "ジェノバ Birth"},
    Chapt_0006_0600 = {key = "$en_CatchMech_Standard", ja = "セイザースネイル"},
    Chapt_0007_090 = {key = "$en_HeliGunnerCustom_Standard", ja = "ヘリガンナーカスタム"},
    Chapt_0007_350 = {key = "$en_Gigatolis_Standard", ja = "ギガトリス"},
    Chapt_0008_600 = {key = "$en_Dyne_Standard", ja = "ダイン"},
    Chapt_0008_610 = {ja = "{a}（{b}）", a = {"$en_PalmerMech_Standard", "トードエボルブ"}, b = {"$name_plm", "パルマー"}},
    Chapt_0009_420 = {key = "$en_BiologicalBoss_Standard", ja = "サンプル：Ｈ１０２４"},
    Chapt_0009_630 = {ja = "{a}（{b}）", a = {"$en_ScrMagArmorCustom_Standard", "クリムゾン・メア改"},
        b = {"$name_scr", "スカーレット"}},
    Chapt_0010_280 = {key = "$en_GiNattak_Standard", ja = "ギ・ナタタク"},
    Chapt_0011_545_Debug = {key = "$en_LostNumber_Standard", ja = "ロストナンバー"},
    Chapt_0011_560 = {ja = "{a}（{b}）", a = {"$en_VincentValentine_Standard", "ガリアンビースト"},
        b = {"$name_vin", "ヴィンセント"}},
    Chapt_0011_800 = {ja = "{a}（{place}）", a = ROCHE, place = {"$map2610", "ニブルヘイム"}},
    Chapt_0012_138debug1 = {ja = "{a}（{place}）", a = {"$en_Aps_Standard", "アプス"}, place = COLOSSEUM},
    Chapt_0012_138debug2 = {ja = "{a}＆{b}（{place}）", a = RUDE, b = ELENA, place = COLOSSEUM},
    -- No place: the only Rufus fight, and the row stays narrow (30 columns).
    Chapt_0012_138debug3 = {ja = "{a}＆{b}", a = {"$en_Rufus_Standard", "ルーファウス"},
        b = {"$en_DarkNation_Standard", "ダークネイション"}},
    Chapt_0013_180 = {key = "$en_RedDragon_Standard", ja = "レッドドラゴン"},
    Chapt_0013_265 = {ja = "{a}＆{b}（{place}）", a = {"$en_Reno_Standard", "レノ"}, b = RUDE, place = TEMPLE},
    Chapt_0013_285 = {ja = "{a}＆{b}（{place}）", a = {"$en_Tseng_Standard", "ツォン"}, b = ELENA, place = TEMPLE},
    Chapt_0013_440 = {key = "$en_DemonsGate_Standard", ja = "デモンズゲイト"},
    Chapt_0014_060 = {key = "$en_JenovaLife_Standard", ja = "ジェノバ Life"},
    Chapt_0014_065_Debug = {key = "$en_BizarroSephiroth_Standard", ja = "リバース＝セフィロス"},
}

-- opts: force ("auto", "en", "ja": settings.txt `language`), log(line), lookup(key) -> text (tests).
function M.setup(opts)
    opts = opts or {}
    M.L = game_lang.new({words = M.words, force = opts.force, log = opts.log, lookup = opts.lookup})
    return M.L
end
M.setup()

function M.language() return M.L:language() end

-- A text by name, values filled in by name.
function M.t(name, values)
    local w = M.words[name]
    if w and w.menu_path and not M.L:english() then
        local v = {}
        for k, x in pairs(values or {}) do v[k] = x end
        for k, part in pairs(M.MENU_PATH) do v[k] = M.L:game(part[1], 40) or part[2] end
        values = v
    end
    return M.L:t(name, values)
end

-- "Chapter 3"; in other languages the game's own chapter label.
function M.chapter(n)
    if not M.L:english() and type(n) == "number" and n >= 0 and n == math.floor(n) then
        local label = M.L:game(string.format("$chapter_number_%04d", math.floor(n)), 40)
        if label then return label end
    end
    return M.t("CHAPTER", {n = math.tointeger(n) or n})
end

-- The word shown for a difficulty ID ("Easy", "Normal", "Hard", "Dynamic"); an unknown ID as it is.
function M.difficulty(id)
    if M.words["DIFFICULTY_" .. tostring(id)] then return M.t("DIFFICULTY_" .. tostring(id)) end
    return tostring(id)
end

-- A memory's boss name: memories.lua's English name, or the game's words.
function M.boss(memory)
    local name = memory and memory.name or ""
    local L = M.L
    if L:english() then return name end
    local r = memory and M.BOSSES[memory.id]
    if not r then return name end
    if r.key then return L:game(r.key, 40) or (L:japanese() and r.ja) or name end
    if not L:japanese() then return name end
    local values = {}
    for _, part in ipairs({"a", "b", "place"}) do
        local p = r[part]
        if p then values[part] = (p[1] and L:game(p[1], 40)) or p[2] end
    end
    return game_lang.fill(r.ja, values)
end

return M
