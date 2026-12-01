-- Boss Rematch: where the player's save files are. Documents can be moved (here it is on D:), so the base comes from
-- the game: KismetSystemLibrary.GetPlatformUserDir() + "My Games\FINAL FANTASY VII REBIRTH\" (seen 2026-11-24). Under
-- it, Epic keeps EOS\<account>\ and Steam keeps Steam\<SteamID64>\, and one PC can hold several accounts. The folder
-- in use is the one whose saves the game wrote last. Listing folders costs about 5 s from the game (io.popen), so
-- the answer is remembered in save-folder.txt beside the mod, and a remembered folder that still holds the game's
-- files is used as it is. (A player who switches accounts on this PC deletes save-folder.txt.)
--
-- deps: user_dir() -> string or nil, list_dirs(path) -> names, exists(path) -> bool, saved_time(path) -> ticks,
-- read(path), write(path, text). Pure logic; tested offline.
local M = {}

M.GAME = "My Games\\FINAL FANTASY VII REBIRTH\\"
M.STORES = {"EOS", "Steam"}
M.CACHE = "save-folder.txt"
M.SLOT_MAX = 99

local function newest_in(deps, dir)
    local best
    for n = 0, M.SLOT_MAX do
        local t = deps.saved_time(string.format("%s\\ff7rebirth%03d.sav", dir, n))
        if t and (not best or t > best) then best = t end
    end
    return best
end

local function usable(deps, dir) return dir ~= nil and dir ~= "" and deps.exists(dir .. "\\ff7rebirthcommon.sav") end

-- Returns the folder (no trailing backslash) and how it was found, or nil and why.
function M.find(deps, mod_dir)
    local cache = mod_dir .. M.CACHE
    local remembered = deps.read(cache)
    remembered = remembered and remembered:match("^%s*(.-)%s*$")
    if usable(deps, remembered) then return remembered, "remembered" end
    local base = deps.user_dir()
    if not base or base == "" then return nil, "no user folder from the game" end
    base = base:gsub("/", "\\")
    if not base:match("\\$") then base = base .. "\\" end
    base = base .. M.GAME
    -- Several accounts: the one whose saves the game wrote last.
    local best, best_t
    for _, store in ipairs(M.STORES) do
        for _, name in ipairs(deps.list_dirs(base .. store) or {}) do
            local dir = base .. store .. "\\" .. name
            if usable(deps, dir) then
                local t = newest_in(deps, dir)
                if t and (not best_t or t > best_t) then best, best_t = dir, t end
            end
        end
    end
    if not best then return nil, "no save folder under " .. base end
    deps.write(cache, best .. "\n")
    return best, "found"
end

return M
