-- Boss Rematch: the return ticket. A rematch is practice only: nothing earned in it is kept (owner, 2026-11-23).
--
-- Before a rematch loads, every save file (ff7rebirth000-099.sav, ff7rebirthcommon.sav, ff7rebirthdevice.sav) is
-- copied to the return folder and read back byte for byte. Only then is the ticket written, and only then may the
-- rematch put its save in the autosave slot. The return copies every file back, removes save files the rematch
-- created, reads each one back, and removes the ticket last. If the game crashes or is closed mid-rematch, the
-- ticket is still there at the next start, and the mod restores before anything else.
--
-- Every step can be repeated: a crash during the backup leaves no ticket and the saves untouched; a crash during the
-- restore leaves the ticket, and the next restore starts again. Backups are deleted only after a verified restore.
--
-- The return-pending marker (Story Steps core docs/HANDSHAKE.md) tells the core and Chapter Select Plus that a return
-- is due: state=pending from the ticket until the files are back, state=restored from then until the player's save is
-- loaded (M.clear). At start, nothing is loaded yet, so a restore there clears it at once.
--
-- Pure Lua (io, os): tested offline by tests/machine/return_ticket_test.lua.

local M = {}

M.SLOT_MAX = 99
M.TICKET = "ticket.txt"
M.MARKER = "return-pending.txt"  -- in the core's folder (until it exists, Boss Rematch's own): HANDSHAKE.md
M.MARKER_FORMAT = 1
M.README = "README.txt"
M.README_TEXT = [[
Boss Rematch return folder.

While a rematch runs, this folder holds a copy of every FINAL FANTASY VII REBIRTH save file as it was before the
rematch. The mod copies them back when the rematch ends, or at the next game start if the game closed mid-rematch.

If the mod has been removed and ticket.txt is still here: with the game closed, copy every .sav file from this
folder back into the save folder named in ticket.txt (save_dir), replacing the files there.
]]

local function join(dir, name) return dir .. "\\" .. name end

local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("a")
    f:close()
    return data
end

local function exists(path)
    local f = io.open(path, "rb")
    if f then f:close() return true end
    return false
end

-- Write through a temporary file, read it back, then swap it in. On Windows os.rename doesn't replace, so the old
-- file is removed first; a crash in between leaves the temporary file and the backup, and the step is repeated.
local function write_checked(path, data)
    local tmp = path .. ".brtmp"
    local f, err = io.open(tmp, "wb")
    if not f then return false, "open " .. tmp .. ": " .. tostring(err) end
    f:write(data)
    f:close()
    if read(tmp) ~= data then os.remove(tmp) return false, "read-back differs: " .. tmp end
    if exists(path) then
        local ok, rerr = os.remove(path)
        if not ok then os.remove(tmp) return false, "remove " .. path .. ": " .. tostring(rerr) end
    end
    local ok, nerr = os.rename(tmp, path)
    if not ok then return false, "rename " .. tmp .. ": " .. tostring(nerr) end
    if read(path) ~= data then return false, "read-back differs: " .. path end
    return true
end

M.write_checked = write_checked

