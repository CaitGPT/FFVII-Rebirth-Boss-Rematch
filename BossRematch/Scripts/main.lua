-- Boss Rematch (in game: Relive Memories). Chadley's little machine (FA0719_00_ChadleyVehicle) gets a prompt that opens the
-- Relive Memories menu. The machine's part began as Simulator Upgrade's (docs/machine/). Chadley and the machine stay where the
-- game puts them, and Chadley's Talk still opens the simulator.
--
-- Runs in the mod base's Lua host: everything here is on the game's thread, a little each frame. What touches the player's saves
-- is C++ on a thread of its own (Saves), and so are the parts in the game's code (Native): native/src/script.cpp.
local logic = require("machine_logic")

local MACHINE_CLASS = "/Game/BluePrint/Character/Property/FA0719_00_ChadleyVehicle_Standard.FA0719_00_ChadleyVehicle_Standard_C"
local CHARACTER_CLASS = "/Script/Engine.Character"
local PROMPT = "$level_action_operation" -- "Operate"; settings.txt machine_prompt overrides it

local TICK_MS = 2000
local LOOP_MS = 250
local SCAN_RADIUS_CM = 3000
local CHADLEY_SEARCH_CM = 300
local ICON_ABOVE_MACHINE_CM = 70 -- the glyph's anchor above the machine's origin (its feet); the glyph draws a little above it

local MOD_DIR = debug.getinfo(1, "S").source:match("^@(.*[\\/])[Ss]cripts[\\/]") or ""

