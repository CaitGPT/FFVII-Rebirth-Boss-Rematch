-- Return ticket: nothing earned in a rematch may reach the player's saves, including after a crash.
local rt = require("return_ticket")

local base = TEST_TMP
local saves, ret, mod = base .. "\\saves", base .. "\\return", base .. "\\mod"
for _, d in ipairs({ saves, ret, mod }) do os.execute('mkdir "' .. d .. '" >nul 2>nul') end

local function put(path, data) local f = assert(io.open(path, "wb")); f:write(data); f:close() end
local function get(path) local f = io.open(path, "rb"); if not f then return nil end local d = f:read("a"); f:close(); return d end
local function eq(a, b, what) if a ~= b then error(what .. ": " .. tostring(a) .. " ~= " .. tostring(b), 2) end end

-- The player's files.
local original = {
    ["ff7rebirth000.sav"] = string.rep("A", 5000) .. "autosave",
    ["ff7rebirth013.sav"] = string.rep("B", 4000) .. "manual",
    ["ff7rebirthcommon.sav"] = "common: difficulty 0",
    ["ff7rebirthdevice.sav"] = "device",
}
local function reset_saves()
    for n = 0, rt.SLOT_MAX do os.remove(saves .. string.format("\\ff7rebirth%03d.sav", n)) end
    for name, data in pairs(original) do put(saves .. "\\" .. name, data) end
end
local function check_original(what)
    for name, data in pairs(original) do eq(get(saves .. "\\" .. name), data, what .. " " .. name) end
    eq(get(saves .. "\\ff7rebirth026.sav"), nil, what .. " created slot left behind")
end

-- 1. A rematch: graft into the autosave slot, the fight's autosave, a changed difficulty, a new slot. All undone.
reset_saves()
local ok, n = rt.open(saves, ret, mod, { note = "test", return_slot = 13 })
assert(ok, n); eq(n, 4, "files backed up")
assert(rt.pending(ret), "ticket written")
local m = rt.read_marker(mod)
eq(m.format, 1, "marker format"); eq(m.owner, "BossRematch", "marker owner"); eq(m.state, "pending", "marker state")
eq(m.return_dir, ret, "marker return_dir"); eq(m.save_dir, saves, "marker save_dir"); eq(m.return_slot, "13", "return slot")
eq(rt.state(mod), "pending", "live flag value")
assert(get(ret .. "\\" .. rt.README), "readme beside the backups")
put(saves .. "\\ff7rebirth000.sav", "graft, then the post-fight autosave: EXP, AP, gil, items")
put(saves .. "\\ff7rebirthcommon.sav", "common: difficulty 2")
put(saves .. "\\ff7rebirth026.sav", "a save made during the rematch")
local ok2, res = rt.restore(ret, mod)
assert(ok2, res)
eq(res.restored, 2, "files restored"); eq(res.set_aside, 1, "created files set aside")
check_original("after return")
assert(not rt.pending(ret), "ticket removed")
eq(rt.state(mod), "restored", "marker stays until the player's save is loaded")
local okr = rt.open(saves, ret, mod, {})
eq(okr, false, "no new rematch while restored")
rt.clear(mod)
eq(rt.state(mod), "", "marker cleared after the load")

-- 2. Restoring again is harmless.
local ok3, again = rt.restore(ret, mod)
assert(ok3); eq(again, "nothing_pending", "second restore")

-- 3. A second rematch can't open while a return is pending.
reset_saves()
assert(rt.open(saves, ret, mod, "first"))
put(saves .. "\\ff7rebirth000.sav", "first rematch's state")
local ok4, why = rt.open(saves, ret, mod, { note = "second" })
eq(ok4, false, "second open refused"); eq(why, "return_pending", "refusal reason")

