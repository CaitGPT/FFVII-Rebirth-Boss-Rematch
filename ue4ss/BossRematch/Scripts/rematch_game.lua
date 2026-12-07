-- Game calls for a rematch (rematch_start's save folder, rematch_run's fight). Game thread only. Every call is one the
-- live chunks in tools/live used in the game (set-hp, phase-table, hp-read, return_test/userdir): naming a member an
-- object lacks breaks this game's Lua state, so nothing here is new.
local w = require("relive_window")
local graft_build = require("graft_build")
local sound_reset = require("sound_reset")

local M = {}

local BATTLE_API = "/Script/EndGame.Default__EndBattleAPI"
local DB_API = "/Script/EndDataBase.Default__EndDataBaseDataBaseAPI"
local KISMET = "/Script/Engine.Default__KismetSystemLibrary"
local STATICS = "/Script/Engine.Default__GameplayStatics"

local safe = w.safe

-- The story step now (rswChapterProgress), or nil.
function M.step()
    local db = w.cdo(DB_API)
    return db and safe(function() return db:GetChapterProgress() end) or nil
end

-- The game's own ChangeChapter to a step row of the chapter the graft stands in (memory.step_after): the call the
-- Story Steps core's jump makes, and turn 27's tools/live/change-chapter.lua.template (Galian Beast from 11_550).
-- A row of another chapter leaves story events unplayable (turn 24), so memories name same-chapter rows only.
local FIELD_API = "/Script/EndGame.Default__EndFieldAPI"
function M.change_chapter(row)
    local f = w.cdo(FIELD_API)
    if not f then return false, "no field API" end
    local ok, err = pcall(function() f:ChangeChapter(FName(row), true, FName("None"), false, 0, false) end)
    return ok, ok and nil or tostring(err)
end

local engine
-- M.pawn_why(): why the last M.pawn() answered as it did: the pawn's class name (as read once per address by
-- party_class), "no pawn" or "no engine". For party_watch's log only.
local last_why = nil
function M.pawn()
    if not w.valid(engine) then engine = FindFirstOf("GameEngine") end
    local statics = w.cdo(STATICS)
    if not (w.valid(engine) and statics) then last_why = "no engine"; return false end
    local pawn = safe(function() return statics:GetPlayerPawn(engine.GameViewport, 0) end)
    if not w.valid(pawn) then last_why = "no pawn"; return false end
    local party = M.party_class(pawn)
    last_why = M.pawn_class_name()
    return party
end

function M.pawn_why()
    return last_why
end

-- Whether a pawn is a party character (PC0000 Cloud...) or what they ride (VE0009...): the title screen has a pawn of
-- its own, which read as "the field is back" (seen 2026-11-26). The class is read once per pawn (by its address), not
-- every tick: a pawn swapped out in a cutscene can leave a class read on a freed object, which UE4SS doesn't survive.
-- An object's class name, or nil. The class is checked before its name is read: an object being built or torn down
-- (a pawn during a load) can give a null class, and a name read on that kills the game inside UE4SS, past any pcall
-- (UE4SS+4878aa reading 0x18: three crashes on 2026-11-26, in rematch fights and as a save loaded).
function M.class_name(o)
    local c = safe(function() return o:GetClass() end)
    if not w.valid(c) then return nil end
    return safe(function() return c:GetFName():ToString() end)
end

local class_of = {address = nil, party = false, name = nil}
function M.party_class(pawn)
    local address = safe(function() return pawn:GetAddress() end)
    if address ~= nil and address == class_of.address then return class_of.party end
    local class = M.class_name(pawn) or ""
    class_of.address = address
    class_of.name = class ~= "" and class or "unnamed class"
    class_of.party = class:match("^PC%d%d%d%d_") ~= nil or class:match("^VE%d%d%d%d_") ~= nil
    return class_of.party
end

-- The class name party_class last read (with the address it was read at, as a hex string), for the log.
function M.pawn_class_name()
    local a = class_of.address
    return tostring(class_of.name) .. (a and string.format(" @%x", a) or "")
end

-- The address of the pawn M.pawn() last answered for (read right after a true M.pawn()), to tell a new world's pawn
-- from the one before a load.
function M.pawn_address()
    return class_of.address
end

M.in_battle = w.in_battle

