-- Boss Rematch: build a graft in the game. The player's own save plus a checkpoint pack (tools/graft_pack.py) give
-- the save the rematch loads: every byte the player owns is the player's, the story and world the boss needs are the
-- checkpoint's (DESIGN.md, "The plan"). Same rules and same result as tools/graft.py, byte for byte
-- (`graft_pack.py check` runs this file against it).
--
-- Pure Lua 5.4 (string.unpack, bit operators): tested offline, no game calls.
local M = {}

M.MAGIC, M.VERSION = "BRGP", 1

-- Read a pack. Returns the pack table, or nil and why.
function M.parse(data)
    if type(data) ~= "string" or data:sub(1, 4) ~= M.MAGIC then return nil, "not a checkpoint pack" end
    local version, save_size, length, pos = string.unpack("<I4I4I4", data, 5)
    if version ~= M.VERSION then return nil, "pack version " .. version end
    local p = {save_size = save_size, length = length, copies = {}, sections = {}, chunks = {}, runs = {}}
    local n
    n, pos = string.unpack("<I4", data, pos)
    for i = 1, n do p.copies[i], pos = string.unpack("<I4", data, pos) end
    n, pos = string.unpack("<I4", data, pos)
    for i = 1, n do
        local a, b
        a, b, pos = string.unpack("<I4I4", data, pos)
        p.sections[i] = {a, b}
    end
    n, pos = string.unpack("<I4", data, pos)
    for i = 1, n do
        local at, len
        at, len, pos = string.unpack("<I4I4", data, pos)
        p.chunks[i] = {at, data:sub(pos, pos + len - 1)}
        pos = pos + len
    end
    n, pos = string.unpack("<I4", data, pos)
    for i = 1, n do
        local at, len, full
        at, len, full, pos = string.unpack("<I4I4B", data, pos)
        local run = {at = at, len = len, values = {}}
        if full == 0 then run.mask = data:sub(pos, pos + len - 1); pos = pos + len end
        for c = 1, #p.copies do run.values[c] = data:sub(pos, pos + len - 1); pos = pos + len end
        p.runs[i] = run
    end
    if pos ~= #data + 1 then return nil, "pack has " .. (#data + 1 - pos) .. " bytes left over" end
    return p
end

-- One resident copy: the player's main block, with the checkpoint copy's story bytes (whole, or masked bits).
local function resident(base, pack, c)
    local out, at = {}, 1
    for _, run in ipairs(pack.runs) do
        local s = run.at + 1
        if s > at then out[#out + 1] = base:sub(at, s - 1) end
        local values = run.values[c]
        if not run.mask then
            out[#out + 1] = values
        else
            local bytes = {}
            for i = 1, run.len do
                local m = run.mask:byte(i)
                bytes[i] = string.char((base:byte(s + i - 1) & ~m & 0xFF) | (values:byte(i) & m))
            end
            out[#out + 1] = table.concat(bytes)
        end
        at = s + run.len
    end
    if at <= #base then out[#out + 1] = base:sub(at) end
    return table.concat(out)
end

-- The graft, as one string the size of a save. Refuses a player save of another size.
function M.build(player, pack)
    if #player ~= pack.save_size then
        return nil, string.format("player save is %d bytes, the checkpoint's %d", #player, pack.save_size)
    end
    local main = pack.copies[1]
    local base = player:sub(main + 1, main + pack.length)
    -- Every region in file order: resident copies, checkpoint sections; the gaps are the player's.
    local regions = {}
    for c, at in ipairs(pack.copies) do regions[#regions + 1] = {at, at + pack.length, copy = c} end
    for _, s in ipairs(pack.sections) do regions[#regions + 1] = {s[1], s[2], section = true} end
    table.sort(regions, function(x, y) return x[1] < y[1] end)
    local out, pos, chunk = {}, 0, 1
    local function zeros(n) if n > 0 then out[#out + 1] = string.rep("\0", n) end end
    for _, r in ipairs(regions) do
        if r[1] < pos then return nil, "pack regions overlap" end
        if r[1] > pos then out[#out + 1] = player:sub(pos + 1, r[1]) end
        if r.copy then
            out[#out + 1] = resident(base, pack, r.copy)
        else
            local at = r[1]
            while pack.chunks[chunk] and pack.chunks[chunk][1] < r[2] do
                local c = pack.chunks[chunk]
                zeros(c[1] - at)
                out[#out + 1] = c[2]
                at = c[1] + #c[2]
                chunk = chunk + 1
            end
            zeros(r[2] - at)
        end
        pos = r[2]
    end
    if pos < #player then out[#out + 1] = player:sub(pos + 1) end
    local result = table.concat(out)
    if #result ~= #player then return nil, "built " .. #result .. " bytes" end
    return result
end

-- The save's own write time (FDateTime ticks, file +0x3DC0), to find the player's newest save without a directory
-- listing (dir costs about 5 s from the game).
M.SAVED_TIME = 0x3DC0
function M.saved_time(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local ok = f:seek("set", M.SAVED_TIME)
    local raw = ok and f:read(8)
    f:close()
    if not raw or #raw ~= 8 then return nil end
    return (string.unpack("<i8", raw))
end

-- A graft stamped with the time it was written (os.time(), UTC seconds), so it is the newest save: the Load list's top
-- row and what Continue loads (FFVII-Modding save_checkout.py does the same). The return puts the slot back whole.
M.TICKS_AT_UNIX_EPOCH = 621355968000000000
function M.restamp(data, unix_seconds)
    local ticks = M.TICKS_AT_UNIX_EPOCH + math.floor(unix_seconds) * 10000000
    return data:sub(1, M.SAVED_TIME) .. string.pack("<i8", ticks) .. data:sub(M.SAVED_TIME + 9)
end

-- The newest of the given save files (names in dir). Returns name, ticks.
function M.newest(dir, names)
    local best, best_t = nil, nil
    for _, name in ipairs(names) do
        if name:match("^ff7rebirth%d%d%d%.sav$") then
            local t = M.saved_time(dir .. "\\" .. name)
            if t and (not best_t or t > best_t) then best, best_t = name, t end
        end
    end
    return best, best_t
end

return M