function M.save_files(save_dir)
    local names = {}
    for n = 0, M.SLOT_MAX do
        local name = string.format("ff7rebirth%03d.sav", n)
        if exists(join(save_dir, name)) then names[#names + 1] = name end
    end
    for _, name in ipairs({ "ff7rebirthcommon.sav", "ff7rebirthdevice.sav" }) do
        if exists(join(save_dir, name)) then names[#names + 1] = name end
    end
    return names
end

local function parse_ticket(text)
    local t = { files = {} }
    for line in text:gmatch("[^\r\n]+") do
        local key, value = line:match("^([%w_]+)=(.*)$")
        if key == "file" then
            local name, size = value:match("^(%S+) (%d+)$")
            t.files[#t.files + 1] = { name = name, size = tonumber(size) }
        elseif key then
            t[key] = value
        end
    end
    return t
end

function M.read_ticket(return_dir)
    local text = read(join(return_dir, M.TICKET))
    if not text then return nil end
    return parse_ticket(text)
end

function M.pending(return_dir) return exists(join(return_dir, M.TICKET)) end

local MARKER_KEYS = { "format", "owner", "state", "return_dir", "save_dir", "return_slot", "since" }

local function write_marker(marker_dir, m)
    local lines = {}
    for _, key in ipairs(MARKER_KEYS) do lines[#lines + 1] = key .. "=" .. tostring(m[key]) end
    return write_checked(join(marker_dir, M.MARKER), table.concat(lines, "\n") .. "\n")
end

-- The marker as a table, or nil when there is none. A file that won't parse counts as set and pending.
function M.read_marker(marker_dir)
    local text = read(join(marker_dir, M.MARKER))
    if not text then return nil end
    local m = {}
    for line in text:gmatch("[^\r\n]+") do
        local key, value = line:match("^([%w_]+)=(.*)$")
        if key then m[key] = value end
    end
    m.format = tonumber(m.format)
    if not m.format or not m.state or not m.return_dir then return { state = "pending", unparsed = true } end
    return m
end

-- "pending", "restored" or "" for the live flag (StoryStepsCore.ReturnPending).
function M.state(marker_dir)
    local m = M.read_marker(marker_dir)
    return m and m.state or ""
end

-- After the player's own save has loaded back and been checked: the return is complete.
function M.clear(marker_dir)
    os.remove(join(marker_dir, M.MARKER))
    return true
end

-- Back up every save file and write the ticket. Refuses while a ticket is pending: the earlier rematch's return
-- comes first, so a second rematch can never back up the first one's state as the player's.
function M.open(save_dir, return_dir, marker_dir, opts)
    opts = opts or {}
    local note = opts.note
    if M.pending(return_dir) then return false, "return_pending" end
    if marker_dir and M.read_marker(marker_dir) then return false, "return_pending" end
    local names = M.save_files(save_dir)
    if #names == 0 then return false, "no save files in " .. save_dir end
    local lines = { "state=armed", "save_dir=" .. save_dir, "note=" .. tostring(note or ""), "time=" .. os.time() }
    for _, name in ipairs(names) do
        local data = read(join(save_dir, name))
        if not data then return false, "read " .. name end
        local ok, err = write_checked(join(return_dir, name), data)
        if not ok then return false, err end
        lines[#lines + 1] = string.format("file=%s %d", name, #data)
    end
    local ok, err = write_checked(join(return_dir, M.README), M.README_TEXT)
    if not ok then return false, err end
    -- The ticket last: from here on, the next start restores.
    ok, err = write_checked(join(return_dir, M.TICKET), table.concat(lines, "\n") .. "\n")
    if not ok then return false, err end
    if marker_dir then
        ok, err = write_marker(marker_dir, {
            format = M.MARKER_FORMAT, owner = "BossRematch", state = "pending", return_dir = return_dir,
            save_dir = save_dir, return_slot = opts.return_slot or -1, since = os.time(),
        })
        if not ok then return false, err end
    end
    return true, #names
end

-- Put every file back as it was, set aside save files the rematch created, and close the ticket. In the game (at the
-- title) the marker becomes state=restored until the player's save is loaded; at start (at_start) it is cleared.
--
-- The same work in steps (M.restorer): each step() handles one save file (compare, and rewrite if it differs), the
-- set-aside, one file's final check, or the close. Each file is ~23 MB, and the whole restore reads ~2.5 GB, which
-- froze the picture for 7-9 s when it ran in one game-thread call (Return to your game, 2026-12-04). In steps, the
-- game draws frames between them. The order and every check are those of M.restore, which runs the steps to the end.
-- step() -> done, ok, result: done false while more steps remain; once done, ok and result are restore's.
function M.restorer(return_dir, marker_dir, at_start)
    local r = { phase = "open", i = 0, restored = 0, set_aside = 0, listed = {} }
    local t
    local function finish(ok, result) r.phase, r.ok, r.result = "done", ok, result; return true, ok, result end
    function r:step()
        if self.phase == "done" then return true, self.ok, self.result end
        if self.phase == "open" then
            t = M.read_ticket(return_dir)
            if not t then return finish(true, "nothing_pending") end
            self.phase, self.i, self.total = "copy", 0, #t.files
            return false
        end
        local save_dir = t.save_dir
        if self.phase == "copy" then
            self.i = self.i + 1
            local f = t.files[self.i]
            if not f then self.phase = "aside"; return false end
            self.listed[f.name] = true
            local data = read(join(return_dir, f.name))
            if not data or #data ~= f.size then return finish(false, "backup missing or wrong size: " .. f.name) end
            if read(join(save_dir, f.name)) ~= data then
                local ok, err = write_checked(join(save_dir, f.name), data)
                if not ok then return finish(false, err) end
                self.restored = self.restored + 1
            end
            return false
        end
        if self.phase == "aside" then
            -- A save file that wasn't there before the rematch came from it: moved into the return folder, not deleted.
            for _, name in ipairs(M.save_files(save_dir)) do
                if not self.listed[name] then
                    local target = join(return_dir, "created-" .. tostring(t.time) .. "-" .. name)
                    local ok, err = os.rename(join(save_dir, name), target)
                    if not ok then return finish(false, "set aside " .. name .. ": " .. tostring(err)) end
                    self.set_aside = self.set_aside + 1
                end
            end
            self.phase, self.i = "check", 0
            return false
        end
        if self.phase == "check" then
            -- Check everything once more before the ticket goes.
            self.i = self.i + 1
            local f = t.files[self.i]
            if not f then self.phase = "close"; return false end
            if read(join(save_dir, f.name)) ~= read(join(return_dir, f.name)) then
                return finish(false, "still differs after restore: " .. f.name)
            end
            return false
        end
        -- close
        local ok, err = os.remove(join(return_dir, M.TICKET))
        if not ok then return finish(false, "remove ticket: " .. tostring(err)) end
        if marker_dir then
            local m = M.read_marker(marker_dir)
            if at_start or not m or m.unparsed then
                M.clear(marker_dir)
            else
                m.state = "restored"
                local wok, werr = write_marker(marker_dir, m)
                if not wok then return finish(false, "marker: " .. tostring(werr)) end
            end
        end
        for _, f in ipairs(t.files) do os.remove(join(return_dir, f.name)) end
        os.remove(join(return_dir, M.README)) -- it explains the backups, which are gone now
        return finish(true, { restored = self.restored, set_aside = self.set_aside, files = #t.files })
    end
    return r
end

function M.restore(return_dir, marker_dir, at_start)
    local r = M.restorer(return_dir, marker_dir, at_start)
    while true do
        local done, ok, result = r:step()
        if done then return ok, result end
    end
end

-- At game start, before anything is loaded: a pending marker left by a crash restores; a restored one (or one whose
-- ticket is gone, so the files are back) is cleared. A marker this code can't read is kept, so everything stays blocked.
function M.recover_at_start(marker_dir)
    local m = M.read_marker(marker_dir)
    if not m then return true, "nothing_pending" end
    if m.unparsed then return false, "marker_unreadable" end
    if m.format > M.MARKER_FORMAT then return false, "marker_format_" .. m.format end
    if not M.pending(m.return_dir) then M.clear(marker_dir) return true, "cleared_restored" end
    return M.restore(m.return_dir, marker_dir, true)
end

return M
