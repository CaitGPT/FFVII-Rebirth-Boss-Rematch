-- party_watch: during a rematch, log each change of the party check (rematch_game.pawn) with the pawn's class, so a
-- game turn shows what the player's pawn is in scenes and fights. Stall A/B (2026-12-06): with the title lookup gated
-- on that check, the lookups went on through the memory, so the check read false there much of the time; no class was
-- logged to say why.
--
-- deps: read() -> party (bool), why (the class name, "no pawn" or "no engine"); log(...).
-- watch:tick(stage) once per main.lua tick while a rematch runs; watch:reset() when it ends.
local M = {}
M.__index = M
M.CAP = 60 -- changes logged per rematch; one line says when the rest are not

function M.new(deps)
    return setmetatable({read = deps.read, log = deps.log, last = nil, changes = 0, capped = false}, M)
end

function M:tick(stage, clock)
    local party, why = self.read()
    party = party == true
    if party == self.last then return end
    self.last = party
    self.changes = self.changes + 1
    if self.changes > M.CAP then
        if not self.capped then
            self.capped = true
            self.log("rematch", "party check", "more changes not logged", "after " .. M.CAP)
        end
        return
    end
    self.log("rematch", "party check", tostring(party), tostring(why or ""), tostring(stage or ""),
        clock and string.format("t=%.2f", clock) or "")
end

function M:reset()
    self.last, self.changes, self.capped = nil, 0, false
end

return M
