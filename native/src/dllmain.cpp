// Boss Rematch Native: an in-memory difficulty override for Boss Rematch's Lua side.
//
// A UE4SS C++ mod, built for UE4SS 3.0.1. Every difficulty check in the game calls GetDifficulty(bool ignoreOverride),
// found here by name through the address map library on any build of the game (sites.hpp). It reads G = *global;
// G+0xBC9/+0xBCA is a TOptional<EDifficulty> (value, then is-set flag) that the game's own Colosseum/VR code sets and
// resets. Setting it makes the game play that difficulty without touching the player's Options value or any file;
// clearing the flag brings the player's difficulty back. Proven in the game 2026-11-25 by writing the bytes from outside.
//
// The writes are plain byte stores, value first and then the flag, as the game's own setter does. The functions run on
// whichever thread calls them; call them from the game thread (a hook callback or ExecuteInGameThread) to match the game.
#include <Windows.h>
#include <Mod/CppUserModBase.hpp>
#include <LuaMadeSimple/LuaMadeSimple.hpp>

#include <cmath>
#include <cstdint>
#include <cstdio>
#include <mutex>
#include <string>

#include "sites.hpp"

namespace BossRematchNative
{
    struct State
    {
        // Each part's code is found once, by name, at UE4SS's init (sites.hpp; reads code only).
        std::once_flag scanned;
        Sites::Difficulty difficulty{};
        bool found{};
        std::string status{"not scanned"};
        // The Action runner.
        std::once_flag action_checked;
        Sites::Action action{};
        bool action_found{};
        std::string action_status{"not checked"};
        // The field load; then one load at a time.
        std::once_flag field_checked;
        Sites::Field field{};
        bool field_found{};
        std::string field_status{"not checked"};
        int field_phase{}; // 0 idle, 2 loading (LoadRequest sent; FieldLoadTick finishes it)
        std::mutex trace_lock;
    };
    State* g_state{};

    // Readable or writable committed memory for the whole range; then the access itself is also guarded.
    bool range_ok(uintptr_t address, size_t size, bool write)
    {
        if (address < 0x10000) return false;
        uintptr_t at = address;
        const uintptr_t end = address + size;
        while (at < end)
        {
            MEMORY_BASIC_INFORMATION info{};
            if (VirtualQuery(reinterpret_cast<const void*>(at), &info, sizeof info) != sizeof info) return false;
            if (info.State != MEM_COMMIT || (info.Protect & (PAGE_GUARD | PAGE_NOACCESS))) return false;
            const DWORD readable = PAGE_READONLY | PAGE_READWRITE | PAGE_WRITECOPY | PAGE_EXECUTE_READ |
                                   PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;
            const DWORD writable = PAGE_READWRITE | PAGE_WRITECOPY | PAGE_EXECUTE_READWRITE | PAGE_EXECUTE_WRITECOPY;
            if (!(info.Protect & (write ? writable : readable))) return false;
            at = reinterpret_cast<uintptr_t>(info.BaseAddress) + info.RegionSize;
        }
        return true;
    }

    // No C++ objects with destructors in the __try functions (MSVC C2712).
    bool guarded_copy(void* out, const void* from, size_t size)
    {
        __try
        {
            std::memcpy(out, from, size);
            return true;
        }
        __except (EXCEPTION_EXECUTE_HANDLER)
        {
            return false;
        }
    }

    bool guarded_store(uintptr_t address, uint8_t value)
    {
        __try
        {
            *reinterpret_cast<volatile uint8_t*>(address) = value;
            return true;
        }
        __except (EXCEPTION_EXECUTE_HANDLER)
        {
            return false;
        }
    }

    template <typename T>
    bool read_mem(uintptr_t address, T& out)
    {
        return range_ok(address, sizeof(T), false) && guarded_copy(&out, reinterpret_cast<const void*>(address), sizeof(T));
    }

    bool write_byte(uintptr_t address, uint8_t value)
    {
        return range_ok(address, 1, true) && guarded_store(address, value);
    }

    std::string hex(uint64_t value)
    {
        char text[24];
        std::snprintf(text, sizeof text, "0x%llX", static_cast<unsigned long long>(value));
        return text;
    }

    // An address in the game's image as an RVA, for the trace.
    std::string rva(uintptr_t address) { return hex(br_addr::rva_of(address)); }

