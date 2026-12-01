-- Finding the save folder (save_dir.lua) and stamping a graft newest (graft_build.restamp), with fake files.
package.loaded["save_dir"] = nil
local save_dir = require("save_dir")
local graft_build = require("graft_build")

local function eq(a, b, what) if a ~= b then error(what .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end

local function fake(files, dirs)
    local d = {files = files, dirs = dirs, writes = {}, listed = 0}
    d.user_dir = function() return "D:/Documents/" end
    d.list_dirs = function(path) d.listed = d.listed + 1; return d.dirs[path] or {} end
    d.exists = function(path) return d.files[path] ~= nil end
    d.saved_time = function(path) local f = d.files[path]; return type(f) == "number" and f or nil end
    d.read = function(path) local f = d.files[path]; return type(f) == "string" and f or nil end
    d.write = function(path, text) d.writes[path] = text; d.files[path] = text end
    return d
end

local GAME = "D:\\Documents\\My Games\\FINAL FANTASY VII REBIRTH\\"
local A, B = GAME .. "EOS\\aaa", GAME .. "Steam\\765"
local MOD = "X:\\Mods\\BossRematch\\"

-- 1. Two accounts: the one written last wins, and is remembered.
local d = fake({
    [A .. "\\ff7rebirthcommon.sav"] = true, [A .. "\\ff7rebirth000.sav"] = 100, [A .. "\\ff7rebirth003.sav"] = 300,
    [B .. "\\ff7rebirthcommon.sav"] = true, [B .. "\\ff7rebirth001.sav"] = 200,
}, {[GAME .. "EOS"] = {"aaa", "empty"}, [GAME .. "Steam"] = {"765"}})
local dir, how = save_dir.find(d, MOD)
eq(dir, A, "newest account"); eq(how, "found", "found by listing"); eq(d.writes[MOD .. "save-folder.txt"], A .. "\n", "remembered")

-- 2. Next time: remembered, no listing.
d.listed = 0
dir, how = save_dir.find(d, MOD)
eq(dir, A, "same folder"); eq(how, "remembered", "from the cache"); eq(d.listed, 0, "no listing")

-- 3. A remembered folder that's gone: listed again.
d.files[A .. "\\ff7rebirthcommon.sav"] = nil
dir, how = save_dir.find(d, MOD)
eq(dir, B, "the other account"); eq(how, "found", "listed again")

-- 4. Nothing there.
d = fake({}, {})
dir, how = save_dir.find(d, MOD)
eq(dir, nil, "none"); assert(how:find("no save folder"), how)

-- 5. Restamp: the time field changes, nothing else, and reads back.
local data = string.rep("\1", graft_build.SAVED_TIME) .. string.rep("\0", 8) .. string.rep("\2", 100)
local stamped = graft_build.restamp(data, 1764120000)
eq(#stamped, #data, "same size")
eq(stamped:sub(1, graft_build.SAVED_TIME), data:sub(1, graft_build.SAVED_TIME), "before untouched")
eq(stamped:sub(graft_build.SAVED_TIME + 9), data:sub(graft_build.SAVED_TIME + 9), "after untouched")
eq((string.unpack("<i8", stamped, graft_build.SAVED_TIME + 1)), 621355968000000000 + 1764120000 * 10000000, "ticks")