local function log(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    print((table.concat(parts, "  "):gsub("%s+$", "")))
end

-- settings.txt: machine_enabled = off turns the machine's prompt off; machine_prompt = <text id> picks its text; field_load = off
-- goes in and out by the title screen; language = en or ja, or auto for the game's.
local settings = {machine = true, prompt = PROMPT, field_load = true, language = "auto"}
do
    local f = io.open(MOD_DIR .. "settings.txt", "rb")
    if f then
        for line in f:lines() do
            local key, value = line:match("^%s*([%w_]+)%s*=%s*(%S+)")
            if key == "machine_enabled" then settings.machine = value:lower() ~= "off" end
            if key == "machine_prompt" then settings.prompt = value end
            if key == "field_load" then settings.field_load = value:lower() ~= "off" end
            if key == "language" then settings.language = value:lower() end
        end
        f:close()
    end
end

local relive_window = require("relive_window")
local texts = require("texts")
-- The menu's words in the game's text language (texts.lua, game_lang.lua); asked of the game on the first menu.
texts.setup{force = settings.language, log = function(line) log("language", line) end}
local rematch_run = require("rematch_run")
local rematch_game = require("rematch_game")
rematch_game.sound.log = function(...) log("rematch", ...) end -- sound categories reset (sound_reset.lua)
-- A chosen memory waiting for the next tick; then the one being prepared: {choice, memory, covered}; then the rematch:
-- {stage = "ready" | "running", plan, memory, slot, run}. Ready: its save is in the autosave slot and every file is backed up.
local pending_start, preparing, rematch = nil, nil, nil
local begin_cover = nil -- the black put up at Begin's press: {covered, at, calls}, until start_rematch runs
local again_cover = nil -- the same for Fight again: {covered, at, calls}, until the graft is rebuilt and loaded
-- The game held from the choice until the load has restarted the world: nothing happens to the player behind the black, and the
-- main menu can't open there. holding_due() says for how long; the loop lets go as soon as it says no, whatever ended it.
local returning = nil -- Return to your game by the field load: the files going back, under the cover
local field_back = false -- the player's save loading after Return to your game
local function holding_due()
    return pending_start ~= nil or begin_cover ~= nil or preparing ~= nil or again_cover ~= nil or returning ~= nil or field_back
        or (rematch ~= nil and rematch.field_loading ~= nil)
end
local function hold(on)
    if on == rematch_game.holding then return end
    local ok, why = rematch_game.hold(on)
    log("rematch", on and "game held" or "game let go", tostring(ok), tostring(why or ""))
end
local menu
do
    local ok_mem, memories = pcall(require, "memories")
    menu = require("relive_menu").new{
        game = relive_window,
        memories = ok_mem and memories or {},
        -- Hard only once the player's own save has finished the story (owner, 2026-11-23): read before any graft loads.
        difficulties = function()
            local out = {"Easy", "Normal", "Dynamic"}
            if relive_window.is_flag("stfComn_Release_ChapterSelect") then out[#out + 1] = "Hard" end
            return out
        end,
        allows = function()
            if Saves.State() ~= "" then return false, "return_pending" end
            return true
        end,
        -- Begin: the start runs on the next tick, with the menu closed (start_rematch).
        -- The black goes up here, in the game-thread call that read the choice and hid the window. From the next loop
        -- (250 ms later, longer when the game hitched) it trailed the window by 0.7-2.1 s (cover turn 3, 2026-12-06).
        on_start = function(choice)
            log("rematch requested", choice.memory, "phase", choice.phase, choice.difficulty)
            pending_start = choice
            if not begin_cover and settings.field_load then
                local covered, cwhy = rematch_game.cover(true)
                begin_cover = {covered = covered, at = os.clock(), calls = 0}
                hold(true)
                log("rematch", "begin cover", tostring(covered), tostring(cwhy or ""), "at the choice",
                    string.format("t=%.2f", os.clock()))
            end
        end,
        log = function(...) log("menu", ...) end,
    }
end
for _, name in ipairs({"ESCAPE", "BACKSPACE"}) do
    if Key and Key[name] then pcall(RegisterKeyBind, Key[name], function() if menu:is_open() then menu:back() end end) end
end
-- The interact key on the keyboard, for the prompt press. The game's IsInputKeyDown didn't see
-- the harness's keyboard in turn 17 (the pad, yes); key binds do. Only while our prompt shows.
local prompt
if Key and Key.E then
    pcall(RegisterKeyBind, Key.E, function()
        if prompt and prompt.shown and not menu:is_open() then prompt.pressed = true end
    end)
end

local function valid(o)
    if o == nil then return false end
    local ok, result = pcall(function() return o:IsValid() end)
    return ok and result == true
end

local function path_of(o)
    local full = o:GetFullName()
    return full:match("^%S+ (.+)$") or full
end

local function copy(v) return {X = v.X, Y = v.Y, Z = v.Z} end

-- The controlled pawn once a save is loaded: a party character (PC0000 Cloud...) or what they ride (VE0009...),
-- as Battle Meters finds it. Nothing else is called before one is seen: game calls from the title screen have
-- crashed this game.
local STATICS = "/Script/Engine.Default__GameplayStatics"
local engine, controller, next_controller_search = nil, nil, 0
local function player_pawn()
    local pawn = nil
    if not valid(engine) then engine = FindFirstOf("GameEngine") end
    local viewport = valid(engine) and engine.GameViewport or nil
    local statics = StaticFindObject(STATICS)
    if valid(viewport) and valid(statics) then
        pcall(function() pawn = statics:GetPlayerPawn(viewport, 0) end)
    end
    if not valid(pawn) then
        if not valid(controller) and os.time() >= next_controller_search then
            next_controller_search = os.time() + 10
            controller = FindFirstOf("EndPlayerControllerBP_C")
        end
        pawn = valid(controller) and controller.Pawn or nil
    end
    if not valid(pawn) then return nil end
    return rematch_game.party_class(pawn) and pawn or nil
end

local database = nil
local function db()
    database = valid(database) and database or StaticFindObject("/Script/EndGame.Default__EndDataBaseAPI")
    return valid(database) and database or nil
end
local function unlocked()
    local database = db()
    if not database then return false end
    return logic.unlocked(function(flag)
        local ok, result = pcall(function() return database:IsStoryFlag(FName(flag)) end)
        return ok and result == true
    end, rematch_game.step())
end

local ALL_OBJECT_TYPES = {}
for i = 0, 31 do ALL_OBJECT_TYPES[#ALL_OBJECT_TYPES + 1] = i end
local kismet = nil

-- Actors of one class within a radius: a physics overlap, about a millisecond, where a search of every object
-- costs 100-200 ms.
local function overlap(context, centre, radius, class)
    kismet = valid(kismet) and kismet or StaticFindObject("/Script/Engine.Default__KismetSystemLibrary")
    if not valid(kismet) or not valid(class) then return {} end
    local hits = {}
    local ok = kismet:SphereOverlapActors(context, centre, radius, ALL_OBJECT_TYPES, class, {}, hits)
    if not ok then return {} end
    local actors = {}
    for i = 1, #hits do
        local a = hits[i]
        if type(a) == "userdata" and a.get then a = a:get() end
        if valid(a) then actors[#actors + 1] = a end
    end
    return actors
end

-- Each machine near the player, by object path: its place, Chadley's beside it, and where the glyph shows. And the prompt:
-- shown by us, a press key held at the last read, a press waiting for the loop.
local prompt_spots = {}
prompt = {shown = false, held = true, pressed = false, icon = nil}

-- The game's own jump to the title (Resident Action actCmn_JumpToTitlB, a Type 17 location jump to 0005-TITLB), where the
-- rematch's save is the newest and the title's Continue loads it.
local TITLE_ACTION = "actCmn_JumpToTitlB"

local function find_chadley(context, machine_location)
    local candidates = {}
    for _, a in ipairs(overlap(context, machine_location, CHADLEY_SEARCH_CM, StaticFindObject(CHARACTER_CLASS))) do
        candidates[#candidates + 1] = {class = rematch_game.class_name(a) or "", location = a:K2_GetActorLocation(), actor = a}
    end
    local pick = logic.pick_chadley(machine_location, candidates)
    return pick and pick.actor or nil
end

-- The zone is measured from the machine, clear of Chadley's Talk (machine_logic.at_prompt); the glyph shows straight above
-- the machine (owner, 2026-12-01: out beside it, it floated in mid-air).
local function tend(pawn, machine)
    local key = path_of(machine)
    local ml = machine:K2_GetActorLocation()
    local chadley = find_chadley(pawn, ml)
    if not prompt_spots[key] then log("machine", key, chadley and "beside " .. path_of(chadley) or "no Chadley") end
    prompt_spots[key] = {X = ml.X, Y = ml.Y, Z = ml.Z, chadley = chadley and copy(chadley:K2_GetActorLocation()) or nil,
        icon = {X = ml.X, Y = ml.Y, Z = ml.Z + ICON_ABOVE_MACHINE_CM}}
end

local probed = false
local function tick()
    -- No machine in a fight, and no object calls there either: two crashes in UE4SS (a name read on a null object,
    -- UE4SS+4878aa) came about a minute into rematch fights, 2026-11-26, while this read the pawn each tick.
    if rematch_game.in_battle() then return end
    local pawn = player_pawn()
    if not pawn then prompt_spots = {}; return end -- title screen, loading or battle
    if not probed then
        probed = true
        log("field load", Native.FieldLoadProbe())
    end
    local seen = {}
    if settings.machine and unlocked() then
        for _, machine in ipairs(overlap(pawn, pawn:K2_GetActorLocation(), SCAN_RADIUS_CM, StaticFindObject(MACHINE_CLASS))) do
            seen[path_of(machine)] = true
            tend(pawn, machine)
        end
    end
    for key in pairs(prompt_spots) do
        if not seen[key] then prompt_spots[key] = nil end
    end
end

-- The rematch, from Begin to the fight.
local function memory_by_id(id)
    local ok, list = pcall(require, "memories")
    for _, m in ipairs(ok and list or {}) do if m.id == id then return m end end
    return nil
end

-- Every file back: the difficulty first (nothing in the game clears the override on a load), then the files.
local function files_back_begin()
    local cleared, cwhy = rematch_game.clear_difficulty()
    log("rematch", "difficulty override cleared", tostring(cleared), cwhy)
    Saves.Return()
end

local function files_back_end(why, ok, result)
    log("rematch", "files put back", why, tostring(ok), result)
    if rematch.run then rematch.run:stop_frames("the rematch ended") end
    rematch = nil
    return ok
end

-- In one go, the game waiting (7-9 s): for the title and for another save loaded, where the game must not read or write a save
-- before the player's files are back.
local function put_back(why)
    files_back_begin()
    local ok, result = Saves.Result(true)
    return files_back_end(why, ok, result)
end

local load_rematch -- below: the native title jump
local offer_after -- below: Fight again / Return to your game
local uncover_after_load = nil -- the cover from Return to your game, down once the player's party stands again
local continue_at_title = false -- Return to your game by the title: files back at the splash, Continue once the menu shows

local function not_started(why, covered)
    log("rematch", "not prepared", why)
    if covered then log("rematch", "begin cover down", tostring(rematch_game.cover(false))) end
    menu:show_notice(texts.t("START_FAILED", {why = why}), {texts.t("CLOSE")})
end

-- The backup and the rematch's save take 2-15 s on their own thread. The game is held meanwhile.
local function start_rematch(choice, covered)
    local status = rematch_game.action_status()
    log("native", "difficulty " .. rematch_game.difficulty_status(), "action " .. status, "field load " .. rematch_game.field_load_status())
    if status ~= "ok" then
        if covered then rematch_game.cover(false) end
        menu:show_notice(texts.t("NATIVE_MISSING", {why = status}), {texts.t("CLOSE")})
        return
    end
    local memory = memory_by_id(choice.memory)
    if not (memory and memory.checkpoint) then return not_started("no checkpoint for " .. tostring(choice.memory), covered) end
    Saves.Begin(rematch_game.documents() or "", memory.checkpoint, choice.memory)
    preparing = {choice = choice, memory = memory, covered = covered, at = os.clock()}
    hold(true)
end

-- From the loop: once the files are ready, straight to the memory (owner, 2026-11-28).
local function tend_preparing()
    local ok, text, slot = Saves.Result()
    if ok == nil then return end
    local p = preparing
    preparing = nil
    if not ok then return not_started(text, p.covered) end
    rematch = {stage = "ready", memory = p.memory, plan = p.choice, slot = slot, pawn_seen = true}
    log("rematch", "ready", "slot " .. slot, text, string.format("%.1f s", os.clock() - p.at))
    load_rematch()
    if p.covered and not (rematch and rematch.covered) then
        log("rematch", "begin cover down", "no field load", tostring(rematch_game.cover(false)))
    end
end

local function rematch_ready() return rematch ~= nil and rematch.stage == "ready" end

-- The HUD's own field-action prompt, shown while the player stands at a machine's front spot; nothing is
-- spawned, so nothing can stay registered and take a later Talk press. Hidden in battle, with the menu open, and away.
local MENU_API = "/Script/EndGame.Default__EndMenuAPI"
-- What shows: the HUD's field-action text (BPShowFieldAction showed nothing in turn 17, kept in case it does elsewhere)
-- and the field target icon above the machine (ShowFieldTargetIcon: seen in turn 17, a round button icon). The icon's
-- name is the prompt's text ID, in case the icon shows it. ICON_ON = EEndMenuFieldTargetState.On, ICON_BUTTON =
-- EEndMenuFieldTargetIconType.Triangle (the field's interact button on a pad).
local ICON_ON, ICON_BUTTON, ICON_HEIGHT_CM = 1, 0, 80
local function show_prompt(on, spot, pawn)
    if on == prompt.shown then return end
    local api = StaticFindObject(MENU_API)
    if not valid(api) then return end
    local ok, err = pcall(function()
        if on then
            api:BPShowFieldAction(settings.prompt)
            local at = spot.icon or {X = spot.X, Y = spot.Y, Z = spot.Z + ICON_HEIGHT_CM}
            local icon = api:ShowFieldTargetIcon(pawn, at, ICON_ON, ICON_BUTTON, FName(settings.prompt))
            prompt.icon = valid(icon) and icon or nil
        else
            api:HideFieldAction()
            if valid(prompt.icon) then api:HideFieldTargetIcon(prompt.icon) end
            prompt.icon = nil
        end
    end)
    prompt.shown = on and ok
    prompt.held = true -- a key already down when the prompt appears doesn't count until it is let go
    log("prompt", on and "shown" or "hidden", tostring(ok), tostring(err or ""), "icon", tostring(prompt.icon ~= nil))
end

local function tend_prompt()
    if next(prompt_spots) == nil and not prompt.shown then return end
    local near, pawn = nil, nil
    if not menu:busy() and not rematch_game.in_battle() then
        pawn = player_pawn()
        local at = pawn and pawn:K2_GetActorLocation() or nil
        for _, spot in pairs(prompt_spots) do
            if logic.at_prompt(at, spot) then near = spot; break end
        end
    end
    show_prompt(near ~= nil, near, pawn)
end

-- Right after Begin (owner, 2026-11-28; before, a second press on the machine): the game's own jump to the title
-- (actCmn_JumpToTitlB), run by the native helper through the game's Action runner (owner's option d, 2026-11-27). At
-- the title, at_title() renews the graft over the jump's autosave and loads it. Turn 17: the title menu's Continue
-- called from the field fails, and no Lua route runs an Action row. A press on the machine while a rematch is still
-- Ready (the jump failed and wasn't cancelled) tries the jump again.
-- Into the memory: by the field load when the helper has it (no title screen); otherwise, or if it can't start, by
-- the title jump. The graft is already in the autosave slot (slot 000).
local function by_title()
    hold(false) -- the game's action runs in the game's own time
    local ok, why = rematch_game.run_action(TITLE_ACTION)
    log("rematch", "title jump (native)", tostring(ok), tostring(why or ""))
    return ok, why
end

-- The native field load shows no loading screen: the old world's last frame stays, frozen and fading, until the new
-- world draws (follow-up recording, 2026-12-05: 6 s at Demon Gate, 40 s at Lost Number). So the cover goes up at
-- the press, and the graft counts as loaded only once a party stands at least NEW_WORLD_CM from where it stood then
-- (every memory is far from where a player can stand), or after NEW_WORLD_MAX seconds. Fight again starts in the memory
-- itself, so it has no such point. The run takes the cover down after the arrival (rematch_run: streamed in).
local NEW_WORLD_CM, NEW_WORLD_MAX, BEGIN_COVER_MAX = 5000, 45, 120
local function cover_down(why)
    if rematch and rematch.covered then
        local ok, err = rematch_game.cover(false)
        log("rematch", "begin cover down", why, tostring(ok), tostring(err or ""))
        rematch.covered = false
    end
end
local function far_from(here, from)
    if not (here and from) then return false end
    return logic.distance({X = here.x, Y = here.y, Z = here.z}, {X = from.x, Y = from.y, Z = from.z}) >= NEW_WORLD_CM
end

load_rematch = function()
    if settings.field_load and rematch_game.field_load_status() == "ok" then
        rematch.from = (not rematch.again) and rematch_game.location() or nil
        rematch.begin_at = os.clock()
        local covered, cwhy = rematch_game.cover(true)
        rematch.covered = covered and true or false
        log("rematch", "begin cover", tostring(covered), tostring(cwhy or ""))
        local ok, why = rematch_game.field_load(0)
        log("rematch", "field load (native)", tostring(ok), tostring(why or ""))
        if ok then rematch.field_loading = "in"; return end
        cover_down("field load refused")
    end
    local ok, why = by_title()
    if ok then return end
    menu:show_notice(texts.t("JUMP_FAILED", {why = tostring(why)}), {texts.t("CANCEL_START"), texts.t("CLOSE")}, function(choice_index)
        if choice_index == 0 and rematch and rematch.stage == "ready" then
            put_back("the jump failed, cancelled")
            menu:show_notice(texts.t("START_CANCELLED"), {texts.t("CLOSE")})
        end
    end)
end

local function on_prompt_press()
    show_prompt(false)
    if rematch_ready() then
        load_rematch()
        return
    end
    log("press", "prompt")
    local opened, err = pcall(function() menu:open() end)
    if not opened then log("menu error", err) end
end

-- The title screen's menu (UEndStartMenu, Startmenu_00_C on the game instance): its OnLoadLatest is the title's
-- Continue (found offline; in the game it opens "Resume playing from where you left off?" with the newest save's place,
-- 2026-11-26). It lives on the game instance, so only a visible one means the title. Taken as the game makes it
-- (NotifyOnNewObject), with one look at most per game session for a menu made before the mod loaded (title_watch.lua:
-- the once-a-second look held the game thread 360-610 ms, cover turn 3 and the stall A/B, 2026-12-06).
local title_seen_at = nil
local title_watch = require("title_watch")
local function widget_visible(o) return select(2, pcall(function() return o:IsVisible() end)) end
local function party_stands() return rematch_game.pawn() == true end
local title = title_watch.new{
    find = function() return FindFirstOf("EndStartMenu") end,
    valid = function(o) return valid(o) end, visible = widget_visible, party = party_stands,
}
-- The title's "press any button" splash (UEndTitleMenu), for the way by the title. Caught the same way: looking for it
-- once a second while the party check read false kept the ~1.1 s hitch through every memory (stall A/B 2, 2026-12-06).
local splash = title_watch.new{
    class = title_watch.SPLASH_CLASS,
    find = function() return FindFirstOf("EndTitleMenu") end,
    valid = function(o) return valid(o) end, visible = widget_visible, party = party_stands,
}
-- Registered at load: no game-thread call (the callback only keeps the reference and logs its name). Class defaults
-- are skipped.
local function watch_new(watch, what)
    local ok, err = pcall(NotifyOnNewObject, watch.class, function(obj)
        local nok, name = pcall(function() return obj:GetFName():ToString() end)
        if nok and type(name) == "string" and name:find("^Default__") then return end
        watch:caught(obj)
        log(what, "caught", tostring(nok and name or "?"), watch.caught_count)
    end)
    watch:notifying(ok)
    log(what, ok and "notify registered" or "notify not registered; looking", tostring(ok and "" or err))
end
do
    -- Registered at load.
    watch_new(title, "title menu")
    watch_new(splash, "title splash")
end
local function title_menu(now)
    return title:menu(now)
end
local function titles()
    return "title " .. title:summary() .. "; splash " .. splash:summary()
end

-- During a rematch: each change of the party check, with the pawn's class (party_watch.lua).
local party_watch = require("party_watch").new{
    read = function() return rematch_game.pawn(), rematch_game.pawn_why() end,
    log = log,
}

-- At the title: Ready -> Continue (the graft is the newest save); running -> the return (every file back).
local function at_title(now, menu_obj)
    title_seen_at = title_seen_at or now
    if now - title_seen_at < 2 then return end -- let the title settle first
    if rematch.stage == "ready" and not rematch.continued then
        rematch.continued = true
        -- The jump to the title autosaves over the rematch's save (2026-11-26); loading that autosave would only lead back here.
        local rok, rwhy = Saves.Renew(rematch.memory.checkpoint)
        if not rok then
            log("rematch", "not continued", rwhy)
            put_back("the graft couldn't be renewed at the title")
            return
        end
        log("rematch", "graft at the title", rwhy)
        local ok, err = pcall(function() menu_obj:OnLoadLatest() end)
        log("rematch", "title Continue", tostring(ok), tostring(err or ""), titles())
    elseif rematch.stage == "running" then
        local leaving = rematch.leaving
        local ok = put_back(leaving and "Return to your game" or "returned to the title")
        rematch_game.sound_settle("at the title")
        if leaving and ok then
            -- The player's own newest save is the newest again: the title's Continue loads it (owner, 2026-11-28).
            local cok, err = pcall(function() menu_obj:OnLoadLatest() end)
            log("rematch", "player's game continued", tostring(cok), tostring(err or ""), titles())
        end
    end
end

-- After the fight (owner, 2026-11-28): Fight again (the same memory, by the same way in), Return to your game (the
-- way back to the title, every file back, then the player's own Continue), or stay (the game's menu still leads back:
-- System > Title Screen).
local function again_load()
    if rematch.run then rematch.run:stop_frames("Fight again") end
    -- The game may have autosaved over the graft since: build it again from the player's backed-up save.
    local rok, rwhy = Saves.Renew(rematch.memory.checkpoint)
    log("rematch", "graft for the next try", tostring(rok), rwhy)
    rematch.stage, rematch.continued, rematch.run, rematch.pawn_seen = "ready", false, nil, true
    rematch.again = true
    load_rematch()
end

-- The black goes up at the choice, and the graft rebuild (which holds the game for a moment) waits until it has drawn
-- (logic.cover_drawn, from the loop). load_rematch keeps the black up.
local function fight_again()
    log("rematch", "fight again", rematch.memory.id, string.format("t=%.2f", os.clock()))
    if settings.field_load and rematch_game.field_load_status() == "ok" then
        local covered, cwhy = rematch_game.cover(true)
        log("rematch", "again cover", tostring(covered), tostring(cwhy or ""), "at the choice",
            string.format("t=%.2f", os.clock()))
        if covered then
            again_cover = {covered = true, at = os.clock(), calls = 0}
            hold(true)
            return
        end
    end
    again_load()
end

-- From the 250 ms loop: Fight again's graft and load, once its black has drawn.
local function tend_again_cover()
    local ac = again_cover
    if not ac then return end
    ac.calls = ac.calls + 1
    if not logic.cover_drawn(ac.calls, os.clock() - ac.at) then return end
    again_cover = nil
    log("rematch", "again under the cover", string.format("t=%.2f", os.clock()), ac.calls .. " calls")
    if not rematch then
        local ok, err = rematch_game.cover(false)
        log("rematch", "again cover down", "no rematch", tostring(ok), tostring(err or ""))
        return
    end
    local ok, err = pcall(again_load)
    if not ok then log("rematch again error", err) end
    if not (rematch and rematch.covered) then
        local dok, derr = rematch_game.cover(false)
        log("rematch", "again cover down", "the load stopped before it began", tostring(dok), tostring(derr or ""))
    end
end

local function leave()
    log("rematch", "return to the player's game", "title looks " .. title.looks + splash.looks, titles())
    if rematch.run then rematch.run:stop_frames("Return to your game") end
    if settings.field_load and rematch_game.field_load_status() == "ok" then
        local slot = rematch.slot
        -- Every file back first (about 2.5 GB, on their own thread), then the player's own save is loaded from here.
        if slot and slot >= 0 then
            local covered, cwhy = rematch_game.cover(true)
            log("rematch", "return cover", tostring(covered), tostring(cwhy or ""), string.format("t=%.2f", os.clock()))
            returning = {slot = slot, covered = covered, started = os.clock(), from = rematch_game.location()}
            hold(true)
            files_back_begin()
            return
        end
    end
    rematch.leaving = true
    local ok, why = rematch_game.run_action(TITLE_ACTION)
    log("rematch", "title jump (native)", tostring(ok), tostring(why or ""))
    if not ok then
        rematch.leaving = nil
        menu:show_notice(texts.t("LEAVE_FAILED", {why = tostring(why)}), {texts.t("CLOSE")})
    end
end

offer_after = function()
    menu:show_notice(texts.t("AFTER_FIGHT", {boss = texts.boss(rematch.memory)}),
        {texts.t("FIGHT_AGAIN"), texts.t("RETURN_TO_GAME"), texts.t("STAY")}, function(choice_index)
            if not rematch or rematch.stage ~= "running" then return end
            if choice_index == 0 then fight_again()
            elseif choice_index == 1 then leave()
            else menu:show_notice(texts.t("STAY_NOTE"), {texts.t("CLOSE")}) end
        end)
end

-- Each loop: the title (Continue, or the return), the load after Ready (the party's pawn goes, then stays back 3 s:
-- the title showed one for a moment, 2026-11-26), then the run.
local PAWN_SETTLE = 3
local function tick_field_load()
    local state, why = rematch_game.field_load_tick()
    if state == "loading" then return true end
    log("rematch", "field load", tostring(state), tostring(why or ""))
    return false, state, why
end

local function uncover(why)
    local ok, err = rematch_game.cover(false)
    log("rematch", "return cover down", why, tostring(ok), tostring(err or ""))
    uncover_after_load = nil
end

-- Return to your game: once the files are back, the player's save loads by the field load.
local function tend_returning()
    local ok, result = Saves.Result()
    if ok == nil then return end
    local r = returning
    returning = nil
    files_back_end("Return to your game (field load)", ok, result)
    log("rematch", "return took", string.format("%.1f s", os.clock() - r.started))
    local loading, why = false, result
    if ok then
        loading, why = rematch_game.field_load(r.slot)
        log("rematch", "field load of the player's save (native)", "slot " .. r.slot, tostring(loading), tostring(why or ""))
    end
    if loading then
        field_back = true
        if r.covered then
            uncover_after_load = {seen = nil, since = os.clock(), from = r.from, stream = rematch_run.stream_watch(rematch_game.streaming)}
        end
        return
    end
    if r.covered then uncover(ok and "field load refused" or "files not back") end
    menu:show_notice(texts.t("LEAVE_FAILED", {why = tostring(why)}), {texts.t("CLOSE")})
end

-- After Return to your game's field load: the cover down once the player's party has stood for a second at least
-- NEW_WORLD_CM from where the memory's party stood, and the area has streamed in; or after UNCOVER_MAX seconds whatever
-- happens. The memory's own pawn stays for seconds after the load starts (Demon Gate, 2026-12-05), and its world can get
-- another pawn before the load (Lost Number). A new world at another address never showed (7bb3dde: "after 30 s" in all
-- three Returns of the follow-up, 2026-12-05), and the game's own loading screen went before it. All of this waits for the
-- game to say its world runs (rematch_game.world_up): before that, the picture is still the memory's last one.
local UNCOVER_MAX = 45
local function tick_uncover()
    local u = uncover_after_load
    if not u or field_back then return end
    local t = os.clock()
    if not rematch_game.world_up() and t - u.since < rematch_run.WORLD_MAX then
        u.stream:settled(t) -- goes on counting
        return
    end
    if t - u.since >= UNCOVER_MAX then uncover("after " .. UNCOVER_MAX .. " s, streaming " .. tostring(u.stream.last)) return end
    local away = rematch_game.pawn() and (u.from == nil or far_from(rematch_game.location(), u.from))
    if away then
        u.seen = u.seen or t
        if t - u.seen >= 1 and u.stream:settled(t) then
            uncover(string.format("the party stands away from the memory, streamed in (%s, %.0f s)", tostring(u.stream.last), t - u.since))
        end
    else
        u.seen = nil
    end
end

local function tick_rematch(now)
    if returning then tend_returning(); return end
    tick_uncover()
    if field_back then
        -- The player's own save loading after Return to your game (the files are already back).
        local busy, state, why = tick_field_load()
        if not busy then
            field_back = false
            if state ~= "restarted" then
                if uncover_after_load then uncover("field load " .. tostring(state)) end
                menu:show_notice(texts.t("LEAVE_FAILED", {why = tostring(why)}), {texts.t("CLOSE")})
            end
        end
        return
    end
    if continue_at_title then
        -- The files went back at the splash (below), so the title's Continue now names the player's own newest save.
        local m = title_menu(now)
        if m then
            title_seen_at = title_seen_at or now
            if now - title_seen_at < 2 then return end -- let the title settle first
            continue_at_title = false
            local cok, err = pcall(function() m:OnLoadLatest() end)
            log("rematch", "player's game continued", tostring(cok), tostring(err or ""), titles())
            return
        end
        title_seen_at = nil
        if rematch_game.pawn() then continue_at_title = false end -- something was loaded another way
        return
    end
    if not rematch then
        if party_watch.last ~= nil then party_watch:reset() end
        return
    end
    party_watch:tick(rematch.stage, os.clock())
    if again_cover then return end -- Fight again waits for its black to draw (tend_again_cover)
    if rematch.field_loading then
        local busy, state, why = tick_field_load()
        if busy then return end
        rematch.field_loading = nil
        if state ~= "restarted" then
            -- The field load didn't take: the title way instead (the graft is still in slot 000).
            cover_down("field load " .. tostring(state))
            local ok, twhy = by_title()
            if not ok then put_back("neither way in started: " .. tostring(why) .. "; " .. tostring(twhy)) end
        end
        return
    end
    -- The way by the title: press past its splash for the player, once per visit (only with no party pawn, at most once
    -- a second; game calls at the title are kept to the title's own widgets).
    if rematch_game.pawn() then
        rematch.splash_pressed = nil
    elseif not rematch.splash_pressed and now >= (rematch.next_splash or 0) and not title_menu(now) then
        rematch.next_splash = now + 1
        local shown = splash:menu(now) -- the caught splash if it shows; no object search (title_watch.lua)
        if rematch.stage == "running" and shown then
            -- Back at the title from the rematch (Return to your game by the title, System > Title Screen, or Game
            -- Over): every file back before the splash is pressed, since the press is when the game checks its saves.
            -- Put back after it (2026-12-03), the title's Continue still named the rematch's own autosave: it loads
            -- slot 000 as it is on disk, which was the player's again, but not their newest save if that was another
            -- slot. If the player presses the splash first, at_title() still puts everything back.
            local leaving = rematch.leaving
            local ok = put_back(leaving and "Return to your game" or "returned to the title")
            rematch_game.sound_settle("at the title")
            continue_at_title = leaving and ok or false
            if rematch_game.press_title_splash(shown) then log("rematch", "title splash pressed") end
            return
        end
        local pressed = shown and rematch_game.press_title_splash(shown)
        if pressed then rematch.splash_pressed = true; log("rematch", "title splash pressed") end
    end
    local m = title_menu(now)
    if m then at_title(now, m); return end
    title_seen_at = nil
    if rematch.stage == "ready" then
        if rematch.covered and os.clock() - (rematch.begin_at or 0) >= BEGIN_COVER_MAX then cover_down("after " .. BEGIN_COVER_MAX .. " s") end
        local pawn = rematch_game.pawn()
        if not pawn then rematch.pawn_seen, rematch.pawn_since = false, nil; return end
        if rematch.pawn_seen then return end
        -- The old world's party can stay, go and come back before the new world (Lost Number's Begin): wait for one
        -- standing away from where Begin was pressed.
        if rematch.from and not far_from(rematch_game.location(), rematch.from)
            and os.clock() - (rematch.begin_at or 0) < NEW_WORLD_MAX then
            rematch.pawn_since = nil
            return
        end
        rematch.pawn_since = rematch.pawn_since or now
        if now - rematch.pawn_since < PAWN_SETTLE then return end
        rematch.pawn_seen = true
        local step = rematch_game.step()
        if step == rematch.memory.step then
            rematch.stage = "running"
            rematch.run = rematch_run.new(rematch.plan, rematch.memory,
                {game = rematch_game, log = log, frames = rematch_run.frame_meter(os.clock)})
            rematch.run.covered, rematch.covered = rematch.covered, false -- the run takes the cover down
            log("rematch", "graft loaded", "step " .. tostring(step),
                rematch.from and (far_from(rematch_game.location(), rematch.from) and "away from Begin" or "near Begin") or "")
        else
            -- Another save was loaded: the rematch is off, and nothing the player saves from now may be undone.
            cover_down("another save loaded")
            put_back("another save loaded (step " .. tostring(step) .. ")")
        end
        return
    end
    local run = rematch.run
    if not run then return end
    if run.state == "after" and rematch_game.in_battle() then run:on_retry() end
    run:tick(now)
    if run.state == "after" and not menu:busy() and not rematch.leaving then
        local quiet = rematch_game.pawn() and not rematch_game.in_battle() and not relive_window.paused()
        if run:offer_due(now, quiet) then offer_after() end
    end
end

local function guarded(what, f, ...)
    local ok, err = pcall(f, ...)
    if not ok then log(what .. " error", err) end
    return ok
end

local function tend_pending_start()
    -- The black goes up at the press, and the work waits until it has drawn (turn 2, 2026-12-05). load_rematch keeps it up.
    if not begin_cover and settings.field_load then
        local covered, cwhy = rematch_game.cover(true)
        begin_cover = {covered = covered, at = os.clock(), calls = 0}
        log("rematch", "begin cover", tostring(covered), tostring(cwhy or ""), "at the press", string.format("t=%.2f", os.clock()))
    elseif begin_cover then
        begin_cover.calls = begin_cover.calls + 1
    end
    if begin_cover and begin_cover.covered and not logic.cover_drawn(begin_cover.calls, os.clock() - begin_cover.at) then return end
    local choice, covered = pending_start, begin_cover ~= nil and begin_cover.covered
    pending_start, begin_cover = nil, nil
    if not guarded("rematch start", start_rematch, choice, covered) and covered then rematch_game.cover(false) end
end

-- Nothing for the first 20 s: the game is still starting.
local started = os.time()
local last_tick = nil
local menu_clock = 0
LoopAsync(LOOP_MS, function()
    if os.time() - started < 20 then return false end
    menu_clock = menu_clock + LOOP_MS / 1000 -- seconds from the loop's own count, which stands still while the game does
    if rematch_game.holding and not holding_due() then guarded("let go", hold, false) end
    if preparing then
        if not guarded("rematch preparing", tend_preparing) and not (rematch and rematch.covered) then rematch_game.cover(false) end
        return false
    end
    guarded("rematch tick", tick_rematch, menu_clock)
    if rematch_game.holding and not holding_due() then guarded("let go", hold, false) end
    if again_cover and not guarded("again cover", tend_again_cover) then
        again_cover = nil
        if not (rematch and rematch.covered) then rematch_game.cover(false) end
    end
    if pending_start and not menu:busy() then tend_pending_start() end
    if preparing then return false end
    if menu:busy() then guarded("menu tick", menu.tick, menu, menu_clock); return false end
    guarded("prompt", tend_prompt)
    if prompt.pressed then
        prompt.pressed = false
        guarded("press", on_prompt_press)
    end
    local now = os.clock() * 1000
    if last_tick == nil or now - last_tick >= TICK_MS then
        last_tick = now
        guarded("tick", tick)
    end
    return false
end)

-- What a 250 ms loop would miss: a tap of a pad button lasts about 100 ms. Pad B while the menu is open, the interact key while
-- our prompt shows, and the run's frame meter (rematch_run.frame_meter: the gap between two calls is a frame that held the game).
LoopAsync(30, function()
    if menu:is_open() then
        guarded("pad watch", menu.watch_pad_back, menu)
    elseif prompt.shown then
        guarded("press key", function()
            local down = next(relive_window.system_keys_down(logic.PRESS_KEYS)) ~= nil
            if logic.press_edge(prompt.held, down) then prompt.pressed = true end
            prompt.held = down
        end)
    end
    local run = rematch and rematch.run
    if run and run:wants_frames() then guarded("frame meter", run.frames.sample, run.frames, os.clock()) end
    return false
end)

log("loaded", "machine " .. tostring(settings.machine), "field load " .. tostring(settings.field_load), "language " .. settings.language)