local function enemies(each)
    local battle = w.cdo(BATTLE_API)
    if not battle then return end
    local list = {}
    local ret = safe(function() return battle:GetEnemyMembersRef(list) end)
    local value = ret ~= nil and ret or list
    local function try(e)
        if type(e) == "userdata" and (e:type() == "RemoteUnrealParam" or e:type() == "LocalUnrealParam") then e = e:get() end
        if w.valid(e) then each(battle, e) end
    end
    if type(value) == "table" and #value == 1 and type(value[1]) == "userdata" and value[1]:type() == "TArray" then
        value[1]:ForEach(function(_, e) try(e) end)
    elseif type(value) == "table" then
        for _, e in ipairs(value) do try(e) end
    elseif value then
        value:ForEach(function(_, e) try(e) end)
    end
end

-- The memory's boss: by its BattleCharaSpec id, or by its AI controller's class (<spec>_AIBP_C). In the game the spec
-- id read None in one fight while the controller class was EB2010_00_MidgarZolom_Standard_AIBP_C (2026-11-26).
function M.boss(spec)
    local found
    local controller_class = spec .. "_AIBP_C"
    enemies(function(battle, e)
        if found then return end
        if safe(function() return battle:GetBattleCharaSpec_DataTableID(e):ToString() end) == spec then found = e; return end
        local c = safe(function() return e:GetController() end)
        if w.valid(c) and M.class_name(c) == controller_class then found = e end
    end)
    return found
end

function M.hp_percent(e)
    local battle = w.cdo(BATTLE_API)
    return battle and safe(function() return battle:GetHPPercent(e) end) or nil
end

function M.set_hp_percent(e, pct)
    local battle = w.cdo(BATTLE_API)
    if battle then safe(function() battle:SetHPPercent(e, pct) end) end
end

-- A lead-in fight (rematch_run.lua, shorten_before): every enemy above pct percent HP is set to pct. Returns how many.
function M.shorten_enemies(pct)
    local n = 0
    enemies(function(battle, e)
        local hp = safe(function() return battle:GetHPPercent(e) end)
        if hp and hp > pct then
            safe(function() battle:SetHPPercent(e, pct) end)
            n = n + 1
        end
    end)
    return n
end

-- The in-memory difficulty override (DESIGN.md, the live difficulty switch): only the game's native Colosseum code
-- sets it, so it comes from the native helper (native/, BossRematchNative), which registers these globals into this Lua
-- state. Without the helper a rematch runs at the player's own difficulty and says so. Nothing in the game clears the
-- override on a load, so the return clears it.
M.DIFFICULTY_VALUES = {Easy = 0, Normal = 1, Hard = 2, Dynamic = 3}

function M.native_status()
    if type(BossRematchNativeStatus) ~= "function" then return nil, "no native helper" end
    local ok, status, extra = pcall(BossRematchNativeStatus)
    if not ok then return nil, tostring(status) end
    return status, extra
end

function M.set_difficulty(name)
    local value = M.DIFFICULTY_VALUES[name]
    if value == nil then return false, "unknown difficulty " .. tostring(name) end
    if type(BossRematchNativeSetDifficulty) ~= "function" then
        return false, "no native helper: the player's own difficulty"
    end
    local ok, done, why = pcall(BossRematchNativeSetDifficulty, value)
    if not ok then return false, tostring(done) end
    return done == true, why
end

function M.clear_difficulty()
    if type(BossRematchNativeClearDifficulty) ~= "function" then return false, "no native helper" end
    local ok, done, why = pcall(BossRematchNativeClearDifficulty)
    if not ok then return false, tostring(done) end
    return done == true, why
end

-- The game's own Action runner, through the native helper (native/src/sites.hpp): the row runs as a press on
-- a vending-machine field action would run it, with nothing spawned. "ok", or why it can't run (no helper, or game code
-- the helper could not find or does not recognise, refused with the reason).
function M.action_status()
    if type(BossRematchNativeActionStatus) ~= "function" then return "the native helper (BossRematchNative) isn't installed" end
    local ok, status, build = pcall(BossRematchNativeActionStatus)
    if not ok then return tostring(status) end
    return status, build
end

