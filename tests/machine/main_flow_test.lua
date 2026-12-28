-- main.lua itself, from Begin to the player's own game again, with the game and the files faked: what is called, in what order.
local real = {time = os.time, clock = os.clock, print = print, path = package.path}
local MAIN = package.searchpath("main", package.path)

-- One run of the mod. opts: field_load ("ok" or why not), begin (ok, text), returned (ok), load ("restarted"/"failed").
local function start(opts)
    opts = opts or {}
    local t = {now = 1000, calls = {}, loops = {}, log = {}, black = false, job = nil, pawn = true, x = 0, step = 3080, notices = {}}
    local function call(name) t.calls[#t.calls + 1] = name end
    for _, m in ipairs({"main", "relive_menu", "relive_window", "rematch_game", "rematch_run", "title_watch", "party_watch", "texts", "memories"}) do package.loaded[m] = nil end
    os.time = function() return math.floor(t.now) end
    os.clock = function() return t.now end
    print = function(line) t.log[#t.log + 1] = line end
    LoopAsync = function(ms, f) t.loops[#t.loops + 1] = {ms = ms, f = f, due = t.now} end
    RegisterKeyBind = function() end
    Key = {ESCAPE = 1, BACKSPACE = 2, E = 3}
    NotifyOnNewObject = function(class, f) t[class:match("End%a+Menu$")] = f end
    StaticFindObject = function() return nil end
    FindFirstOf = function() return nil end
    FName = function(n) return n end
    Native = {FieldLoadProbe = function() return "" end}
    Saves = {
        State = function() return t.state or "" end,
        Begin = function(documents, checkpoint) assert(documents == "D:/Docs/"); call("backup " .. checkpoint); t.job = {at = t.now + 9, kind = "begin"} end,
        Return = function() call("files back"); t.job = {at = t.now + 8, kind = "return"} end,
        Result = function(wait)
            assert(t.job, "no job")
            if wait then t.now = math.max(t.now, t.job.at) end
            if t.now < t.job.at then return nil end
            local kind = t.job.kind
            t.job = nil
            if kind == "begin" then return opts.begin ~= false, opts.begin == false and "disk full" or "4 files backed up", 13 end
            return opts.returned ~= false, opts.returned == false and "in use" or "restored", 13
        end,
        Renew = function() call("renew"); return true, "rebuilt" end,
    }
    package.loaded.memories = {{id = "M1", step = 5000, checkpoint = "cp1"}}
    package.loaded.texts = {setup = function() end, t = function(k) return k end, boss = function() return "Boss" end}
    package.loaded.relive_menu = {new = function(deps)
        t.deps = deps
        local m = {}
        function m:busy() return false end
        function m:is_open() return false end
        function m:tick() end
        function m:open() end
        function m:show_notice(text, options, choose) t.notices[#t.notices + 1] = text; t.choose = choose; call("notice " .. text) end
        return m
    end}
    package.loaded.relive_window = {is_flag = function() return t.hard end, system_keys_down = function() return {} end,
        paused = function() return false end}
    package.loaded.rematch_game = {
        sound = {}, sound_settle = function() end,
        holding = false,
        hold = function(on) call(on and "hold" or "let go"); package.loaded.rematch_game.holding = on; return true end,
        cover = function(on) if on ~= t.black then call(on and "black" or "uncover") end t.black = on; return true end,
        action_status = function() return opts.action or "ok" end, difficulty_status = function() return "ok" end,
        field_load_status = function() return opts.field_load or "ok" end, documents = function() return "D:/Docs/" end,
        field_load = function(slot) assert(package.loaded.rematch_game.holding, "loading with the main menu able to open"); call("load " .. slot); t.loading = {slot = slot, at = t.now + 3}; return true end,
        field_load_tick = function()
            if t.now < t.loading.at then return "loading" end
            if opts.load == "failed" then return "failed", "refused" end
            t.world_at = t.now + (opts.world or 0)
            t.gone = t.now + 2 -- between two worlds there is no party
            t.x, t.step = t.x + 100000, t.loading.slot == 0 and (opts.step or 5000) or 3080
            return "restarted"
        end,
        run_action = function(name) call("action " .. name); return true end,
        clear_difficulty = function() call("difficulty back"); return true, "" end,
        in_battle = function() return false end, party_class = function() return true end,
        pawn = function() return t.pawn and t.now >= (t.gone or 0) end, pawn_why = function() return "" end,
        location = function() return t.pawn and {x = t.x, y = 0, z = 0} or nil end, step = function() return t.step end,
        world_up = function() return t.now >= (t.world_at or 0) end,
        streaming = function() return nil end, press_title_splash = function() call("splash pressed"); return true end,
    }
    package.loaded.rematch_run = {WORLD_MAX = 120,
        frame_meter = function() return {sample = function() end} end, stream_watch = function() return {last = "", settled = function() return true end} end,
        new = function(plan, _, deps)
            assert(plan.difficulty == "Hard" and plan.phase == 2 and plan.memory == "M1", "the menu's choice is the plan")
            call("run")
            local run = {state = "after", offered = false, frames = deps.frames}
            function run:tick() if self.covered then self.covered = false; package.loaded.rematch_game.cover(false) end end
            function run:offer_due() local due = not self.offered; self.offered = true; return due end
            function run:stop_frames() end
            function run:wants_frames() return true end
            return run
        end,
    }
    assert(loadfile(MAIN))()
    function t.go(seconds)
        local till = t.now + seconds
        while t.now < till do
            t.now = t.now + 0.05
            for _, l in ipairs(t.loops) do if t.now >= l.due then l.due = t.now + l.ms / 1000; l.f() end end
        end
    end
    function t.expect(what, ...)
        local want, got = table.concat({...}, ", "), table.concat(t.calls, ", ")
        t.calls = {}
        for _, line in ipairs(t.log) do assert(not line:find(" error", 1, true), what .. ": " .. line) end
        assert(got == want, what .. ":\n  got  " .. got .. "\n  want " .. want)
    end
    function t.widget(class) local w = {shown = true}; function w:IsValid() return true end; function w:IsVisible() return self.shown end
        function w:GetFName() return {ToString = function() return class end} end; function w:OnLoadLatest() call("Continue") end; t[class](w); return w end
    t.go(25)
    t.calls = {}
    return t
end
local CHOICE = {memory = "M1", phase = 2, difficulty = "Hard"}
local ok, err = pcall(function()
    -- In by the field load, a second try, and back. Nothing is loaded before the files are ready, and the game is held until the world restarts.
    local t = start()
    t.deps.on_start(CHOICE); t.go(5)
    t.expect("Begin, while the files are copied", "black", "hold", "backup cp1")
    t.go(25)
    t.expect("into the memory", "load 0", "let go", "run", "uncover", "notice AFTER_FIGHT")
    t.choose(0); t.go(25)
    t.expect("Fight again", "black", "hold", "renew", "load 0", "let go", "run", "uncover", "notice AFTER_FIGHT")
    t.choose(1); t.go(5)
    t.expect("Return, while the files go back", "black", "hold", "difficulty back", "files back")
    t.go(20)
    t.expect("the player's own game", "load 13", "let go", "uncover")

    -- The black stays while the game still sets the world up, past the usual 45 s, but not for ever.
    t = start{world = 60}
    t.deps.on_start(CHOICE); t.go(30); t.choose(1); t.go(15); t.calls = {}
    t.go(45); t.expect("the world isn't up yet")
    t.go(15); t.expect("the world is up", "uncover")
    t = start{world = 1000}
    t.deps.on_start(CHOICE); t.go(30); t.choose(1); t.go(100); t.calls = {}
    t.go(40); t.expect("a world that never says so", "uncover")

    t = start{begin = false}
    t.deps.on_start(CHOICE); t.go(20)
    t.expect("the backup fails", "black", "hold", "backup cp1", "uncover", "notice START_FAILED", "let go")
    assert(not package.loaded.rematch_game.holding and not t.black)

    t = start{action = "not found"}
    t.deps.on_start(CHOICE); t.go(20)
    t.expect("a game we don't know", "black", "hold", "uncover", "notice NATIVE_MISSING", "let go")

    t = start{step = 4000}
    t.deps.on_start(CHOICE); t.go(30)
    t.expect("another save was loaded", "black", "hold", "backup cp1", "load 0", "let go", "uncover", "difficulty back", "files back")

    t = start()
    t.deps.on_start(CHOICE); t.go(30); t.calls = {}
    t.choose(1); t.go(1)
    local result = Saves.Result
    Saves.Result = function(...) local a, _, c = result(...); if a == nil then return nil end return false, "in use", c end
    t.go(20)
    t.expect("the files can't go back", "black", "hold", "difficulty back", "files back", "uncover", "notice LEAVE_FAILED", "let go")

    -- By the title screen
    t = start{field_load = "not found"}
    t.deps.on_start(CHOICE); t.go(15)
    t.expect("Begin by the title", "black", "hold", "backup cp1", "let go", "action actCmn_JumpToTitlB", "uncover")
    t.pawn = false
    local splash = t.widget("EndTitleMenu"); t.go(2)
    splash.shown = false
    local title = t.widget("EndStartMenu"); t.go(6)
    t.expect("at the title", "splash pressed", "renew", "Continue")
    title.shown, t.pawn, t.step = false, true, 5000; t.go(8)
    t.expect("the memory from the title", "run", "notice AFTER_FIGHT")
    t.choose(1); t.go(1); t.pawn = false; splash.shown = true; t.go(12)
    t.expect("back by the title: the files before the splash", "action actCmn_JumpToTitlB", "difficulty back", "files back", "splash pressed")
    splash.shown, title.shown = false, true; t.go(6)
    t.expect("the player's own save", "Continue")

    -- The menu's questions
    t = start()
    assert(#t.deps.difficulties() == 3); t.hard = true; assert(t.deps.difficulties()[4] == "Hard")
    assert(t.deps.allows()); t.state = "pending"; assert(not t.deps.allows(), "no rematch while a return is due")
end)
os.time, os.clock, print, package.path = real.time, real.clock, real.print, real.path
for _, m in ipairs({"relive_menu", "relive_window", "rematch_game", "rematch_run", "title_watch", "party_watch", "texts", "memories"}) do package.loaded[m] = nil end
if not ok then error(err, 0) end
