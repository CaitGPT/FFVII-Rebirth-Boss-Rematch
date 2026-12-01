-- Boss Rematch: getting a rematch ready (DESIGN.md, "The plan" and "The return"). In order, and nothing of the
-- player's is written until the backup is checked:
--   1. the memory's checkpoint pack (checkpoints\<id>.bin beside the scripts, made by tools/graft_pack.py);
--   2. the save folder (save_dir.lua) and the player's newest save, the one a return loads;
--   3. the graft: the player's save with the checkpoint's story (graft_build.lua), stamped newest;
--   4. the return ticket: every save file backed up and read back, then the ticket and the marker (return_ticket.lua);
--   5. the graft into the autosave slot (ff7rebirth000.sav), read back;
--   6. the plan (rematch.txt in the return folder): which memory, phase and difficulty, for after the load.
-- A failure after step 4 puts every file back at once. Loading the graft is the caller's next step.
--
-- deps: mod_dir, marker_dir, save_dir_deps (save_dir.lua's), now() -> UTC seconds, log(...). Pure Lua io/os.
local graft_build = require("graft_build")
local save_dir = require("save_dir")
local ticket = require("return_ticket")

local M = {}

M.AUTOSAVE = "ff7rebirth000.sav"
M.PLAN = "rematch.txt"
M.RETURN_FOLDER = "BossRematch-return"

local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local data = f:read("a")
    f:close()
    return data
end

-- The return folder sits beside the store folders (EOS, Steam), not in the save folder, so platform cloud sync
-- doesn't pick up the copies: ...\FINAL FANTASY VII REBIRTH\BossRematch-return.
function M.return_dir(dir)
    local game = dir:match("^(.*)\\[^\\]+\\[^\\]+$")
    return game and (game .. "\\" .. M.RETURN_FOLDER) or nil
end

local function plan_text(choice, slot)
    return table.concat({
        "memory=" .. tostring(choice.memory), "phase=" .. tostring(choice.phase or 1),
        "difficulty=" .. tostring(choice.difficulty), "return_slot=" .. tostring(slot), "",
    }, "\n")
end

function M.read_plan(return_dir)
    local text = read(return_dir .. "\\" .. M.PLAN)
    if not text then return nil end
    local plan = {}
    for key, value in text:gmatch("([%w_]+)=([^\r\n]*)") do plan[key] = value end
    plan.phase = tonumber(plan.phase)
    plan.return_slot = tonumber(plan.return_slot)
    return plan
end

-- choice: {memory = "Chapt_0002_180", phase = 1..n, difficulty = "Hard"}; memory: the memories.lua row.
-- Returns true and {save_dir, return_dir, player = "ff7rebirth013.sav", ...}, or false and why.
function M.prepare(choice, memory, deps)
    local log = deps.log or function() end
    if not memory or not memory.checkpoint then return false, "no checkpoint for " .. tostring(choice.memory) end
    local pack, why = graft_build.parse(read(deps.mod_dir .. "checkpoints\\" .. memory.checkpoint .. ".bin"))
    if not pack then return false, "checkpoint pack: " .. tostring(why) end
    local dir, how = save_dir.find(deps.save_dir_deps, deps.mod_dir)
    if not dir then return false, how end
    local return_dir = M.return_dir(dir)
    if not return_dir then return false, "no return folder for " .. dir end
    os.execute('mkdir "' .. return_dir .. '" >nul 2>nul')
    local names = ticket.save_files(dir)
    local player_name = graft_build.newest(dir, names)
    if not player_name then return false, "no save in " .. dir end
    local player = read(dir .. "\\" .. player_name)
    if not player then return false, "read " .. player_name end
    local graft, gwhy = graft_build.build(player, pack)
    if not graft then return false, "graft: " .. tostring(gwhy) end
    graft = graft_build.restamp(graft, deps.now())
    log("start", "graft built from " .. player_name, how)
    local slot = tonumber(player_name:match("(%d%d%d)"))
    local ok, n = ticket.open(dir, return_dir, deps.marker_dir, {note = "rematch " .. choice.memory, return_slot = slot})
    if not ok then return false, "backup: " .. tostring(n) end
    log("start", "backed up " .. tostring(n) .. " files")
    local function undo(reason)
        local rok, rresult = ticket.restore(return_dir, deps.marker_dir, true)
        log("start", "undone", reason, tostring(rok), type(rresult) == "table" and rresult.restored or tostring(rresult))
        return false, reason
    end
    local wok, werr = ticket.write_checked(dir .. "\\" .. M.AUTOSAVE, graft)
    if not wok then return undo("write graft: " .. tostring(werr)) end
    local pok, perr = ticket.write_checked(return_dir .. "\\" .. M.PLAN, plan_text(choice, slot))
    if not pok then return undo("write plan: " .. tostring(perr)) end
    return true, {save_dir = dir, return_dir = return_dir, player = player_name, return_slot = slot, files = n,
        graft_time = graft_build.saved_time(dir .. "\\" .. M.AUTOSAVE)}
end

-- At the title, before Continue. The machine's jump to the title (actCmn_JumpToTitlB) autosaves into the autosave
-- slot a few seconds after the press, over the graft (2026-11-26). That autosave is no use: loading it, or a graft built
-- from it, goes straight back to the title. So the graft is built again from the player's save as backed up at Begin
-- and written over it, stamped newer; the backups stay as they are, and the return puts the player's files back.
-- ready: prepare()'s result; memory: the memories.lua row. Returns true and "unchanged" or "rebuilt", or false and why
-- (the caller then puts every file back).
function M.at_title(ready, memory, deps)
    local log = deps.log or function() end
    local path = ready.save_dir .. "\\" .. M.AUTOSAVE
    local now_time = graft_build.saved_time(path)
    if now_time ~= nil and now_time == ready.graft_time then return true, "unchanged" end
    local player = read(ready.return_dir .. "\\" .. ready.player)
    if not player then return false, "read the backup of " .. tostring(ready.player) end
    local pack, why = graft_build.parse(read(deps.mod_dir .. "checkpoints\\" .. memory.checkpoint .. ".bin"))
    if not pack then return false, "checkpoint pack: " .. tostring(why) end
    local graft, gwhy = graft_build.build(player, pack)
    if not graft then return false, "graft: " .. tostring(gwhy) end
    -- Newer than the autosave whatever clock its stamp used.
    local after = now_time and math.floor((now_time - graft_build.TICKS_AT_UNIX_EPOCH) / 10000000) + 1 or 0
    graft = graft_build.restamp(graft, math.max(deps.now(), after))
    local ok, err = ticket.write_checked(path, graft)
    if not ok then return false, "write graft: " .. tostring(err) end
    ready.graft_time = graft_build.saved_time(path)
    log("start", "the jump's autosave replaced the graft; graft built again from the backup of " .. ready.player)
    return true, "rebuilt"
end

return M