-- Queues the Action row `name` (a plain name: no _N suffix, so its FName number is 0). Game thread only.
function M.run_action(name)
    if type(BossRematchNativeRunAction) ~= "function" then return false, "no native helper" end
    local fname = safe(function() return FName(name) end)
    local index = fname and safe(function() return fname:GetComparisonIndex() end)
    if type(index) ~= "number" or index <= 0 then return false, "no FName for " .. tostring(name) end
    local ok, done, why = pcall(BossRematchNativeRunAction, index, 0)
    if not ok then return false, tostring(done) end
    return done == true, why
end

-- Arriving at the fight (owner, 2026-11-28: "a sleeker design"): the party is placed at the memory's fight start
-- behind the game's own loading screen. Both calls are the Story Steps core's, seen working from Lua in the game
-- (CSP probes, 2026-11-25): UEndMenuAPI.ShowLoadingScreen(WorldContextObject, LocationId, ShowLocationTip) /
-- HideLoadingScreen, and the pawn's K2_TeleportTo.
local MENU_API = "/Script/EndGame.Default__EndMenuAPI"
local function pawn_actor()
    if not w.valid(engine) then engine = FindFirstOf("GameEngine") end
    local statics = w.cdo(STATICS)
    if not (w.valid(engine) and statics) then return nil end
    local pawn = safe(function() return statics:GetPlayerPawn(engine.GameViewport, 0) end)
    if not w.valid(pawn) or not M.party_class(pawn) then return nil end
    return pawn
end

local function player_controller()
    if not w.valid(engine) then engine = FindFirstOf("GameEngine") end
    local statics = w.cdo(STATICS)
    if not (w.valid(engine) and statics) then return nil end
    local pc = safe(function() return statics:GetPlayerController(engine.GameViewport, 0) end)
    return w.valid(pc) and pc or nil
end