    // The game build, for the trace and BossRematchNativeActionStatus: the two 1.005 copies by name; any other build
    // works the same way.
    std::string build_name()
    {
        const auto b = br_addr::current_build();
        return b == br_addr::Build::Unknown ? "other" : br_addr::build_name(b);
    }

    // One line to native-trace.txt in the mod's folder (dlls\..), opened and closed each time so a crash leaves it.
    // Rare: the build check and each action run.
    void trace(const std::string& line)
    {
        std::lock_guard<std::mutex> hold(g_state->trace_lock);
        HMODULE self{};
        wchar_t path[MAX_PATH]{};
        if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                                reinterpret_cast<LPCWSTR>(&trace), &self) ||
            !GetModuleFileNameW(self, path, MAX_PATH))
            return;
        std::wstring file(path);
        for (int up = 0; up < 2; ++up)
        {
            const auto cut = file.find_last_of(L"\\/");
            if (cut == std::wstring::npos) return;
            file.resize(cut);
        }
        file += L"\\native-trace.txt";
        FILE* out{};
        if (_wfopen_s(&out, file.c_str(), L"ab") || !out) return;
        SYSTEMTIME now{};
        GetSystemTime(&now);
        std::fprintf(out, "%04u-%02u-%02uT%02u:%02u:%02uZ\t%s\n", now.wYear, now.wMonth, now.wDay, now.wHour, now.wMinute,
                     now.wSecond, line.c_str());
        std::fclose(out);
    }

    // The code searches (sites.hpp) under __try, in case reading the image faults: no C++ objects here (MSVC C2712).
    void find_difficulty() { g_state->found = Sites::FindDifficulty(g_state->difficulty, g_state->status); }
    void find_action() { g_state->action_found = Sites::FindAction(g_state->action, g_state->action_status); }
    void find_field() { g_state->field_found = Sites::FindField(g_state->field, g_state->field_status); }
    bool guarded_find(void (*find)())
    {
        __try
        {
            find();
            return true;
        }
        __except (EXCEPTION_EXECUTE_HANDLER)
        {
            return false;
        }
    }

    // The Action runner, found by name and checked (sites.hpp). Code reads only.
    void check_action()
    {
        std::call_once(g_state->action_checked, [] {
            if (!guarded_find(&find_action))
            {
                g_state->action_found = false;
                g_state->action_status = "reading the game's code faulted";
            }
            else if (g_state->action_found)
                g_state->action_status = "ok";
            const auto& a = g_state->action;
            trace("action runner (" + build_name() + "): " + g_state->action_status +
                  (g_state->action_found ? ": RunActionOnLane " + rva(a.runner) + ", RunActionOnLaneName " + rva(a.by_name) +
                                               ", lane table " + rva(a.lane_table) + ", G " + rva(a.g)
                                         : std::string()));
        });
    }

    // The field load, found by name and checked through the pause-menu controller's tick (sites.hpp). Code reads only.
    void check_field()
    {
        std::call_once(g_state->field_checked, [] {
            if (!guarded_find(&find_field))
            {
                g_state->field_found = false;
                g_state->field_status = "reading the game's code faulted";
            }
            else if (g_state->field_found)
                g_state->field_status = "ok";
            const auto& f = g_state->field;
            trace("field load (" + build_name() + "): " + g_state->field_status +
                  (g_state->field_found ? ": tick " + rva(f.tick) + ", IsSaveBusy " + rva(f.busy) + ", G2 " + rva(f.g2) +
                                              ", FlowFlag " + rva(f.flow_flag) + ", FireRestart " + rva(f.fire_restart) +
                                              ", F " + rva(f.f) + ", HidePause " + rva(f.hide_pause) + ", G " + rva(f.g) +
                                              ", S " + rva(f.s) + ", FieldReset " + rva(f.field_reset) + ", LoadRequest " +
                                              rva(f.load_request)
                                        : std::string()));
        });
    }

    // Calls into the game, each guarded (plain functions, no C++ objects, so __try is allowed). *faulted on a fault.
    using VoidFn = void(__fastcall*)();
    using BoolFn = bool(__fastcall*)();
    using PtrFn = void*(__fastcall*)();
    using LoadFn = void(__fastcall*)(void*, bool);
    using FlagFn = void(__fastcall*)(uint8_t, uint8_t);
    using ByteFn = void(__fastcall*)(uint8_t);
    using HideFn = void(__fastcall*)(void*, uint8_t);
    using ObjFn = void(__fastcall*)(void*);
    bool call_bool(uintptr_t fn, bool* faulted)
    {
        __try { *faulted = false; return reinterpret_cast<BoolFn>(fn)(); }
        __except (EXCEPTION_EXECUTE_HANDLER) { *faulted = true; return false; }
    }
    void* call_ptr(uintptr_t fn, bool* faulted)
    {
        __try { *faulted = false; return reinterpret_cast<PtrFn>(fn)(); }
        __except (EXCEPTION_EXECUTE_HANDLER) { *faulted = true; return nullptr; }
    }
    void call_load(uintptr_t fn, void* root, bool* faulted)
    {
        __try { *faulted = false; reinterpret_cast<LoadFn>(fn)(root, false); }
        __except (EXCEPTION_EXECUTE_HANDLER) { *faulted = true; }
    }
    struct RestartCalls
    {
        uintptr_t flow_flag, fire_restart, f, hide_pause, field_reset;
    };
    // The restart, as the game's own tick does it once a load has succeeded (sites.hpp, state 2).
    void call_restart(const RestartCalls* c, void* s, void* ctrl, uintptr_t g_flag, bool* faulted)
    {
        __try
        {
            *faulted = false;
            reinterpret_cast<FlagFn>(c->flow_flag)(6, 1);
            reinterpret_cast<FlagFn>(c->flow_flag)(0xB, 1);
            reinterpret_cast<VoidFn>(c->fire_restart)();
            reinterpret_cast<ByteFn>(c->f)(0);
            if (ctrl) reinterpret_cast<HideFn>(c->hide_pause)(ctrl, 0);
            if (g_flag) *reinterpret_cast<volatile uint8_t*>(g_flag) = 1;
            reinterpret_cast<ObjFn>(c->field_reset)(s);
        }
        __except (EXCEPTION_EXECUTE_HANDLER) { *faulted = true; }
    }

    bool write_u32(uintptr_t address, uint32_t value)
    {
        if (!range_ok(address, 4, true)) return false;
        for (int i = 0; i < 4; ++i)
            if (!guarded_store(address + i, static_cast<uint8_t>(value >> (8 * i)))) return false;
        return true;
    }

    using RunActionOnLane = bool(__fastcall*)(uint64_t action, bool append_fence, uint8_t lane);
    // Plain function (no C++ objects) so __try may guard the call. *faulted says whether the call faulted.
    bool guarded_run(uintptr_t fn, uint64_t action, uint8_t lane, bool* faulted)
    {
        __try
        {
            *faulted = false;
            return reinterpret_cast<RunActionOnLane>(fn)(action, false, lane);
        }
        __except (EXCEPTION_EXECUTE_HANDLER)
        {
            *faulted = true;
            return false;
        }
    }

    // The difficulty getter, found by name and checked (sites.hpp) once, on first need. Code reads only.
    void scan()
    {
        std::call_once(g_state->scanned, [] {
            if (!guarded_find(&find_difficulty))
            {
                g_state->found = false;
                g_state->status = "reading the game's code faulted";
            }
            else if (g_state->found)
                g_state->status = "ok";
            const auto& d = g_state->difficulty;
            trace("difficulty (" + build_name() + "): " + g_state->status +
                  (g_state->found ? ": GetDifficulty " + rva(d.getter) + ", global " + rva(d.global) + ", PlayerHard " +
                                        rva(d.force_hard)
                                  : std::string()));
        });
    }

    // G, or 0 with why when there is none.
    uintptr_t manager(std::string& why)
    {
        scan();
        if (!g_state->found)
        {
            why = g_state->status;
            return 0;
        }
        uintptr_t g{};
        if (!read_mem(g_state->difficulty.global, g))
        {
            why = "the difficulty manager's global was not readable";
            return 0;
        }
        if (!g) why = "the game has no difficulty manager yet";
        return g;
    }

    int fail(const RC::LuaMadeSimple::Lua& lua, const std::string& why)
    {
        lua.set_bool(false);
        lua.set_string(why);
        return 2;
    }

    // BossRematchNativeSetDifficulty(n) -> true, or false, why. n: 0 Easy, 1 Normal, 2 Hard, 3 Dynamic.
    int lua_set(const RC::LuaMadeSimple::Lua& lua)
    {
        if (lua.get_stack_size() < 1 || lua.is_string(1) || !lua.is_number(1))
            return fail(lua, "difficulty must be a number 0..3");
        const double n = lua.get_number(1);
        if (!(n >= 0.0 && n <= 3.0) || std::floor(n) != n) return fail(lua, "difficulty must be 0, 1, 2 or 3");
        std::string why;
        const uintptr_t g = manager(why);
        if (!g) return fail(lua, why);
        if (!write_byte(g + OVERRIDE_VALUE, static_cast<uint8_t>(n))) return fail(lua, "the override value was not writable");
        if (!write_byte(g + OVERRIDE_FLAG, 1)) return fail(lua, "the override flag was not writable");
        lua.set_bool(true);
        return 1;
    }

    // BossRematchNativeClearDifficulty() -> true, or false, why.
    int lua_clear(const RC::LuaMadeSimple::Lua& lua)
    {
        std::string why;
        const uintptr_t g = manager(why);
        if (!g) return fail(lua, why);
        if (!write_byte(g + OVERRIDE_FLAG, 0)) return fail(lua, "the override flag was not writable");
        lua.set_bool(true);
        return 1;
    }

    // BossRematchNativeDifficulty() -> override_set, override_value, config_value (or nil), forced_hard (or nil);
    // nil, why when there is no manager. override_value is the raw byte, meaningful only while override_set.
    int lua_difficulty(const RC::LuaMadeSimple::Lua& lua)
    {
        std::string why;
        const uintptr_t g = manager(why);
        if (!g)
        {
            lua.set_nil();
            lua.set_string(why);
            return 2;
        }
        uint8_t flag{}, value{};
        if (!read_mem(g + OVERRIDE_FLAG, flag) || !read_mem(g + OVERRIDE_VALUE, value))
        {
            lua.set_nil();
            lua.set_string("the override was not readable");
            return 2;
        }
        lua.set_bool(flag != 0);
        lua.set_integer(value);
        uintptr_t holder{}, inner{};
        uint8_t config{};
        if (read_mem(g + OPTIONS_HOLDER, holder) && holder && read_mem(holder + OPTIONS_INNER, inner) && inner &&
            read_mem(inner + OPTIONS_VALUE, config))
            lua.set_integer(config);
        else
            lua.set_nil();
        uint8_t forced{};
        if (read_mem(g_state->difficulty.force_hard, forced))
            lua.set_bool(forced != 0);
        else
            lua.set_nil();
        return 4;
    }

    // BossRematchNativeRunAction(comparison_index, number) -> true, or false, why. Queues the Action row whose FName this
    // is (from Lua: FName(name):GetComparisonIndex(), number 0) on the vending machine's lane, as its press does; the
    // lane runs it on its next update. Call it on the game thread only (the lane's queue has no lock).
    int lua_run_action(const RC::LuaMadeSimple::Lua& lua)
    {
        if (lua.get_stack_size() < 2 || !lua.is_number(1) || !lua.is_number(2))
            return fail(lua, "expected the FName's comparison index and number");
        const double ci = lua.get_number(1), number = lua.get_number(2);
        if (!(ci > 0 && ci < 4294967296.0) || std::floor(ci) != ci || !(number >= 0 && number < 4294967296.0) ||
            std::floor(number) != number)
            return fail(lua, "the FName's comparison index or number is out of range");
        check_action();
        if (!g_state->action_found) return fail(lua, g_state->action_status);
        uintptr_t g{}, registry{};
        if (!read_mem(g_state->action.g, g) || !g) return fail(lua, "the game's action registry is not up yet");
        if (!read_mem(g + Action::RegistryOffset, registry) || !registry)
            return fail(lua, "the game's action lanes are not up yet");
        bool faulted{};
        const bool queued = guarded_run(g_state->action.runner,
                                        Action::raw_name(static_cast<uint32_t>(ci), static_cast<uint32_t>(number)),
                                        Action::VendingLane, &faulted);
        trace("run action " + std::to_string(static_cast<uint32_t>(ci)) + ": " +
              (faulted ? "faulted" : queued ? "queued" : "refused"));
        if (faulted) return fail(lua, "the game's action runner faulted");
        if (!queued) return fail(lua, "the game refused the action (unknown name, or its lane is missing)");
        lua.set_bool(true);
        return 1;
    }

    // The save system's root (*G2), or 0.
    uintptr_t field_root()
    {
        uintptr_t root{};
        if (!read_mem(g_state->field.g2, root)) return 0;
        return root;
    }

    // BossRematchNativeFieldLoadProbe() -> one line of what the field load would read (reads only, plus the two
    // read-only game getters): the build check, the save system and its busy/result bytes, the singleton and its pause
    // controller's state.
    int lua_field_probe(const RC::LuaMadeSimple::Lua& lua)
    {
        check_field();
        std::string line = "status=" + g_state->field_status + " phase=" + std::to_string(g_state->field_phase);
        if (g_state->field_found)
        {
            const uintptr_t root = field_root();
            uintptr_t sys{};
            uint8_t busy{}, result{};
            int32_t pending{};
            line += " root=" + hex(root);
            if (root && read_mem(root + FieldLoad::SysOffset, sys) && sys)
            {
                read_mem(sys + FieldLoad::Busy, busy);
                read_mem(sys + FieldLoad::Result, result);
                read_mem(sys + 0x20, pending);
                line += " sys=" + hex(sys) + " busy=" + std::to_string(busy) + " result=" + std::to_string(result) +
                        " pending=" + std::to_string(pending);
            }
            bool faulted{};
            void* s = call_ptr(g_state->field.s, &faulted);
            uintptr_t ctrl{};
            int32_t state{};
            line += " S=" + hex(reinterpret_cast<uintptr_t>(s)) + (faulted ? "(faulted)" : "");
            if (s && read_mem(reinterpret_cast<uintptr_t>(s) + FieldLoad::Controller, ctrl) && ctrl &&
                read_mem(ctrl + 0x18, state))
                line += " ctrl=" + hex(ctrl) + " ctrl_state=" + std::to_string(state);
            const bool b = call_bool(g_state->field.busy, &faulted);
            line += std::string(" IsSaveBusy=") + (faulted ? "faulted" : b ? "true" : "false");
        }
        lua.set_string(line);
        return 1;
    }

    // BossRematchNativeFieldLoad(slot) -> true, or false, why. Asks the game to load save slot `slot` from where the
    // player is (the Load menu's own request, keep = false); BossRematchNativeFieldLoadTick finishes it. Game thread.
    int lua_field_load(const RC::LuaMadeSimple::Lua& lua)
    {
        if (lua.get_stack_size() < 1 || !lua.is_number(1)) return fail(lua, "expected a slot number");
        const double n = lua.get_number(1);
        if (!(n >= 0 && n <= 99) || std::floor(n) != n) return fail(lua, "the slot must be 0..99");
        check_field();
        if (!g_state->field_found) return fail(lua, g_state->field_status);
        if (g_state->field_phase != 0) return fail(lua, "a field load is already running");
        bool faulted{};
        if (call_bool(g_state->field.busy, &faulted) || faulted)
            return fail(lua, faulted ? "IsSaveBusy faulted" : "the save system is busy");
        const uintptr_t root = field_root();
        uintptr_t sys{};
        if (!root || !read_mem(root + FieldLoad::SysOffset, sys) || !sys) return fail(lua, "the save system is not up");
        const auto slot = static_cast<uint32_t>(n);
        if (!write_u32(sys + FieldLoad::SlotA, slot) || !write_u32(sys + FieldLoad::SlotB, slot))
            return fail(lua, "the slot was not writable");
        call_load(g_state->field.load_request, reinterpret_cast<void*>(root), &faulted);
        trace("field load slot " + std::to_string(slot) + ": " + (faulted ? "LoadRequest faulted" : "requested"));
        if (faulted) return fail(lua, "LoadRequest faulted");
        g_state->field_phase = 2;
        lua.set_bool(true);
        return 1;
    }

    int field_failed(const RC::LuaMadeSimple::Lua& lua, const std::string& why)
    {
        trace("field load failed: " + why);
        lua.set_string("failed");
        lua.set_string(why);
        return 2;
    }

    // BossRematchNativeFieldLoadTick() -> "idle", "loading", "restarted", or "failed", why. Call it on the game thread
    // while a field load runs: once the save system is idle it reads the result and, on success, restarts the world as
    // the game's own field load does.
    int lua_field_tick(const RC::LuaMadeSimple::Lua& lua)
    {
        if (g_state->field_phase == 0)
        {
            lua.set_string("idle");
            return 1;
        }
        bool faulted{};
        const bool busy = call_bool(g_state->field.busy, &faulted);
        if (!faulted && busy)
        {
            lua.set_string("loading");
            return 1;
        }
        g_state->field_phase = 0;
        if (faulted) return field_failed(lua, "IsSaveBusy faulted");
        const uintptr_t root = field_root();
        uintptr_t sys{};
        uint8_t result{};
        if (!root || !read_mem(root + FieldLoad::SysOffset, sys) || !sys || !read_mem(sys + FieldLoad::Result, result))
            return field_failed(lua, "the result was not readable");
        write_byte(root + FieldLoad::RootFlag, 0);
        write_u32(root + FieldLoad::RootWord, 0);
        if (result != 1) return field_failed(lua, "the game reported the load failed (" + std::to_string(result) + ")");
        void* s = call_ptr(g_state->field.s, &faulted);
        if (faulted || !s) return field_failed(lua, "the game's singleton was not readable");
        uintptr_t ctrl{}, g{}, holder{}, g_flag{};
        read_mem(reinterpret_cast<uintptr_t>(s) + FieldLoad::Controller, ctrl);
        if (read_mem(g_state->field.g, g) && g && read_mem(g + FieldLoad::GFlagHolder, holder) && holder &&
            range_ok(holder + FieldLoad::GFlag, 1, true))
            g_flag = holder + FieldLoad::GFlag;
        const RestartCalls calls{g_state->field.flow_flag, g_state->field.fire_restart, g_state->field.f,
                                 g_state->field.hide_pause, g_state->field.field_reset};
        call_restart(&calls, s, reinterpret_cast<void*>(ctrl), g_flag, &faulted);
        trace(std::string("field load: restart ") + (faulted ? "faulted" : "done"));
        if (faulted) return field_failed(lua, "the restart faulted");
        lua.set_string("restarted");
        return 1;
    }

    // BossRematchNativeActionStatus() -> "ok" or why not, then the build ("epic-1.005", "steam-1.005" or "other"; nil
    // when the runner was not found).
    int lua_action_status(const RC::LuaMadeSimple::Lua& lua)
    {
        check_action();
        lua.set_string(g_state->action_status);
        if (g_state->action_found)
            lua.set_string(build_name());
        else
            lua.set_nil();
        return 2;
    }

    // BossRematchNativeStatus() -> "ok" or why not, the getter's address as hex (nil if not found).
    int lua_status(const RC::LuaMadeSimple::Lua& lua)
    {
        std::string why;
        const uintptr_t g = manager(why);
        lua.set_string(g ? std::string("ok") : why);
        if (g_state->found)
            lua.set_string(hex(g_state->difficulty.getter));
        else
            lua.set_nil();
        return 2;
    }

    class Mod : public RC::CppUserModBase
    {
    public:
        Mod()
        {
            ModName = STR("BossRematchNative");
            ModVersion = STR("1.1.0");
            ModAuthors = STR("CaitGPT");
            ModDescription = STR("Boss Rematch's native helper: the difficulty override and the game's own Action runner");
            g_state = new State();
        }

        // Code reads only (no game-thread work, nothing called): the code searches for the three parts.
        void on_unreal_init() override
        {
            scan();
            check_action();
            check_field();
        }

        // C++ mods start before Lua mods, so these globals are in place before BossRematch's main.lua runs.
        void on_lua_start(StringViewType mod_name, RC::LuaMadeSimple::Lua& lua, RC::LuaMadeSimple::Lua&,
                          RC::LuaMadeSimple::Lua&, std::vector<RC::LuaMadeSimple::Lua*>&) override
        {
            if (mod_name != STR("BossRematch")) return;
            lua.register_function("BossRematchNativeSetDifficulty", lua_set);
            lua.register_function("BossRematchNativeClearDifficulty", lua_clear);
            lua.register_function("BossRematchNativeDifficulty", lua_difficulty);
            lua.register_function("BossRematchNativeStatus", lua_status);
            lua.register_function("BossRematchNativeRunAction", lua_run_action);
            lua.register_function("BossRematchNativeActionStatus", lua_action_status);
            lua.register_function("BossRematchNativeFieldLoadProbe", lua_field_probe);
            lua.register_function("BossRematchNativeFieldLoad", lua_field_load);
            lua.register_function("BossRematchNativeFieldLoadTick", lua_field_tick);
        }
    };
}

#define MOD_EXPORT __declspec(dllexport)
extern "C"
{
    MOD_EXPORT RC::CppUserModBase* start_mod() { return new BossRematchNative::Mod(); }
    MOD_EXPORT void uninstall_mod(RC::CppUserModBase* mod) { delete mod; }
}
