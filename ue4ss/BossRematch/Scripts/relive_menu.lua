-- Relive Memories: the menu at Chadley's machine, in the game's own choice window (keyboard and pad as the game has
-- them: cursor keys or D-pad to move, Enter or A to choose; Esc, Backspace or B to go back). The screens and choices
-- are relive_model.lua's; this module shows them, reads the window's result and the back keys, and hands a finished
-- choice to deps.on_start. Same pattern as Simulator Upgrade's settings menu (ui_menu.lua).
--
-- deps: game (relive_window, or a fake in tests), memories (list for relive_model), difficulties() -> names (the core's
-- Hard rule), allows() -> ok, why (the core's handshake: no rematch while a return is pending), on_start(choice),
-- log(...). tick(now) runs on the game thread, now in seconds.
local model_module = require("relive_model")
local texts = require("texts")

local M = {}
M.__index = M

-- A back key acts this long (s) after it went down; presses meanwhile are the same press (a held key repeats).
M.BACK_DELAY = 0.25
-- After a back key the menu leaves this long (s) with no window of its own: Esc can still reach the game, which may
-- open its own menu once our window has gone; that is closed in the gap (seen in a fight, Simulator Upgrade
-- 2026-11-21; in the field at Chadley's machine still to see).
M.BACK_GAP = 0.5
-- The gap is stretched, up to this long (s), while the game's menu is still open in it.
M.BACK_GAP_MAX = 1.5
-- In the field, Esc opens the game's Main Menu (IsPauseMenuClosed reports it). Hidden in the gap while our window
-- comes back, it stays shut; but when Esc closed the whole menu, it came up again once we unpaused (seen at Chadley's
-- machine, 2026-11-25). So after a back key closes the menu, the game stays paused this long (s) more and is watched
-- for this long (s) after unpausing; a game menu that shows meanwhile takes over (hiding it leaves it drawn).
M.CLOSE_HOLD = 0.75
M.CLOSE_WATCH = 0.75
M.PAD_BACK = {"Gamepad_FaceButton_Right"}

function M.new(deps)
    return setmetatable({
        game = deps.game, memories = deps.memories or {}, difficulties = deps.difficulties,
        allows = deps.allows or function() return true end, on_start = deps.on_start or function() end,
        log = deps.log or function() end, screen = nil, window = nil, paused_by_us = false, notice = false,
    }, M)
end

function M:is_open() return self.screen ~= nil end
-- Open, or still finishing a back-key close (the main loop keeps ticking the menu meanwhile).
function M:busy() return self.screen ~= nil or self.closing ~= nil end

-- The game's own menu, opened by the same key: hidden whenever it shows. Logged once per back key. Returns true
-- while it is still open after the hide (it may be still opening).
function M:close_game_menu(when)
    if not self.game.pause_menu_open() then return false end
    self.game.hide_pause_menu()
    if not self.pause_closed then self.pause_closed = true; self.log("pause menu", "closed " .. when) end
    return self.game.pause_menu_open()
end

function M:show_window(body, options, screen)
    local window, err = self.game.show(body, options)
    if not window then self.log("window", screen, "not shown", tostring(err)); self:close("no window"); return false end
    self.screen, self.window = screen, window
    self.log("window", screen, #options .. " rows", table.concat(options, " | "))
    return true
end

function M:show()
    local w = self.model:window()
    return self:show_window(w.body, w.options, w.screen)
end

function M:open()
    if self.screen then return end
    if self.closing then self:finish_closing() end
    self.pad_back_was = nil
    if not self.game.paused() then self.paused_by_us = self.game.pause(true) end
    local ok, why = self.allows()
    if not ok then
        self.notice = true
        local body = why == "return_pending" and texts.t("RETURN_PENDING") or texts.t("CORE_REFUSED", {why = tostring(why)})
        self.log("open", "refused", tostring(why))
        self.notice_body, self.notice_options = texts.t("MENU_TITLE") .. "\n" .. body, {texts.t("CLOSE")}
        return self:show_window(self.notice_body, self.notice_options, "notice")
    end
    local offered = self.difficulties and self.difficulties() or {"Easy", "Normal", "Dynamic"}
    self.model = model_module.new(self.memories, {difficulties = offered, current = self.game.difficulty()})
    self.notice = false
    self.log("open", #self.memories .. " memories", "difficulties " .. table.concat(offered, ","))
    return self:show()
end

-- A one-off window outside the screens (the rematch's Ready, or why it couldn't start): on_choice(index or nil).
function M:show_notice(body, options, on_choice)
    if self.screen then return false end
    if self.closing then self:finish_closing() end
    self.pad_back_was = nil
    if not self.game.paused() then self.paused_by_us = self.game.pause(true) end
    self.notice, self.notice_cb = true, on_choice
    self.notice_body, self.notice_options = texts.t("MENU_TITLE") .. "\n" .. body, options
    return self:show_window(self.notice_body, self.notice_options, "notice")
end

function M:close(why)
    if self.window and not self.game.closed(self.window) then self.game.hide(self.window) end
    self.screen, self.window = nil, nil
    if why == "game menu" then
        -- The game's Main Menu is open and holds the pause now: unpausing under it leaves it drawn over the running
        -- field (2026-11-26). Watch it instead, and unpause only if the game is still paused once it has closed.
        if self.paused_by_us then self.closing = {handed = true} end
        self.paused_by_us = false
    elseif why == "back key" and self.paused_by_us and self.now then
        -- Still paused for CLOSE_HOLD, so the Main Menu the key asked for can't come up behind us (see CLOSE_HOLD).
        self.closing = {unpause_at = self.now + M.CLOSE_HOLD, watch_until = self.now + M.CLOSE_HOLD + M.CLOSE_WATCH}
    elseif self.paused_by_us then
        self.game.pause(false); self.paused_by_us = false
    end
    self.log("close", tostring(why))
end

function M:finish_closing()
    if self.paused_by_us then self.game.pause(false); self.paused_by_us = false end
    if self.closing and self.closing.handed and not self.game.pause_menu_open() and self.game.paused() then
        self.game.pause(false)
    end
    self.closing = nil
end

function M:tick_closing(now)
    if self.closing.handed then
        if self.game.pause_menu_open() then return true end
        if self.game.paused() then self.game.pause(false); self.log("unpaused", "after the game's menu closed") end
        self.closing = nil
        return false
    end
    if self.game.pause_menu_open() then
        -- The game's menu came up late: it takes over, as above (hiding it leaves it drawn).
        self.log("back", "handed to the game's menu: it opened after ours closed")
        if self.paused_by_us then
            self.closing, self.paused_by_us = {handed = true}, false
            return true
        end
        self.closing = nil
        return false
    end
    if self.paused_by_us and now >= self.closing.unpause_at then
        self.game.pause(false); self.paused_by_us = false
        self.log("unpaused", "after the back key")
    end
    if now >= self.closing.watch_until then self.closing = nil end
    return self.closing ~= nil
end

function M:back() if self.screen and not self.backed then self.backed = self.now or 0 end end

function M:on_closed(choice)
    self.log("chosen", tostring(self.screen), tostring(choice))
    -- Esc in the field also opens the game's Main Menu. It stays shut when one of our windows shows again after the
    -- gap (seen on every inner screen), but closing the whole menu let it open, and nothing in Lua closes it
    -- (HidePauseMenu, HideFieldMenu, a window over it: 2026-11-25/26; its class EndMainMenu reflects no functions).
    -- Showing our screen again over it left it behind once ours closed. So when the key closes the whole menu and the
    -- game's menu is open, the game's menu takes over, as if Esc had been pressed in the field.
    if choice == nil and self.closing_why == "back key" and self:back_would_close() and self.game.pause_menu_open() then
        self.log("back", "handed to the game's menu: the key also opened it")
        self.closing_why = "game menu"
    end
    if self.notice then
        local cb = self.notice_cb
        self.notice_cb = nil
        self:close(self.closing_why or "notice")
        if cb then cb(choice) end
        return
    end
    local r = self.model:choose(choice)
    if r.kind == "show" then return self:show() end
    if r.kind == "start" then
        self:close("start")
        self.log("start", r.memory, "phase " .. r.phase, r.difficulty)
        return self.on_start(r)
    end
    return self:close(self.closing_why or "cancel")
end

-- Whether a back on the screen shown now would close the whole menu (a notice, or the first screen).
function M:back_would_close()
    if self.notice then return true end
    return self.model ~= nil and self.model.would_close_on_back ~= nil and self.model:would_close_on_back()
end

function M:watch_pad_back()
    local down = next(self.game.system_keys_down(M.PAD_BACK)) ~= nil
    if down and self.pad_back_was == false then self:back() end
    self.pad_back_was = down
end

function M:tick(now)
    self.now = now
    if not self.screen then
        if self.closing then return self:tick_closing(now) end
        return false
    end
    if self.gap_until then
        -- On an inner screen the game's menu is hidden in the gap and stays shut once our screen shows again. On the
        -- first screen (the back closes everything) it is left alone and takes over: hiding it there only marks it
        -- closed, so it stayed drawn over the running field once we unpaused (2026-11-26, 07:08Z).
        local first = self:back_would_close()
        local open
        if first then open = self.game.pause_menu_open() else open = self:close_game_menu("after the back key") end
        if not (first and open) then
            if now < self.gap_until then return true end
            -- Still opening (the hide didn't take yet): wait a little more before going back or closing.
            if open and now < self.gap_started + M.BACK_GAP_MAX then return true end
        end
        self.gap_until = nil
        self.closing_why = "back key"
        self:on_closed(nil)
        self.closing_why = nil
        if self.screen and self.paused_by_us and not self.game.paused() then self.game.pause(true) end
        return self.screen ~= nil
    end
    if self.game.closed(self.window) then
        self.backed = nil
        self:on_closed(self.game.selected(self.window))
        return self.screen ~= nil
    end
    self:watch_pad_back()
    if self.backed and now - self.backed >= M.BACK_DELAY then
        self.backed, self.gap_until, self.gap_started, self.pause_closed = nil, now + M.BACK_GAP, now, false
        self.game.hide(self.window)
        self.log("back", "key")
    end
    return true
end

return M
