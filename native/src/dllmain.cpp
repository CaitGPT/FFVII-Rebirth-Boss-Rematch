// Boss Rematch Native: an in-memory difficulty override for Boss Rematch's Lua side.
//
// A UE4SS C++ mod, built for UE4SS 3.0.1. Every difficulty check in the game calls GetDifficulty(bool ignoreOverride)
// (Epic 1.005: 0x140C215E8), found here by the byte signature tools/live/difficulty_live.py uses. It reads G = *global;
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

#include "action_runner.hpp"
#include "field_load.hpp"
#include "getter_scan.hpp"

namespace BossRematchNative
{
    struct State
    {
        std::once_flag scanned;
        GetterMatch match{};
        bool found{};
        std::string status{"not scanned"};
        // The Action runner (action_runner.hpp): checked once, at UE4SS's init (reads code only).
        std::once_flag action_checked;
        const Action::Build* action_build{};
        std::string action_status{"not checked"};
        // The field load (field_load.hpp): checked once, like the runner; then one load at a time.
        std::once_flag field_checked;
        const FieldLoad::Build* field_build{};
        FieldLoad::Targets field{};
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

    uintptr_t image_base() { return reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr)); }
    uintptr_t at_va(uint64_t va) { return image_base() + static_cast<uintptr_t>(va - Action::ImageBase); }

    // Which supported build this is, and whether its runner's code is exactly as read offline. Code reads only.
    void check_action()
    {
        std::call_once(g_state->action_checked, [] {
            const uintptr_t base = image_base();
            int32_t lfanew{};
            uint32_t stamp{}, size{};
            if (!base || !read_mem(base + 0x3C, lfanew) || !read_mem(base + lfanew + 8, stamp) ||
                !read_mem(base + lfanew + 0x18 + 0x38, size))
            {
                g_state->action_status = "the game executable's header was not readable";
            }
            else
            {
                const Action::Build* build{};
                for (const auto& b : Action::Builds)
                    if (b.stamp == stamp && b.image_size == size) build = &b;
                if (!build)
                {
                    g_state->action_status = "unsupported game build (PE time stamp " + hex(stamp) + ", image size " +
                                             hex(size) + "); supported: Epic and Steam 1.005";
                }
                else
                {
                    uint8_t runner[sizeof Action::RunnerBytes]{}, by_name[Action::ByNameSize]{};
                    if (!range_ok(at_va(Action::RunnerVa), sizeof runner, false) ||
                        !guarded_copy(runner, reinterpret_cast<const void*>(at_va(Action::RunnerVa)), sizeof runner) ||
                        !range_ok(at_va(Action::ByNameVa), sizeof by_name, false) ||
                        !guarded_copy(by_name, reinterpret_cast<const void*>(at_va(Action::ByNameVa)), sizeof by_name))
                    {
                        g_state->action_status = std::string(build->name) + ": the runner's code was not readable";
                    }
                    else
                    {
                        const std::string why = Action::check_code(*build, runner, by_name);
                        if (why.empty())
                        {
                            g_state->action_build = build;
                            g_state->action_status = "ok";
                        }
                        else
                        {
                            g_state->action_status = std::string(build->name) + ": " + why;
                        }
                    }
                }
            }
            trace("action runner: " + g_state->action_status);
        });
    }

    // The field load's build check: the same build as the runner's (by name), then the tick's bytes (code reads only).
    void check_field()
    {
        check_action();
        std::call_once(g_state->field_checked, [] {
            if (!g_state->action_build)
            {
                g_state->field_status = g_state->action_status;
            }
            else
            {
                const FieldLoad::Build* build{};
                for (const auto& b : FieldLoad::Builds)
                    if (std::string(b.name) == g_state->action_build->name) build = &b;
                uint8_t tick[FieldLoad::TickSize]{};
                if (!build)
                    g_state->field_status = "no field-load table for this build";
                else if (!range_ok(at_va(FieldLoad::TickVa), sizeof tick, false) ||
                         !guarded_copy(tick, reinterpret_cast<const void*>(at_va(FieldLoad::TickVa)), sizeof tick))
                    g_state->field_status = std::string(build->name) + ": the field-load tick was not readable";
                else
                {
                    const std::string why = FieldLoad::check_code(*build, tick, g_state->field);
                    if (why.empty())
                    {
                        g_state->field_build = build;
                        g_state->field_status = "ok";
                    }
                    else
                        g_state->field_status = std::string(build->name) + ": " + why;
                }
            }
            trace("field load: " + g_state->field_status);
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
    // The restart, as the game's own tick does it once a load has succeeded (field_load.hpp, state 2).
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

    // Scans the game executable's code sections once, on first need.
    void scan()
    {
        std::call_once(g_state->scanned, [] {
            const auto base = reinterpret_cast<const uint8_t*>(GetModuleHandleW(nullptr));
            const auto dos = reinterpret_cast<const IMAGE_DOS_HEADER*>(base);
            if (!base || dos->e_magic != IMAGE_DOS_SIGNATURE)
            {
                g_state->status = "the game executable's image was not found";
                return;
            }
            const auto nt = reinterpret_cast<const IMAGE_NT_HEADERS64*>(base + dos->e_lfanew);
            if (nt->Signature != IMAGE_NT_SIGNATURE)
            {
                g_state->status = "the game executable's headers were not readable";
                return;
            }
            std::vector<GetterMatch> hits;
            const IMAGE_SECTION_HEADER* section = IMAGE_FIRST_SECTION(nt);
            for (WORD i = 0; i < nt->FileHeader.NumberOfSections; ++i, ++section)
            {
                if (!(section->Characteristics & IMAGE_SCN_MEM_EXECUTE)) continue;
                const uint8_t* start = base + section->VirtualAddress;
                const size_t size = section->Misc.VirtualSize;
                if (!range_ok(reinterpret_cast<uintptr_t>(start), size, false)) continue;
                auto found = find_getter(start, size, reinterpret_cast<uint64_t>(start));
                hits.insert(hits.end(), found.begin(), found.end());
            }
            if (hits.size() != 1)
            {
                g_state->status = "the difficulty getter's signature matched " + std::to_string(hits.size()) +
                                  " times in this game build (expected once)";
                return;
            }
            g_state->match = hits[0];
            g_state->found = true;
            g_state->status = "ok";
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
        if (!read_mem(static_cast<uintptr_t>(g_state->match.global), g))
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
        if (read_mem(static_cast<uintptr_t>(g_state->match.force_hard), forced))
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
        if (!g_state->action_build) return fail(lua, g_state->action_status);
        uintptr_t g{}, registry{};
        if (!read_mem(at_va(g_state->action_build->g_va), g) || !g) return fail(lua, "the game's action registry is not up yet");
        if (!read_mem(g + Action::RegistryOffset, registry) || !registry)
            return fail(lua, "the game's action lanes are not up yet");
        bool faulted{};
        const bool queued = guarded_run(at_va(Action::RunnerVa),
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
        if (!read_mem(at_va(g_state->field.g2), root)) return 0;
        return root;
    }

    // BossRematchNativeFieldLoadProbe() -> one line of what the field load would read (reads only, plus the two
    // read-only game getters): the build check, the save system and its busy/result bytes, the singleton and its pause
    // controller's state.
    int lua_field_probe(const RC::LuaMadeSimple::Lua& lua)
    {
        check_field();
        std::string line = "status=" + g_state->field_status + " phase=" + std::to_string(g_state->field_phase);
        if (g_state->field_build)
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
            void* s = call_ptr(at_va(g_state->field.s), &faulted);
            uintptr_t ctrl{};
            int32_t state{};
            line += " S=" + hex(reinterpret_cast<uintptr_t>(s)) + (faulted ? "(faulted)" : "");
            if (s && read_mem(reinterpret_cast<uintptr_t>(s) + FieldLoad::Controller, ctrl) && ctrl &&
                read_mem(ctrl + 0x18, state))
                line += " ctrl=" + hex(ctrl) + " ctrl_state=" + std::to_string(state);
            const bool b = call_bool(at_va(g_state->field.busy), &faulted);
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
        if (!g_state->field_build) return fail(lua, g_state->field_status);
        if (g_state->field_phase != 0) return fail(lua, "a field load is already running");
        bool faulted{};
        if (call_bool(at_va(g_state->field.busy), &faulted) || faulted)
            return fail(lua, faulted ? "IsSaveBusy faulted" : "the save system is busy");
        const uintptr_t root = field_root();
        uintptr_t sys{};
        if (!root || !read_mem(root + FieldLoad::SysOffset, sys) || !sys) return fail(lua, "the save system is not up");
        const auto slot = static_cast<uint32_t>(n);
        if (!write_u32(sys + FieldLoad::SlotA, slot) || !write_u32(sys + FieldLoad::SlotB, slot))
            return fail(lua, "the slot was not writable");
        call_load(at_va(g_state->field.load_request), reinterpret_cast<void*>(root), &faulted);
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
        const bool busy = call_bool(at_va(g_state->field.busy), &faulted);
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
        void* s = call_ptr(at_va(g_state->field.s), &faulted);
        if (faulted || !s) return field_failed(lua, "the game's singleton was not readable");
        uintptr_t ctrl{}, g{}, holder{}, g_flag{};
        read_mem(reinterpret_cast<uintptr_t>(s) + FieldLoad::Controller, ctrl);
        if (read_mem(at_va(g_state->field.g), g) && g && read_mem(g + FieldLoad::GFlagHolder, holder) && holder &&
            range_ok(holder + FieldLoad::GFlag, 1, true))
            g_flag = holder + FieldLoad::GFlag;
        const RestartCalls calls{at_va(g_state->field.flow_flag), at_va(g_state->field.fire_restart),
                                 at_va(g_state->field.f), at_va(g_state->field.hide_pause),
                                 at_va(g_state->field.field_reset)};
        call_restart(&calls, s, reinterpret_cast<void*>(ctrl), g_flag, &faulted);
        trace(std::string("field load: restart ") + (faulted ? "faulted" : "done"));
        if (faulted) return field_failed(lua, "the restart faulted");
        lua.set_string("restarted");
        return 1;
    }

    // BossRematchNativeActionStatus() -> "ok" or why not, the build's name (nil if unsupported).
    int lua_action_status(const RC::LuaMadeSimple::Lua& lua)
    {
        check_action();
        lua.set_string(g_state->action_status);
        if (g_state->action_build)
            lua.set_string(g_state->action_build->name);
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
            lua.set_string(hex(g_state->match.getter));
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
            ModVersion = STR("1.0.0");
            ModAuthors = STR("CaitGPT");
            ModDescription = STR("Boss Rematch's native helper: the difficulty override and the game's own Action runner");
            g_state = new State();
        }

        // Code reads only (no game-thread work, nothing called): the getter scan and the runner's build check.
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