-- The cover is two layers. The game's loading screen alone came up late and went early (follow-up recording,
-- 2026-12-05): 1.3 s (Demon Gate) and 3.4 s (Reno and Rude, over the post-fight scene) after it was asked for, and the
-- game takes it down itself once a load ends, while a native field load shows the last frame of the old world, frozen
-- and fading (Lost Number's Begin: 40 s). Under it, a black fade filter of the game's own (UEndMenuAPI.AddFadeFilter,
-- the overlay its menus fade with): on at once and off at once, above the field and its HUD, under the loading screen's
-- spinner (ZOrder 1000), and it stays until we take it down. The Story Steps core holds the same filter under its
-- location jumps (seen in the game, CSP 2026-12-01: 9000 hid the spinner, 1000 kept it).
local BLACK, BLACK_ZORDER, BLACK_RGBA = "BossRematchBlack", 1000, {R = 0, G = 0, B = 0, A = 1}
local black_up = false

-- The voice category after our loading screen (sound_reset.lua): reset once whenever a cover that raised it ends.
local SEAD_STATICS = "/Script/SQEXSEAD.Default__SQEXSEADStatics"
M.sound = sound_reset.new{
    reset = function(fade)
        local st = w.cdo(SEAD_STATICS)
        if not st then return false, "no SEAD statics" end
        local ok, err = pcall(function() st:ResetAllCategoryTemporarySettings(fade) end)
        return ok, ok and nil or tostring(err)
    end,
}
-- A way out that ends the cover without cover(false) (the title way): the reset still owed, if any.
function M.sound_settle(why) return M.sound:ended(why) end
function M.cover(on)
    local m = w.cdo(MENU_API)
    if not m then return false, "no menu API" end
    if on then
        local p = pawn_actor()
        if not p then return false, "no pawn" end
        local bok, berr = true, nil
        if not black_up then
            local pc = player_controller()
            if pc then
                bok, berr = pcall(function()
                    m:AddFadeFilter(pc, FName(BLACK), BLACK_ZORDER, BLACK_RGBA, BLACK_RGBA, 0.0, false, false)
                end)
                black_up = bok
            else
                bok, berr = false, "no player controller"
            end
        end
        local ok, err = pcall(function() m:ShowLoadingScreen(p, FName("None"), false) end)
        if ok then M.sound:raised() end
        if ok and bok then return true end
        return ok or bok, "loading screen " .. (ok and "ok" or tostring(err)) .. "; black " .. (bok and "ok" or tostring(berr))
    end
    local bok, berr = pcall(function() m:RemoveFadeFilter(FName(BLACK), 0) end)
    black_up = false
    local ok, err = pcall(function() m:HideLoadingScreen() end)
    M.sound:ended("cover down")
    if ok and bok then return true end
    return false, "loading screen " .. (ok and "ok" or tostring(err)) .. "; black " .. (bok and "ok" or tostring(berr))
end

-- The pawn's world's streaming levels: {total, visible, should, sig}, or nil (no pawn, or not readable). The Story
-- Steps core reads the same calls to know an area has streamed in (seen in the game, CSP 2026-11-25). Each call walks
-- ~300 levels: read at most once a second.
function M.streaming()
    local p = pawn_actor()
    local world = p and safe(function() return p:GetWorld() end) or nil
    if not w.valid(world) then return nil end
    local arr = safe(function() return world.StreamingLevels end)
    if not arr then return nil end
    local s = {total = 0, visible = 0, should = 0}
    local ok = pcall(function()
        arr:ForEach(function(_, e)
            local l = e:get()
            if w.valid(l) then
                s.total = s.total + 1
                if safe(function() return l:IsLevelVisible() end) == true then s.visible = s.visible + 1 end
                if safe(function() return l:ShouldBeLoaded() end) == true then s.should = s.should + 1 end
            end
        end)
    end)
    if not ok then return nil end
    s.sig = string.format("%d/%d/%d", s.total, s.visible, s.should)
    return s
end

-- The party's place now: {x, y, z}, or nil.
function M.location()
    local p = pawn_actor()
    if not p then return nil end
    local l = safe(function() return p:K2_GetActorLocation() end)
    return l and {x = l.X, y = l.Y, z = l.Z} or nil
end

-- at: {x, y, z, yaw}; z is the floor there (the pawn is put a metre above it and lands).
function M.teleport(at)
    local p = pawn_actor()
    if not p then return false, "no pawn" end
    local rot = safe(function() return p:K2_GetActorRotation() end) or {Pitch = 0, Yaw = 0, Roll = 0}
    local ok, res = pcall(function()
        return p:K2_TeleportTo({X = at.x, Y = at.y, Z = at.z + 100}, {Pitch = 0, Yaw = at.yaw or rot.Yaw, Roll = 0})
    end)
    if not ok then return false, tostring(res) end
    return res ~= false, res == false and "teleport refused" or nil
end

-- The camera behind the party after the placement (2026-12-03, crash triage's Lifeclinger arrivals: the camera pitched
-- up at the sky in 6 of 16, with its yaw about 180 degrees from the level runs, though the mod's sequence was the same).
-- K2_TeleportTo turns the pawn only. The field camera is the game's native module stack (FEndFieldCameraOperator); it
-- does not follow the controller's control rotation (4232956 set it, logged "camera set", and the camera stayed at the
-- sky, CAM-LC-1/2), and its rotation is not exposed. What is exposed is the stack's own look-at layer, which the game's
-- scenes use: UEndCameraAPI.ActivateLookAtCamera(target, CameraModule row, input rotation, deactivate type, turn back)
-- and DeactivateFieldCameraModule(layer). So: under the cover, look at a point LOOK_AHEAD cm ahead along the arrival's
-- yaw (the pawn's own yaw for a point without one), LOOK_RISE cm above the pawn's middle, with the CameraModule row
-- LOOK_ROW; just before the cover comes down, deactivate the LookAt layer so the player has the camera again.
-- LOOK_DEACTIVATE is EEndCameraLookAtDeactivateType (0 ReturnPitch, 1 KeepPitch, 2 ResetPitch). New in the game as of
-- the next batch: check it on the arrival frames; tools/live/lookat.lua.template tries other rows and settings.
local CAMERA_API = "/Script/EndGame.Default__EndCameraAPI"
M.LOOK_ROW = "LookAt_Immediately"
M.LOOK_AHEAD = 1000
M.LOOK_RISE = 30
M.LOOK_INPUT = false
M.LOOK_DEACTIVATE = 2
M.LOOK_TURN_BACK = false
M.LAYER_LOOK_AT = 16 -- EEndCameraModuleLayer::LookAt

function M.face(at)
    local p = pawn_actor()
    if not p then return false, "no pawn" end
    local api = w.cdo(CAMERA_API)
    if not api then return false, "no camera API" end
    -- From the point itself (the pawn's middle stands about 90 cm over its floor), or where the pawn is.
    local loc = at and at.x and {X = at.x, Y = at.y, Z = at.z + 90} or safe(function() return p:K2_GetActorLocation() end)
    if not loc then return false, "no location" end
    local yaw = at and at.yaw
    if yaw == nil then
        local rot = safe(function() return p:K2_GetActorRotation() end)
        yaw = rot and rot.Yaw or 0
    end
    local r = math.rad(yaw)
    local target = {X = loc.X + M.LOOK_AHEAD * math.cos(r), Y = loc.Y + M.LOOK_AHEAD * math.sin(r), Z = loc.Z + M.LOOK_RISE}
    local ok, err = pcall(function()
        api:ActivateLookAtCamera(target, FName(M.LOOK_ROW), M.LOOK_INPUT, M.LOOK_DEACTIVATE, M.LOOK_TURN_BACK)
    end)
    return ok, ok and nil or tostring(err)
end

-- The look-at layer off again, so the player turns the camera (before the cover comes down; also once a fight has
-- started, so no look-at is left over).
function M.release_face()
    local api = w.cdo(CAMERA_API)
    if not api then return false, "no camera API" end
    local ok, err = pcall(function() api:DeactivateFieldCameraModule(M.LAYER_LOOK_AT) end)
    return ok, ok and nil or tostring(err)
end

-- Loading a save from the field, with no title screen (owner, 2026-11-28; native/src/sites.hpp): the Load menu's
-- own request, then the world restart the game's field load does. "ok" or why not.
function M.field_load_status()
    if type(BossRematchNativeFieldLoadProbe) ~= "function" then return "the native helper has no field load" end
    local ok, line = pcall(BossRematchNativeFieldLoadProbe)
    if not ok then return tostring(line) end
    return tostring(line):match("^status=ok ") and "ok" or tostring(line), line
end

-- Asks for save slot `slot`; field_load_tick() finishes it. Game thread only.
function M.field_load(slot)
    if type(BossRematchNativeFieldLoad) ~= "function" then return false, "no native field load" end
    local ok, done, why = pcall(BossRematchNativeFieldLoad, slot)
    if not ok then return false, tostring(done) end
    return done == true, why
end

-- "idle", "loading", "restarted", or "failed", why.
function M.field_load_tick()
    if type(BossRematchNativeFieldLoadTick) ~= "function" then return "failed", "no native field load" end
    local ok, state, why = pcall(BossRematchNativeFieldLoadTick)
    if not ok then return "failed", tostring(state) end
    return state, why
end

-- The title's "press any button" splash: UEndTitleMenu.OnPressedAnyButton (reflected; reads no input, found offline
-- 2026-11-28). For the way by the title, when the field load isn't available. Pressing it is when the game checks its
-- save slots ("Checking saved data...", 2026-12-03), so the title's Continue offers whatever is newest at that moment.
-- m: the splash main.lua's watch caught (title_watch.lua). Without one these search the object array, which held the
-- game thread for a few hundred ms (stall A/B 2, 2026-12-06): main.lua always passes it.
function M.title_splash_shown(m)
    m = m or FindFirstOf("EndTitleMenu")
    return w.valid(m) and safe(function() return m:IsVisible() end) == true
end

function M.press_title_splash(m)
    m = m or FindFirstOf("EndTitleMenu")
    if not w.valid(m) or safe(function() return m:IsVisible() end) ~= true then return false, "no title splash" end
    local ok, err = pcall(function() m:OnPressedAnyButton() end)
    return ok, ok and nil or tostring(err)
end

-- For save_dir.lua.
M.save_dir_deps = {
    user_dir = function()
        local k = w.cdo(KISMET)
        return k and safe(function() return k:GetPlatformUserDir():ToString() end) or nil
    end,
    list_dirs = function(path)
        local names = {}
        local p = io.popen('dir /b /ad "' .. path .. '" 2>nul')
        if not p then return names end
        for line in p:lines() do names[#names + 1] = line end
        p:close()
        return names
    end,
    exists = function(path)
        local f = io.open(path, "rb")
        if f then f:close() return true end
        return false
    end,
    saved_time = graft_build.saved_time,
    read = function(path)
        local f = io.open(path, "rb")
        if not f then return nil end
        local d = f:read("a")
        f:close()
        return d
    end,
    write = function(path, text)
        local f = io.open(path, "wb")
        if f then f:write(text); f:close() end
    end,
}

return M
