-- Game calls for the Relive Memories menu: the game's own choice window (UEndMenuAPI.ShowMessageWindow, widget
-- Com_Window_01_C), pausing, and the keys held. Game thread only. Taken from Simulator Upgrade's ui_window.lua
-- (FFVII-Rebirth-Simulator-Overhaul, ue4ss/SimOverhaulUI, MIT, same authors), only the calls this menu uses.
--
-- Rule of this game's UE4SS: naming a member an object lacks, or calling a function it doesn't have, breaks the Lua
-- state until a restart, even inside pcall. So every member used here is one the header dump shows on the class.
local M = {}

local MENU_API = "/Script/EndGame.Default__EndMenuAPI"
local BATTLE_API = "/Script/EndGame.Default__EndBattleAPI"
local SYSTEM_API = "/Script/EndGame.Default__EndSystemAPI"
local DB_API = "/Script/EndDataBase.Default__EndDataBaseDataBaseAPI"
local STATICS = "/Script/Engine.Default__GameplayStatics"
M.FLAGS = {none = 0, left = 1, pause_menu = 2} -- EEndMenuMessageWindowFlags (LeftAlignedOptions 1, PauseMenu 2)

local function safe(f, ...)
    local ok, a, b = pcall(f, ...)
    if ok then return a, b end
    return nil
end
M.safe = safe

function M.valid(o) return o ~= nil and safe(function() return o:IsValid() end) == true end

local cdos = {}
local function cdo(path)
    local o = cdos[path]
    if not M.valid(o) then o = StaticFindObject(path); cdos[path] = o end
    return M.valid(o) and o or nil
end
M.cdo = cdo

function M.leader()
    local b = cdo(BATTLE_API)
    return b and safe(function() return b:GetPartyLeader() end) or nil
end

function M.in_battle()
    local b = cdo(BATTLE_API)
    return b ~= nil and safe(function() return b:IsInBattle() end) == true
end

function M.paused()
    local s, leader = cdo(STATICS), M.leader()
    return s ~= nil and leader ~= nil and safe(function() return s:IsGamePaused(leader) end) == true
end

function M.pause(on)
    local s, leader = cdo(STATICS), M.leader()
    if not (s and leader) then return false end
    return safe(function() s:SetGamePaused(leader, on); return true end) == true
end

-- The player's own story flag (the Hard rule reads stfComn_Release_ChapterSelect before any rematch loads).
function M.is_flag(name)
    local db = cdo(DB_API)
    return (db and safe(function() return db:IsStoryFlag(FName(name)) end)) == true
end

-- The difficulty the running game uses now (IsDifficulty, values EASY 0, NORMAL 1, HARD 2, ADVANCE 3 = Dynamic).
function M.difficulty()
    local db = cdo(DB_API)
    if not db then return nil end
    for value, name in pairs({[0] = "Easy", [1] = "Normal", [2] = "Hard", [3] = "Dynamic"}) do
        if safe(function() return db:IsDifficulty(value) end) == true then return name end
    end
    return nil
end

local fkeys = {}
-- Through the game's UEndSystemAPI.IsInputKeyDown (static), which still reads the pad while a choice window has the
-- input focus.
function M.system_keys_down(names)
    local down = {}
    local sys = cdo(SYSTEM_API)
    if not sys then return down end
    for _, name in ipairs(names) do
        local key = fkeys[name]
        if not key then key = {KeyName = FName(name)}; fkeys[name] = key end
        if safe(function() return sys:IsInputKeyDown(key) end) == true then down[name] = true end
    end
    return down
end

function M.show(body, options, flags)
    local menu, leader = cdo(MENU_API), M.leader()
    if not (menu and leader) then return nil, "no menu API or party leader" end
    local w = safe(function() return menu:ShowMessageWindow(leader, body, options, flags or M.FLAGS.pause_menu) end)
    if not M.valid(w) then return nil, "ShowMessageWindow returned nothing" end
    return w
end

function M.closed(w)
    if not M.valid(w) then return true end
    local menu = cdo(MENU_API)
    local c = menu and safe(function() return menu:IsMessageWindowClosed(w) end)
    return c ~= false
end

function M.selected(w)
    local menu = cdo(MENU_API)
    local i = menu and M.valid(w) and safe(function() return menu:GetMessageWindowSelectedIndex(w) end)
    return type(i) == "number" and i or nil
end

function M.pause_menu_open()
    local menu = cdo(MENU_API)
    return menu ~= nil and safe(function() return menu:IsPauseMenuClosed() end) == false
end

function M.hide_pause_menu()
    local menu = cdo(MENU_API)
    if menu then safe(function() menu:HidePauseMenu() end) end
end

function M.hide(w)
    local menu = cdo(MENU_API)
    if menu and M.valid(w) then safe(function() menu:HideMessageWindow(w) end) end
end

return M
