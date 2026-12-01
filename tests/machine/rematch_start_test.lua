-- Getting a rematch ready (rematch_start.lua) with real files in a temp folder: the graft goes into the autosave slot
-- only after every file is backed up, the player's newest save is the source, and a failure leaves nothing changed.
package.loaded["rematch_start"] = nil
local start = require("rematch_start")
local rt = require("return_ticket")
local gb = require("graft_build")

local function eq(a, b, what) if a ~= b then error(what .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end
local function put(path, data) local f = assert(io.open(path, "wb")); f:write(data); f:close() end
local function get(path) local f = io.open(path, "rb"); if not f then return nil end local d = f:read("a"); f:close(); return d end

local game = TEST_TMP .. "\\FINAL FANTASY VII REBIRTH"
local saves, mod = game .. "\\EOS\\acct", TEST_TMP .. "\\mod\\"
for _, d in ipairs({game, game .. "\\EOS", saves, mod, mod .. "checkpoints"}) do os.execute('mkdir "' .. d .. '" >nul 2>nul') end

-- A tiny "save": 0x4000 bytes; the write time at 0x3DC0. Resident main block 0x10..0x110, a copy at 0x2000, a
-- checkpoint section 0x3000..0x3100.
local SIZE = 0x4000
local function save(fill, ticks)
    local d = string.rep(fill, SIZE)
    return d:sub(1, gb.SAVED_TIME) .. string.pack("<i8", ticks) .. d:sub(gb.SAVED_TIME + 9)
end
local player_old, player_new = save("a", 100), save("p", 300)
local function pack_bytes()
    local parts = {"BRGP", string.pack("<I4I4I4", 1, SIZE, 0x100), string.pack("<I4I4I4", 2, 0x10, 0x2000),
        string.pack("<I4I4I4", 1, 0x3000, 0x3100), string.pack("<I4I4I4", 1, 0x3010, 4) .. "CKPT",
        string.pack("<I4", 1), string.pack("<I4I4B", 0x20, 2, 1) .. "S1" .. "S2"}
    return table.concat(parts)
end
put(mod .. "checkpoints\\cp1.bin", pack_bytes())
local original = {["ff7rebirth000.sav"] = player_old, ["ff7rebirth013.sav"] = player_new,
    ["ff7rebirthcommon.sav"] = "common", ["ff7rebirthdevice.sav"] = "device"}
for name, data in pairs(original) do put(saves .. "\\" .. name, data) end

local deps = {mod_dir = mod, marker_dir = mod:sub(1, -2), now = function() return 1764120000 end,
    save_dir_deps = {
        user_dir = function() return TEST_TMP:gsub("\\", "/") .. "/" end,
        list_dirs = function(path) if path:match("EOS$") then return {"acct"} end return {} end,
        exists = function(path) return get(path) ~= nil end,
        saved_time = gb.saved_time, read = get, write = put,
    }}
-- save_dir looks under <user dir>My Games\...: point the game folder there.
save_dirs = require("save_dir"); save_dirs.GAME = "FINAL FANTASY VII REBIRTH\\"

-- 1. Ready: backup, graft in 000 from slot 13 (the newest), plan written.
local memory = {id = "Chapt_0002_180", checkpoint = "cp1"}
local ok, r = start.prepare({memory = "Chapt_0002_180", phase = 2, difficulty = "Hard"}, memory, deps)
assert(ok, tostring(r))
eq(r.player, "ff7rebirth013.sav", "newest save is the source"); eq(r.return_slot, 13, "return slot")
eq(r.return_dir, game .. "\\BossRematch-return", "return folder beside the stores")
local g = get(saves .. "\\ff7rebirth000.sav")
eq(#g, SIZE, "graft size")
eq(g:sub(0x3011, 0x3014), "CKPT", "checkpoint section data"); eq(g:sub(0x3001, 0x3001), "\0", "zero fill")
eq(g:sub(0x31, 0x32), "S1", "story bytes in the main block"); eq(g:sub(0x2021, 0x2022), "S2", "and in the copy")
eq(g:sub(0x11, 0x11), "p", "player's bytes elsewhere")
eq((string.unpack("<i8", g, gb.SAVED_TIME + 1)), 621355968000000000 + 1764120000 * 10000000, "stamped newest")
assert(rt.pending(r.return_dir), "ticket open")
local plan = start.read_plan(r.return_dir)
eq(plan.memory, "Chapt_0002_180", "plan memory"); eq(plan.phase, 2, "plan phase"); eq(plan.difficulty, "Hard", "plan Hard")
eq(plan.return_slot, 13, "plan slot")

-- 2. A second start is refused while the return is due.
local ok2, why2 = start.prepare({memory = "Chapt_0002_180", phase = 1, difficulty = "Easy"}, memory, deps)
eq(ok2, false, "refused while pending"); assert(tostring(why2):find("return_pending"), why2)

-- 3. The return puts everything back.
local rok = rt.restore(r.return_dir, deps.marker_dir, true)
assert(rok, "restored")
for name, data in pairs(original) do eq(get(saves .. "\\" .. name), data, "back: " .. name) end

-- 4. No pack: refused before anything is written.
local ok3, why3 = start.prepare({memory = "X"}, {id = "X", checkpoint = "missing"}, deps)
eq(ok3, false, "no pack"); assert(why3:find("checkpoint pack"), why3)
assert(not rt.pending(r.return_dir), "no ticket")
for name, data in pairs(original) do eq(get(saves .. "\\" .. name), data, "untouched: " .. name) end

-- 5. At the title: the graft unchanged leaves it alone; replaced by the jump's autosave (2026-11-26; loading that goes
--    back to the title), the graft is built again from the backup of the player's save, stamped newer than the
--    autosave, and the backups stay the player's: the return puts the original files back.
local ok5, r5 = start.prepare({memory = "Chapt_0002_180", phase = 2, difficulty = "Hard"}, memory, deps)
assert(ok5, tostring(r5))
local t_ok, t_why = start.at_title(r5, memory, deps)
eq(t_ok, true, "unchanged ok"); eq(t_why, "unchanged", "graft still there")
local autosave = save("j", 621355968000000000 + (1764120000 + 30) * 10000000) -- the jump's autosave, 30 s later
put(saves .. "\\ff7rebirth000.sav", autosave)
t_ok, t_why = start.at_title(r5, memory, deps)
eq(t_ok, true, "rebuilt ok"); eq(t_why, "rebuilt", "graft built again")
local g5 = get(saves .. "\\ff7rebirth000.sav")
eq(g5:sub(0x11, 0x11), "p", "graft from the player's save, not the autosave"); eq(g5:sub(0x31, 0x32), "S1", "with the story")
eq((string.unpack("<i8", g5, gb.SAVED_TIME + 1)), 621355968000000000 + (1764120000 + 31) * 10000000, "newer than the autosave")
eq(get(r5.return_dir .. "\\ff7rebirth000.sav"), player_old, "backups untouched")
t_ok, t_why = start.at_title(r5, memory, deps)
eq(t_why, "unchanged", "the new graft is recognised")
assert(rt.restore(r5.return_dir, deps.marker_dir, true), "restored")
for name, data in pairs(original) do eq(get(saves .. "\\" .. name), data, "back after the title: " .. name) end