-- 4. The game is closed mid-rematch, and the crash lands in the middle of a restore: the autosave slot is gone and only
--    a half-written temporary file is left. The next start recovers everything.
os.remove(saves .. "\\ff7rebirth000.sav")
put(saves .. "\\ff7rebirth000.sav.brtmp", "half")
put(saves .. "\\ff7rebirthdevice.sav", "rematch device")
local ok5, rec = rt.recover_at_start(mod)
assert(ok5, rec)
check_original("after recovery at start")
assert(not rt.pending(ret), "ticket removed after recovery")
eq(rt.state(mod), "", "marker cleared at start: nothing is loaded yet")

-- 5. A crash while the backup was being made leaves no ticket: nothing is restored and nothing was changed.
reset_saves()
put(ret .. "\\ff7rebirth000.sav", "a stale partial backup")
local ok6, none = rt.recover_at_start(mod)
assert(ok6); eq(none, "nothing_pending", "no ticket, nothing to do")
check_original("untouched without a ticket")

-- 5b. A marker left in state restored (crash between the return and the load) is cleared at start.
put(mod .. "\\" .. rt.MARKER, "format=1\nowner=BossRematch\nstate=restored\nreturn_dir=" .. ret .. "\n")
local ok8, c = rt.recover_at_start(mod)
assert(ok8); eq(c, "cleared_restored", "restored marker cleared"); eq(rt.state(mod), "", "no marker")

-- 5c. A newer or unreadable marker is kept, so everything stays blocked.
put(mod .. "\\" .. rt.MARKER, "format=2\nowner=BossRematch\nstate=pending\nreturn_dir=" .. ret .. "\n")
local ok9, f2 = rt.recover_at_start(mod)
eq(ok9, false, "newer marker not handled"); eq(f2, "marker_format_2", "reason"); eq(rt.state(mod), "pending", "kept")
put(mod .. "\\" .. rt.MARKER, "garbage")
local ok10, u = rt.recover_at_start(mod)
eq(ok10, false, "unreadable marker"); eq(u, "marker_unreadable", "reason"); eq(rt.state(mod), "pending", "counts as pending")
rt.clear(mod)

-- 6. A missing backup stops the restore and keeps the ticket, so nothing is lost.
assert(rt.open(saves, ret, mod, { note = "broken" }))
os.remove(ret .. "\\ff7rebirth013.sav")
local ok7, err = rt.restore(ret, mod)
eq(ok7, false, "restore refused with a backup missing"); assert(err:find("ff7rebirth013"), err)
assert(rt.pending(ret), "ticket kept")

-- 7. The same restore in steps (Return to your game: the game draws frames between them). One file per copy step,
--    one set-aside step, one file per check step, the close, the same result, and done stays done.
put(ret .. "\\ff7rebirth013.sav", original["ff7rebirth013.sav"]) -- the backup test 6 removed
put(saves .. "\\ff7rebirth000.sav", "the rematch's autosave")
put(saves .. "\\ff7rebirth027.sav", "another save made during the rematch")
local r = rt.restorer(ret, mod)
local steps, done, ok11, res11 = 0, false, nil, nil
while not done do
    steps = steps + 1
    done, ok11, res11 = r:step()
    if not done and steps == 3 then eq(get(saves .. "\\ff7rebirth027.sav"), "another save made during the rematch", "nothing set aside yet") end
end
assert(ok11, res11)
eq(steps, 1 + 5 + 1 + 5 + 1, "open, 4 files + end, set-aside, 4 checks + end, close")
eq(res11.restored, 1, "stepped: files restored"); eq(res11.set_aside, 1, "stepped: created file set aside")
check_original("after the stepped return")
assert(not rt.pending(ret), "stepped: ticket removed")
local d2, ok12, res12 = r:step()
assert(d2 and ok12 and res12 == res11, "done stays done")
local d3, ok13, none13 = rt.restorer(ret, mod):step()
assert(d3 and ok13); eq(none13, "nothing_pending", "stepped: nothing pending")
rt.clear(mod)
