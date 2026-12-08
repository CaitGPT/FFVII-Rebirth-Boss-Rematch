-- Boss Rematch (in game: Relive Memories). Chadley's little machine
-- (FA0719_00_ChadleyVehicle) gets a prompt that opens the Relive Memories menu. From Simulator Upgrade's machine part (FFVII-Rebirth-Simulator-Overhaul commit ecdb3f7; its
-- docs/workstreams/machine.md is copied here as docs/machine/). Chadley and the machine now stay where the game puts
-- them, and the press opens our menu instead of the simulator (Chadley's Talk still opens the simulator).

-- No ExecuteInGameThread while UE4SS starts mods (it stops the game at start-up under Proton, 2026-11-27): the first call
-- comes from the game thread once the game possesses a pawn (game_thread_gate, shared with Simulator Stages).
local gate = require("game_thread_gate")

local logic = require("machine_logic")

local MACHINE_CLASS = "/Game/BluePrint/Character/Property/FA0719_00_ChadleyVehicle_Standard.FA0719_00_ChadleyVehicle_Standard_C"
-- The game's own vending-machine interaction (an EndFieldActionActorVendingMachine): a press point that runs one
-- Action row. The native class itself refuses to spawn; this Blueprint (with no mesh) does.
local POINT_CLASS = "/Game/BluePrint/FieldAction/Experiment/SampleVendingMachine00.SampleVendingMachine00_C"
local CHARACTER_CLASS = "/Script/Engine.Character"
-- The press runs one Resident Action row that only sets one resident work integer (machine_logic's press signal);
-- the loop sees the value change, puts it back and opens the menu.
local PROMPT = "$level_action_operation" -- "Operate"; settings.txt machine_prompt overrides it
-- Set by the simulator's first-visit scene with Chadley. Until then the machine stays as it is, so that scene
-- still plays.

local TICK_MS = 2000
local PRESS_POLL_MS = 250 -- while one of our points stands, the press signal is read this often
local SCAN_RADIUS_CM = 3000
local CHADLEY_SEARCH_CM = 300
local POINT_OFFSET_CM = 100 -- our prompt stands this far out from the machine, away from Chadley
local ICON_ABOVE_MACHINE_CM = 70 -- the glyph's anchor above the machine's origin (its feet); the glyph draws a little above it

local MOD_DIR = package.path:match("([^;]*[\\/]BossRematch[\\/])[Ss]cripts[\\/]%?%.lua")
    or (debug.getinfo(1, "S").source:match("^@(.*[\\/])[Ss]cripts[\\/]")) or ""

local function exists(name)
    local f = io.open(MOD_DIR .. name, "rb")
    if f then f:close() end
    return f ~= nil
end

-- A development install has dev.txt in the mod folder: only then is a log kept (file writes on the game thread
-- can cost tens of milliseconds here).
local DEV = exists("dev.txt")
local function log(...)
    if not DEV then return end
    local parts = {os.date("!%Y-%m-%dT%H:%M:%SZ")}
    for i = 1, select("#", ...) do parts[#parts + 1] = tostring((select(i, ...))) end
    local f = io.open(MOD_DIR .. "machine-log.txt", "ab")
    if f then f:write(table.concat(parts, "\t") .. "\n"); f:close() end
end

gate.start(function(line) log("gate", line) end)

-- settings.txt beside the scripts: "machine_enabled = off" turns the machine prompt off; "machine_prompt = <text id>"
-- picks the prompt text; "machine_press = point" brings back the old spawned press point (machine_logic: it takes later
-- Talk presses, so only for comparison tests); "language = en" (or ja) shows the mod's text in that language whatever the
-- game's text language (auto, the default, follows the game).
local settings = {machine = true, prompt = PROMPT, press = "prompt", field_load = true, language = "auto"}
do
    local f = io.open(MOD_DIR .. "settings.txt", "rb")
    if f then
        for line in f:lines() do
            local key, value = line:match("^%s*([%w_]+)%s*=%s*(%S+)")
            if key == "machine_enabled" then settings.machine = value:lower() ~= "off" end
            if key == "machine_prompt" then settings.prompt = value end
            if key == "machine_press" then settings.press = value:lower() end
            if key == "field_load" then settings.field_load = value:lower() ~= "off" end
            if key == "language" then settings.language = value:lower() end
        end
        f:close()
    end
end

-- A rematch is practice only: nothing earned in it is kept. If the game closed mid-rematch, the return ticket is
-- still pending: put every save file back before anything else runs. Seen in the game (2026-11-24): this runs before
-- the game reads its save slots, but after it has read ff7rebirthcommon.sav (so a rematch never writes that file).
-- The marker lives in the shared core's folder (Story Steps core docs/HANDSHAKE.md); until the core is installed
-- beside us, in our own. The live flag StoryStepsCore.ReturnPending mirrors it for the other mods.
local MARKER_DIR
do
    local own = MOD_DIR:gsub("[\\/]$", "")
    local core = own:gsub("BossRematch$", "StoryStepsCore")
    local probe = io.open(core .. "\\Scripts\\main.lua", "rb")
    if probe then probe:close() MARKER_DIR = core else MARKER_DIR = own end
end
do
    local ticket = require("return_ticket")
    -- Our own marker left in the core's folder while the core is gone (a rematch begun with the core installed, the core
    -- then removed): recovered from there too, so it can't sit pending unseen (follow-up, 2026-12-05: a pending marker
    -- from a rematch abandoned at 01:00 stayed in the core's folder while the core was out).
    local core = MOD_DIR:gsub("[\\/]$", ""):gsub("BossRematch$", "StoryStepsCore")
    if MARKER_DIR ~= core then
        local m = ticket.read_marker(core)
        if m and m.owner == "BossRematch" then
            local cok, rok, rres = pcall(ticket.recover_at_start, core)
            local f = io.open(MOD_DIR .. "return-log.txt", "ab")
            if f then
                f:write(os.date("!%Y-%m-%dT%H:%M:%SZ") .. "\tstart-up return (core folder)\t" .. tostring(cok and rok) .. "\t"
                    .. tostring(cok and (type(rres) == "table" and "restored" or rres) or rok) .. "\n")
                f:close()
            end
        end
    end
    local called, ok, result = pcall(ticket.recover_at_start, MARKER_DIR)
    if not called then ok, result = false, ok end
    pcall(function() ModRef:SetSharedVariable("StoryStepsCore.ReturnPending", ticket.state(MARKER_DIR)) end)
    if result ~= "nothing_pending" then
        local f = io.open(MOD_DIR .. "return-log.txt", "ab")
        if f then
            local detail = type(result) == "table"
                and string.format("restored %d of %d files, set aside %d", result.restored, result.files, result.set_aside)
                or tostring(result)
            f:write(os.date("!%Y-%m-%dT%H:%M:%SZ") .. "\tstart-up return\t" .. tostring(ok) .. "\t" .. detail .. "\n")
            f:close()
        end
    end
end

-- The shared Story Steps core, when installed beside us (docs/CORE.md in its repo): its Hard rule and handshake. Without
-- it, the same two rules from our own return ticket and story flag. The graft and the return ticket stay ours.
local core
do
    local core_dir = MARKER_DIR:match("StoryStepsCore$") and (MARKER_DIR .. "\\") or nil
    if core_dir then
        package.path = core_dir .. "Scripts\\?.lua;" .. package.path
        local ok, opened = pcall(function()
            return require("storysteps.api").open{log = function(...) log("core", ...) end, min_version = "0.1.6"}
        end)
        core = ok and opened or nil
    end
end

local relive_window = require("relive_window")
local texts = require("texts")
-- The menu's words in the game's text language (texts.lua, game_lang.lua); asked of the game on the first menu.
texts.setup{force = settings.language, log = function(line) log("language", line) end}
local rematch_start = require("rematch_start")
local rematch_run = require("rematch_run")
local rematch_game = require("rematch_game")
rematch_game.sound.log = function(...) log("rematch", ...) end -- sound categories reset (sound_reset.lua)
-- A chosen memory waiting for the next tick; then the rematch: {stage = "ready" | "running", plan, memory, return_dir,
-- run}. Ready: the graft is in the autosave slot and every file is backed up, waiting for the player to load it.
local pending_start, rematch = nil, nil
local begin_cover = nil -- the black put up at Begin's press: {covered, at, calls}, until start_rematch runs
local again_cover = nil -- the same for Fight again: {covered, at, calls}, until the graft is rebuilt and loaded
local menu
do
    local ticket = require("return_ticket")
    local ok_mem, memories = pcall(require, "memories")
    menu = require("relive_menu").new{
        game = relive_window,
        memories = ok_mem and memories or {},
        -- Hard only once the player's own save has finished the story (owner, 2026-11-23): read before any graft loads.
        difficulties = function()
            if core then return core:difficulties() end
            local out = {"Easy", "Normal", "Dynamic"}
            if relive_window.is_flag("stfComn_Release_ChapterSelect") then out[#out + 1] = "Hard" end
            return out
        end,
        allows = function()
            if core then return core:allows("rematch") end
            if ticket.state(MARKER_DIR) ~= "" then return false, "return_pending" end
            return true
        end,
        -- Begin: the start runs on the next tick, with the menu closed (rematch_start: graft, backup, autosave slot).
        -- The black goes up here, in the game-thread call that read the choice and hid the window. From the next loop
        -- (250 ms later, longer when the game hitched) it trailed the window by 0.7-2.1 s (cover turn 3, 2026-12-06).
        on_start = function(choice)
            log("rematch requested", choice.memory, "phase", choice.phase, choice.difficulty)
            pending_start = choice
            if not begin_cover and settings.press == "prompt" and settings.field_load then
                local covered, cwhy = rematch_game.cover(true)
                begin_cover = {covered = covered, at = os.clock(), calls = 0}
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
-- The interact key on the keyboard, for the prompt press (machine_press = prompt). The game's IsInputKeyDown didn't
-- see the harness's keyboard in turn 17 (the pad, yes); UE4SS key binds do (our Esc). Only while our prompt shows.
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

local point_class = nil
local function load_point_class()
    if valid(point_class) then return point_class end
    point_class = StaticFindObject(POINT_CLASS)
    if not valid(point_class) and type(LoadAsset) == "function" then
        pcall(function() point_class = LoadAsset(POINT_CLASS) end)
    end
    return valid(point_class) and point_class or nil
end

-- Finding things again each tick: an actor's path doesn't work with StaticFindObject here (it returns a dead
-- object), FindObject by name costs 40 ms, and our points don't show up in a physics overlap. So each point is
-- attached to its machine and read back through it (GetAttachedActors) from the machine the overlap found that tick.
-- Our points carry POINT_TAG.
local POINT_TAG = "BossRematchPoint"

local function has_tag(actor, tag)
    local ok, result = pcall(function() return actor:ActorHasTag(FName(tag)) end)
    return ok and result == true
end

local function add_tag(actor, tag)
    local tags = {}
    pcall(function()
        local current = actor.Tags
        for i = 1, #current do tags[#tags + 1] = current[i] end
    end)
    tags[#tags + 1] = FName(tag)
    actor.Tags = tags
end

local function attached_points(machine)
    local kids, found = {}, {}
    pcall(function() machine:GetAttachedActors(kids, true) end)
    for i = 1, #kids do
        local k = kids[i]
        if type(k) == "userdata" and k.get then k = k:get() end
        if valid(k) and has_tag(k, POINT_TAG) then found[#found + 1] = k end
    end
    return found
end

-- What we know about each machine, by object path: the point's yaw and where the point was placed. Plain data, kept
-- across battles and loads.
local records = {}
-- Our point for each machine, as an object. Kept only while the player's pawn stays present: a battle or a load
-- drops these without touching them, since an object may not outlive a load.
local live_points = {}
-- Prompt mode: each machine's front spot (where the point used to stand), by machine path; dropped on a load or when
-- the machine is gone. And the prompt: shown by us, a press key held at the last read, a press waiting for the loop.
local prompt_spots = {}
prompt = {shown = false, held = true, pressed = false, icon = nil}

-- The press signal: which value our points' Action row writes, and the value the variable held before.
local armed = nil
local function read_signal()
    local database = db()
    if not database then return nil end
    local ok, v = pcall(function() return database:GetResidentWorkInteger(FName(logic.SIGNAL_WORK)) end)
    return ok and v or nil
end
local function arm()
    local now = read_signal()
    if now == nil then return nil end
    if not armed or (armed.previous ~= now and armed.value ~= now) then
        -- A new signal value: points placed for the old one are replaced (record.armed_value differs).
        armed = {previous = now, value = logic.signal_value(now)}
        log("armed", now, armed.value)
    end
    return armed
end

-- What a press on the machine runs: normally the press signal; once a rematch is Ready, the game's own jump to the
-- title (Resident Action actCmn_JumpToTitlB, a Type 17 location jump to 0005-TITLB that the trial's ending uses),
-- where the graft is the newest save and the title's Continue loads it.
local TITLE_ACTION = "actCmn_JumpToTitlB"
local rematch_ready = function() return false end
local function point_action(signal)
    if rematch_ready() then return TITLE_ACTION end
    return logic.signal_action(signal.value)
end

-- A fresh point each time: the game registers a field action where it starts, so moving one doesn't move its
-- prompt (seen 2026-11-20).
local function place_point(key, record, machine)
    local class = load_point_class()
    if not class then log("point", "class not loaded"); return end
    local at = machine:K2_GetActorLocation()
    -- Out from the machine on the side away from Chadley: at the machine's centre, Chadley's Talk won from every side
    -- at the Nibelheim machine (2026-11-26).
    local off = record.offset or {X = 0, Y = 0}
    local spot = {X = at.X + off.X, Y = at.Y + off.Y, Z = at.Z}
    local point = machine:GetWorld():SpawnActor(class, spot, {Pitch = 0, Yaw = record.yaw or 0, Roll = 0})
    if not valid(point) then log("point", "spawn failed"); return end
    local signal = arm()
    if not signal then log("point", "signal unreadable"); point:K2_DestroyActor(); return end
    local action = point_action(signal)
    point.ShopActionID = FName(action)
    point.MenuTextID = FName(settings.prompt)
    add_tag(point, POINT_TAG)
    point:K2_AttachToActor(machine, FName("None"), 1, 1, 1, false)
    record.placed_at = copy(at)
    record.armed_value = signal.value
    record.action = action
    live_points[key] = point
    log("point", spot.X, spot.Y, spot.Z, record.yaw)
    if DEV then -- where the prompt's press area actually is (AEndFieldActionActorVendingMachine.PressVolume)
        pcall(function()
            local v = point.PressVolume
            local l = v:K2_GetComponentLocation()
            local e = v:GetScaledBoxExtent()
            log("press volume", l.X, l.Y, l.Z, "extent", e.X, e.Y, e.Z)
        end)
    end
end

local function find_chadley(context, machine_location)
    local candidates = {}
    for _, a in ipairs(overlap(context, machine_location, CHADLEY_SEARCH_CM, StaticFindObject(CHARACTER_CLASS))) do
        candidates[#candidates + 1] = {class = rematch_game.class_name(a) or "", location = a:K2_GetActorLocation(), actor = a}
    end
    local pick = logic.pick_chadley(machine_location, candidates)
    return pick and pick.actor or nil
end

-- One machine, each tick: make sure exactly one of our points stands on it, placed where it is now.
local function tend(pawn, machine)
    local key = path_of(machine)
    local record = records[key]
    local ml = machine:K2_GetActorLocation()
    local chadley = find_chadley(pawn, ml)
    if not record then
        record = {}
        records[key] = record
        if chadley then
            local c = chadley:K2_GetActorLocation()
            record.offset = logic.away_from(ml, c, POINT_OFFSET_CM)
            record.yaw = logic.point_yaw(chadley:K2_GetActorRotation().Yaw, record.offset)
        else
            local p = pawn:K2_GetActorLocation()
            record.yaw = math.deg(math.atan(p.Y - ml.Y, p.X - ml.X))
        end
        log("adopt", key, chadley and path_of(chadley) or "no chadley")
    elseif not record.offset and chadley then
        -- Adopted before Chadley had spawned (turn 28: the first tick after a return's field load): the point goes
        -- beside him, where the player stands, as soon as he is there.
        local c = chadley:K2_GetActorLocation()
        record.offset = logic.away_from(ml, c, POINT_OFFSET_CM)
        record.yaw = logic.point_yaw(chadley:K2_GetActorRotation().Yaw, record.offset)
        log("adopt", key, path_of(chadley), "late")
    end
    if settings.press == "prompt" then
        -- The zone is measured from the machine, clear of Chadley's Talk (machine_logic.at_prompt); the glyph shows
        -- straight above the machine (owner, 2026-12-01: out at the old stand spot it floated in mid-air beside it).
        prompt_spots[key] = {X = ml.X, Y = ml.Y, Z = ml.Z, chadley = chadley and chadley:K2_GetActorLocation() or nil,
            icon = {X = ml.X, Y = ml.Y, Z = ml.Z + ICON_ABOVE_MACHINE_CM}}
        return
    end
    local points = attached_points(machine)
    arm()
    local current = #points == 1 and not logic.moved(record.placed_at, ml)
        and armed ~= nil and record.armed_value == armed.value and record.action == point_action(armed)
    if current then
        live_points[key] = points[1]
    else
        for _, point in ipairs(points) do point:K2_DestroyActor() end
        live_points[key] = nil
        place_point(key, record, machine)
    end
end

local probed = false
local function tick()
    -- No machine in a fight, and no object calls there either: two crashes in UE4SS (a name read on a null object,
    -- UE4SS+4878aa) came about a minute into rematch fights, 2026-11-26, while this read the pawn each tick.
    if rematch_game.in_battle() then return end
    local pawn = player_pawn()
    if not pawn then live_points = {}; prompt_spots = {}; return end -- title screen, loading or battle
    if DEV and not probed then
        -- Once, in the field: what the field load would read (reads only; for the game tests).
        probed = true
        log("field load probe", select(2, rematch_game.field_load_status()) or rematch_game.field_load_status())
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
    -- A machine that has gone (the player walked away and Chadley left with it) leaves its point behind: remove it.
    for key, point in pairs(live_points) do
        if not seen[key] then
            if valid(point) then point:K2_DestroyActor(); log("point removed", key) end
            live_points[key] = nil
        end
    end
end

-- The press: the point ran its row, so the signal variable holds our value. Put the old value back first, then open
-- the Relive Memories menu.
local function on_press()
    local database = db()
    local previous = armed.previous
    pcall(function() database:SetResidentWorkInteger(FName(logic.SIGNAL_WORK), previous) end)
    log("press", "restored", previous, "now", tostring(read_signal()))
    local opened, err = pcall(function() menu:open() end)
    if not opened then log("menu error", err) end
end

local function poll_press()
    if not armed or next(live_points) == nil then return end
    if logic.pressed(armed, read_signal()) then on_press() end
end

-- The rematch, from Begin to the fight. The return (to the title, every file back, the player's save) is still to
-- build; until then it is done by hand (tools/live/return_test/rt_restore.lua at the title).
local function memory_by_id(id)
    local ok, list = pcall(require, "memories")
    for _, m in ipairs(ok and list or {}) do if m.id == id then return m end end
    return nil
end

-- Every file back: the difficulty first (nothing in the game clears the override on a load), then the files, in steps
-- (return_ticket.restorer), then the plan file and the shared flag. put_back does it all in one call; Return to your
-- game runs the steps from its own loop under the cover (put_back_steps), so the picture doesn't freeze.
local function put_back_begin()
    local cleared, cwhy = rematch_game.clear_difficulty()
    log("rematch", "difficulty override cleared", tostring(cleared), tostring(cwhy or ""))
    return require("return_ticket").restorer(rematch.return_dir, MARKER_DIR, true)
end

local function put_back_end(why, ok, result)
    if ok then os.remove(rematch.return_dir .. "\\" .. rematch_start.PLAN) end
    log("rematch", "files put back", why, tostring(ok), type(result) == "table" and result.restored or tostring(result))
    if rematch.run then rematch.run:stop_frames("the rematch ended") end
    rematch = nil
    pcall(function() ModRef:SetSharedVariable("StoryStepsCore.ReturnPending", "") end)
    return ok
end

local function put_back(why)
    local r = put_back_begin()
    while true do
        local done, ok, result = r:step()
        if done then return put_back_end(why, ok, result) end
    end
end

local load_rematch -- below: the native title jump
local offer_after -- below: Fight again / Return to your game
local field_back = false -- the player's save loading after Return to your game
local returning = nil -- Return to your game by the field load: the files going back in steps, under the cover
local uncover_after_load = nil -- the cover from Return to your game, down once the player's party stands again
local continue_at_title = false -- Return to your game by the title: files back at the splash, Continue once the menu shows

local function start_rematch(choice)
    log("native helper", rematch_game.native_status())
    if settings.press == "prompt" then
        local status, build = rematch_game.action_status()
        log("native action runner", tostring(status), tostring(build))
        if status ~= "ok" then
            menu:show_notice(texts.t("NATIVE_MISSING", {why = tostring(status)}), {texts.t("CLOSE")})
            return
        end
    end
    local memory = memory_by_id(choice.memory)
    local ok, result = rematch_start.prepare(choice, memory, {
        mod_dir = MOD_DIR, marker_dir = MARKER_DIR, now = os.time, save_dir_deps = rematch_game.save_dir_deps,
        log = function(...) log(...) end,
    })
    if not ok then
        log("rematch", "not prepared", tostring(result))
        menu:show_notice(texts.t("START_FAILED", {why = tostring(result)}), {texts.t("CLOSE")})
        return
    end
    rematch = {stage = "ready", memory = memory, return_dir = result.return_dir, prepared = result,
        plan = rematch_start.read_plan(result.return_dir), pawn_seen = true}
    pcall(function() ModRef:SetSharedVariable("StoryStepsCore.ReturnPending", "pending") end)
    log("rematch", "ready", result.player, "slot " .. tostring(result.return_slot), result.files .. " files backed up")
    if settings.press == "prompt" then
        -- Owner, 2026-11-28: Begin goes straight to the memory (no "operate the machine again" notice).
        load_rematch()
        return
    end
    menu:show_notice(texts.t("READY"), {texts.t("READY_OK"), texts.t("CANCEL_START")}, function(choice_index)
        if choice_index == 1 and rematch and rematch.stage == "ready" then
            put_back("cancelled")
            menu:show_notice(texts.t("START_CANCELLED"), {texts.t("CLOSE")})
        end
    end)
end

rematch_ready = function() return rematch ~= nil and rematch.stage == "ready" end

-- Prompt mode. The HUD's own field-action prompt, shown while the player stands at a machine's front spot; nothing is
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
        local rok, rresult, rwhy = pcall(rematch_start.at_title, rematch.prepared, rematch.memory, {
            mod_dir = MOD_DIR, now = os.time, log = function(...) log(...) end,
        })
        if not rok or not rresult then
            log("rematch", "not continued", tostring(rok and rwhy or rresult))
            put_back("the graft couldn't be renewed at the title")
            return
        end
        log("rematch", "graft at the title", tostring(rwhy))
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
    local rok, rresult, rwhy = pcall(rematch_start.at_title, rematch.prepared, rematch.memory, {
        mod_dir = MOD_DIR, now = os.time, log = function(...) log(...) end,
    })
    log("rematch", "graft for the next try", tostring(rok and rresult), tostring(rok and rwhy or rresult))
    rematch.stage, rematch.continued, rematch.run, rematch.pawn_seen = "ready", false, nil, true
    rematch.again = true
    load_rematch()
end

-- The black goes up at the choice, and the graft rebuild (the same file work as Begin's, holding the game thread)
-- waits until it has drawn (logic.cover_drawn, from the 250 ms loop): done first, it would leave the memory on screen,
-- frozen, before any cover, as Begin's did (turn 2, 2026-12-05). load_rematch keeps the black up.
local function fight_again()
    log("rematch", "fight again", rematch.memory.id, string.format("t=%.2f", os.clock()))
    if settings.field_load and rematch_game.field_load_status() == "ok" then
        local covered, cwhy = rematch_game.cover(true)
        log("rematch", "again cover", tostring(covered), tostring(cwhy or ""), "at the choice",
            string.format("t=%.2f", os.clock()))
        if covered then
            again_cover = {covered = true, at = os.clock(), calls = 0}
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
        local slot = rematch.prepared and rematch.prepared.return_slot
        -- Every file back first, then the player's own save is loaded from here (no title screen). The files take
        -- 7-9 s (~2.5 GB read): done in one call, the picture froze that long (owner's Lost Number run, 2026-12-04).
        -- So the cover goes up first, and the steps run from their own loop (put_back_steps) with frames between them.
        if slot then
            local covered, cwhy = rematch_game.cover(true)
            log("rematch", "return cover", tostring(covered), tostring(cwhy or ""), string.format("t=%.2f", os.clock()))
            -- The steps start only once the black has had frames to draw (put_back_steps: COVER_DRAW). Started at once,
            -- the first copies held the game thread before a frame showed the cover: the memory stayed on screen,
            -- frozen, 2.5 s (Lost Number) and 2.2 s (Reno and Rude) after the window closed (turn 2, 2026-12-05).
            returning = { slot = slot, steps = nil, covered = covered, started = os.clock(), n = 0, waits = 0,
                max_step = 0, from = rematch_game.location() }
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

-- Return to your game's files, in steps on the game thread (from the loop at the bottom): steps for up to
-- RETURN_STEP_BUDGET seconds per call, at least one, then a frame. Once done, the player's save loads by the field load.
local RETURN_STEP_BUDGET = 0.1
local function uncover(why)
    local ok, err = rematch_game.cover(false)
    log("rematch", "return cover down", why, tostring(ok), tostring(err or ""))
    uncover_after_load = nil
end

local function put_back_steps()
    local r = returning
    if not r then return end
    if not r.steps then
        -- Give the cover its frames first: this loop's calls are separate game-thread calls, with frames between them.
        r.waits = r.waits + 1
        if not logic.cover_drawn(r.waits, os.clock() - r.started) then return end
        r.steps = put_back_begin()
        log("rematch", "return steps start", string.format("t=%.2f", os.clock()), r.waits .. " waits")
    end
    local t0 = os.clock()
    repeat
        local s0 = os.clock()
        local done, ok, result = r.steps:step()
        r.max_step = math.max(r.max_step, os.clock() - s0)
        r.n = r.n + 1
        if done then
            returning = nil
            put_back_end("Return to your game (field load)", ok, result)
            log("rematch", "return steps", r.n, string.format("%.1f s", os.clock() - r.started),
                string.format("longest step %.2f s", r.max_step))
            if not ok then
                if r.covered then uncover("files not back") end
                menu:show_notice(texts.t("LEAVE_FAILED", {why = tostring(result)}), {texts.t("CLOSE")})
                return
            end
            local lok, why = rematch_game.field_load(r.slot)
            log("rematch", "field load of the player's save (native)", "slot " .. tostring(r.slot), tostring(lok), tostring(why or ""))
            if lok then
                field_back = true
                if r.covered then
                    uncover_after_load = { seen = nil, since = os.clock(), from = r.from,
                        stream = rematch_run.stream_watch(rematch_game.streaming) }
                end
                return
            end
            if r.covered then uncover("field load refused") end
            menu:show_notice(texts.t("LEAVE_FAILED", {why = tostring(why)}), {texts.t("CLOSE")})
            return
        end
    until os.clock() - t0 >= RETURN_STEP_BUDGET
end

-- After Return to your game's field load: the cover down once the player's party has stood for a second at least
-- NEW_WORLD_CM from where the memory's party stood, and the area has streamed in; or after UNCOVER_MAX seconds whatever
-- happens. The memory's own pawn stays for seconds after the load starts (Demon Gate, 2026-12-05), and its world can get
-- another pawn before the load (Lost Number). A new world at another address never showed (7bb3dde: "after 30 s" in all
-- three Returns of the follow-up, 2026-12-05), and the game's own loading screen went before it.
local UNCOVER_MAX = 45
local function tick_uncover()
    local u = uncover_after_load
    if not u or field_back then return end
    local t = os.clock()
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
    if returning then return end -- the files are going back (put_back_steps)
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

-- Nothing for the first 20 s: the game is still starting.
local started = os.time()
local last_tick = nil
local menu_clock = 0
LoopAsync(PRESS_POLL_MS, function()
    if os.time() - started < 20 then return false end
    gate.run(function()
        local ok, err
        menu_clock = menu_clock + PRESS_POLL_MS / 1000 -- seconds from the loop's own count (os.clock is CPU time)
        ok, err = pcall(tick_rematch, menu_clock)
        if not ok then log("rematch tick error", err) end
        if again_cover then
            ok, err = pcall(tend_again_cover)
            if not ok then
                again_cover = nil
                log("again cover error", err)
                if not (rematch and rematch.covered) then rematch_game.cover(false) end
            end
        end
        if pending_start and not menu:busy() then
            -- The black goes up at the press, and the graft and backup (7-15 s holding the game thread) wait until it
            -- has drawn: done first, they left the player's field on screen, almost frozen, 12-15 s before any cover
            -- (turn 2, 2026-12-05). load_rematch keeps it up; if the start stops before that, it comes down again.
            if not begin_cover and settings.press == "prompt" and settings.field_load then
                local covered, cwhy = rematch_game.cover(true)
                begin_cover = {covered = covered, at = os.clock(), calls = 0}
                log("rematch", "begin cover", tostring(covered), tostring(cwhy or ""), "at the press",
                    string.format("t=%.2f", os.clock()))
            elseif begin_cover then
                begin_cover.calls = begin_cover.calls + 1
            end
            if not begin_cover or not begin_cover.covered
                or logic.cover_drawn(begin_cover.calls, os.clock() - begin_cover.at) then
                local choice, bc = pending_start, begin_cover
                pending_start, begin_cover = nil, nil
                if bc then log("rematch", "start under the cover", string.format("t=%.2f", os.clock()), bc.calls .. " calls") end
                ok, err = pcall(start_rematch, choice)
                if not ok then log("rematch start error", err) end
                if bc and bc.covered and not (rematch and rematch.covered) then
                    local dok, derr = rematch_game.cover(false)
                    log("rematch", "begin cover down", "the start stopped before the load", tostring(dok), tostring(derr or ""))
                end
            end
        end
        if menu:busy() then
            ok, err = pcall(function() menu:tick(menu_clock) end)
            if not ok then log("menu tick error", err) end
            return
        end
        if settings.press == "prompt" then
            ok, err = pcall(tend_prompt)
            if not ok then log("prompt error", err) end
            if prompt.pressed then
                prompt.pressed = false
                ok, err = pcall(on_prompt_press)
                if not ok then log("press error", err) end
            end
        else
            ok, err = pcall(poll_press)
            if not ok then log("press error", err) end
        end
        local now = os.clock() * 1000
        if last_tick == nil or now - last_tick >= TICK_MS then
            last_tick = now
            ok, err = pcall(tick)
            if not ok then log("tick error", err) end
        end
    end)
    return false
end)

-- Pad B while the menu is open: a tap lasts about 100 ms, shorter than the 250 ms loop above, so that loop missed
-- some (seen in the game, 2026-11-25). This loop reads the pad more often, and only while the menu is open.
local PAD_POLL_MS = 30
LoopAsync(PAD_POLL_MS, function()
    if not menu:is_open() then return false end
    gate.run(function()
        local ok, err = pcall(function() if menu:is_open() then menu:watch_pad_back() end end)
        if not ok then log("pad watch error", err) end
    end)
    return false
end)

-- The interact key while our prompt shows: read as often as pad B above (a tap is about 100 ms). Only the edge counts.
LoopAsync(PAD_POLL_MS, function()
    if not prompt.shown then return false end
    gate.run(function()
        local ok, err = pcall(function()
            if not prompt.shown or menu:is_open() then return end
            local down = next(relive_window.system_keys_down(logic.PRESS_KEYS)) ~= nil
            if logic.press_edge(prompt.held, down) then prompt.pressed = true end
            prompt.held = down
        end)
        if not ok then log("press key error", err) end
    end)
    return false
end)

-- The run's frame meter (rematch_run.frame_meter): one game-thread call at a time, as often as pad B above, from the
-- load until AFTER_LOG seconds after the cover comes down. The gap between two calls is a frame that held the game
-- thread: the cover is held through them, and those after the lift are logged.
local frames_queued = false
LoopAsync(PAD_POLL_MS, function()
    local run = rematch and rematch.run
    if frames_queued or not (run and run:wants_frames()) then return false end
    frames_queued = true
    local queued = gate.run(function()
        frames_queued = false
        local r = rematch and rematch.run
        local f = r and r.frames
        if not f then return end
        if f.stopped then
            -- At most one call can be in flight when the meter stops; any more means it did not stop.
            f.late = f.late + 1
            log("rematch", "meter call after stop", f.late)
            return
        end
        local t0 = os.clock()
        f:sample(t0)
        f.cost = f.cost + (os.clock() - t0)
        if f.n == 1 then log("rematch", "meter started", string.format("t=%.2f", t0)) end
    end)
    if queued == false then frames_queued = false end
    return false
end)

-- Return to your game's file steps (put_back_steps): one game-thread call at a time, as often as pad B above.
local return_queued = false
LoopAsync(PAD_POLL_MS, function()
    if not returning or return_queued then return false end
    return_queued = true
    local queued = gate.run(function()
        return_queued = false
        local ok, err = pcall(put_back_steps)
        if not ok then
            -- Stop stepping: the ticket stays, so the files go back at the next start if not before.
            log("return steps error", err)
            local r = returning
            returning = nil
            if r and r.covered then uncover("error") end
            menu:show_notice(texts.t("LEAVE_FAILED", {why = tostring(err)}), {texts.t("CLOSE")})
        end
    end)
    if queued == false then return_queued = false end
    return false
end)

print(string.format("[BossRematch] loaded from %s; machine %s, press %s\n", MOD_DIR, tostring(settings.machine), settings.press))
log("loaded", "machine", settings.machine, "prompt", settings.prompt, "press", settings.press)
