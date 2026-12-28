-- The game's sound categories after our loading screen (pure; rematch_game gives the call, main.lua the log).
--
-- UEndMenuAPI.ShowLoadingScreen raised from Lua leaves the voice category silent until the game restarts: Chapter
-- Select Plus measured -120 dB over a scene's lines while music played, and -11 dB right after
-- SQEXSEADStatics.ResetAllCategoryTemporarySettings(0.5) (Story Steps core 1cf7c76, d60db71, 2026-12-04/05). A Boss
-- Rematch player reported voice lines missing at random (Nexus, 1.0.1, 2026-12-06). So, as the core does: once our
-- loading screen has gone up, the next time our cover ends (Begin's lift, Fight again's, Return's field back, or the
-- title way) the categories are reset once. A cover that never raised the loading screen resets nothing, so a scene's
-- own mix is left alone.
local M = {}

M.FADE = 0.5

-- deps: reset(fade) -> ok, err; log(...) optional (or set s.log later).
function M.new(deps)
    local s = {owed = false, resets = 0, failures = 0, raises = 0}

    -- Our loading screen went up.
    function s:raised()
        self.owed = true
        self.raises = self.raises + 1
    end

    -- Our cover has ended (why: for the log). Resets once if a loading screen of ours went up since the last reset.
    -- Returns true when a reset was made, false when it failed, nil when none was owed.
    function s:ended(why)
        if not self.owed then return nil end
        self.owed = false
        local ok, err = deps.reset(M.FADE)
        if ok then self.resets = self.resets + 1 else self.failures = self.failures + 1 end
        local log = self.log or deps.log
        if log then
            log("sound categories reset", tostring(why), ok and "true" or ("failed " .. tostring(err)),
                self.resets .. " of " .. self.raises .. " raises")
        end
        return ok and true or false
    end

    return s
end

return M
