-- game_thread_gate.lua: no ExecuteInGameThread before the ClientRestart hook fires, the first one from the hook, and
-- the timed fallback when the hook can't be registered. Fakes UE4SS's RegisterHook and ExecuteInGameThread.
local saved = { RegisterHook = RegisterHook, ExecuteInGameThread = ExecuteInGameThread, time = os.time }

local function fresh(hook_fails)
    package.loaded["game_thread_gate"] = nil
    local fake = { calls = 0, hooks = {}, clock = 1000 }
    RegisterHook = function(name, pre, post)
        if hook_fails then error("no such function") end
        fake.hooks[name] = post
        return 1, 2
    end
    ExecuteInGameThread = function(fn)
        assert(type(fn) == "function")
        fake.calls = fake.calls + 1
        fn() -- as if the game thread ran it at once
    end
    os.time = function() return fake.clock end
    return require("game_thread_gate"), fake
end

-- Hooked: nothing queued until ClientRestart, then the first call comes from the hook.
local gate, fake = fresh(false)
local lines = {}
assert(gate.start(function(l) lines[#lines + 1] = l end) == true)
assert(fake.calls == 0, "start must not queue a game-thread call")
assert(gate.run(function() end) == false and fake.calls == 0, "run before the hook must queue nothing")
fake.clock = fake.clock + 3600
assert(gate.is_ready() == false, "with the hook in place, no fallback")
local post = fake.hooks["/Script/Engine.PlayerController:ClientRestart"]
assert(type(post) == "function", "ClientRestart post-hook registered")
post()
assert(gate.ready and gate.how == "ClientRestart" and fake.calls == 1, "first call made from the hook")
post()
assert(fake.calls == 1, "a later ClientRestart queues nothing")
assert(gate.run(function() end) == true and fake.calls == 2)
assert(#lines == 1 and lines[1]:find("ClientRestart"), "one log line")

-- Hook unavailable: waits FALLBACK_S from its first check.
gate, fake = fresh(true)
assert(gate.start() == false)
assert(gate.run(function() end) == false and fake.calls == 0)
fake.clock = fake.clock + gate.FALLBACK_S - 1
assert(gate.run(function() end) == false and fake.calls == 0, "not before the fallback time")
fake.clock = fake.clock + 1
assert(gate.run(function() end) == true and gate.how == "fallback" and fake.calls == 2, "gate's own call, then the run")

-- The optional first function runs inside the first call, once.
gate, fake = fresh(false)
local firsts = 0
gate.start(nil, function() firsts = firsts + 1 end)
fake.hooks["/Script/Engine.PlayerController:ClientRestart"]()
fake.hooks["/Script/Engine.PlayerController:ClientRestart"]()
gate.run(function() end)
assert(firsts == 1 and fake.calls == 2, "first() once, in the gate's own call")

-- A scheduler that replaces the global after start(): the gate's own call still goes to UE4SS's, run() to the global.
gate, fake = fresh(false)
gate.start()
local queued = 0
ExecuteInGameThread = function() queued = queued + 1 end
fake.hooks["/Script/Engine.PlayerController:ClientRestart"]()
assert(fake.calls == 1 and queued == 0, "first call through the real ExecuteInGameThread")
gate.run(function() end)
assert(fake.calls == 1 and queued == 1, "later calls through the replacement")

-- Not started: never ready.
gate, fake = fresh(false)
fake.clock = fake.clock + 3600
assert(gate.run(function() end) == false and fake.calls == 0)

RegisterHook, ExecuteInGameThread, os.time = saved.RegisterHook, saved.ExecuteInGameThread, saved.time
package.loaded["game_thread_gate"] = nil
print("game_thread_gate_test: ok")
