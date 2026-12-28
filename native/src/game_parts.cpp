#include "game_parts.h"
#include "sites.hpp"

// The difficulty: every check in the game calls GetDifficulty(bool ignoreOverride), which reads G = *global. G+0xBC9/+0xBCA is a
// TOptional<EDifficulty> (value, then is-set flag) that the game's own Colosseum and VR code sets and resets. Setting it makes the game
// play that difficulty without touching the player's Options value or any file; clearing the flag brings the player's own back. Proven in
// the game 2026-11-25. The writes are plain byte stores, value first and then the flag, as the game's own setter does.
namespace GameParts {
using namespace BossRematchNative;
namespace {
Sites::Difficulty difficulty;
Sites::Action action;
Sites::Field field;
std::string difficulty_status = "not searched yet", action_status = difficulty_status, field_status = difficulty_status;   // "ok" or why not
bool loading = false;                           // LoadRequest sent; FieldLoadTick finishes it

Answer No(std::string why) { return {false, std::move(why)}; }
Answer From(const std::string& status) { return status == "ok" ? Answer{} : No(status); }

template <class T> bool Read(uintptr_t at, T& out) { return at >= 0x10000 && rb::Read(reinterpret_cast<const void*>(at), &out); }

// No C++ objects with destructors in the __try functions (MSVC C2712).
template <class T> bool Write(uintptr_t at, T value)
{
    if (at < 0x10000) return false;
    __try { *reinterpret_cast<volatile T*>(at) = value; return true; }
    __except (EXCEPTION_EXECUTE_HANDLER) { return false; }
}
bool CallBool(uintptr_t fn, bool* faulted)
{
    __try { *faulted = false; return reinterpret_cast<bool (*)()>(fn)(); }
    __except (EXCEPTION_EXECUTE_HANDLER) { *faulted = true; return false; }
}
uintptr_t CallPointer(uintptr_t fn, bool* faulted)
{
    __try { *faulted = false; return reinterpret_cast<uintptr_t (*)()>(fn)(); }
    __except (EXCEPTION_EXECUTE_HANDLER) { *faulted = true; return 0; }
}
void CallLoad(uintptr_t fn, uintptr_t root, bool* faulted)
{
    __try { *faulted = false; reinterpret_cast<void (*)(uintptr_t, bool)>(fn)(root, false); }
    __except (EXCEPTION_EXECUTE_HANDLER) { *faulted = true; }
}
bool CallAction(uintptr_t fn, uint64_t row, uint8_t lane, bool* faulted)
{
    __try { *faulted = false; return reinterpret_cast<bool (*)(uint64_t, bool, uint8_t)>(fn)(row, false, lane); }
    __except (EXCEPTION_EXECUTE_HANDLER) { *faulted = true; return false; }
}
// The restart, as the game's own tick does it once a load has succeeded (sites.hpp, state 2)
void CallRestart(const Sites::Field* c, uintptr_t s, uintptr_t controller, uintptr_t flag, bool* faulted)
{
    __try {
        *faulted = false;
        reinterpret_cast<void (*)(uint8_t, uint8_t)>(c->flow_flag)(6, 1);
        reinterpret_cast<void (*)(uint8_t, uint8_t)>(c->flow_flag)(0xB, 1);
        reinterpret_cast<void (*)()>(c->fire_restart)();
        reinterpret_cast<void (*)(uint8_t)>(c->f)(0);
        if (controller) reinterpret_cast<void (*)(uintptr_t, uint8_t)>(c->hide_pause)(controller, 0);
        if (flag) *reinterpret_cast<volatile uint8_t*>(flag) = 1;
        reinterpret_cast<void (*)(uintptr_t)>(c->field_reset)(s);
    }
    __except (EXCEPTION_EXECUTE_HANDLER) { *faulted = true; }
}

Answer Manager(uintptr_t& g)                    // the difficulty manager
{
    g = 0;
    if (difficulty_status != "ok") return No(difficulty_status);
    if (!Read(difficulty.global, g)) return No("the difficulty manager's global was not readable");
    return g ? Answer{} : No("the game has no difficulty manager yet");
}
bool SaveSystem(uintptr_t& root, uintptr_t& sys)
{
    root = sys = 0;
    return Read(field.g2, root) && root && Read(root + FieldLoad::SysOffset, sys) && sys;
}
Load LoadFailed(std::string* why, const std::string& text)
{
    rb::Log("field load failed: %s", text.c_str());
    if (why) *why = text;
    return Load::Failed;
}
}  // namespace

void Search()
{
    std::string why;
    difficulty_status = Sites::FindDifficulty(difficulty, why) ? "ok" : why;
    action_status = Sites::FindAction(action, why) ? "ok" : why;
    field_status = Sites::FindField(field, why) ? "ok" : why;
    rb::Log("difficulty: %s; the game's actions: %s; field load: %s", difficulty_status.c_str(), action_status.c_str(), field_status.c_str());
}

Answer DifficultyStatus() { uintptr_t g; return Manager(g); }
Answer SetDifficulty(int value)
{
    if (value < 0 || value > 3) return No("difficulty must be 0, 1, 2 or 3");
    uintptr_t g;
    if (const Answer a = Manager(g); !a) return a;
    if (!Write<uint8_t>(g + OVERRIDE_VALUE, uint8_t(value))) return No("the override value was not writable");
    if (!Write<uint8_t>(g + OVERRIDE_FLAG, 1)) return No("the override flag was not writable");
    return {};
}
Answer ClearDifficulty()
{
    uintptr_t g;
    if (const Answer a = Manager(g); !a) return a;
    return Write<uint8_t>(g + OVERRIDE_FLAG, 0) ? Answer{} : No("the override flag was not writable");
}
DifficultyState Difficulty()
{
    DifficultyState d;
    uintptr_t g, holder = 0, inner = 0;
    if (const Answer a = Manager(g); !a) { d.why = a.why; return d; }
    uint8_t flag = 0, value = 0, byte = 0;
    if (!Read(g + OVERRIDE_FLAG, flag) || !Read(g + OVERRIDE_VALUE, value)) { d.why = "the override was not readable"; return d; }
    d.known = true;
    d.override_set = flag != 0;
    d.override_value = value;
    if (Read(g + OPTIONS_HOLDER, holder) && holder && Read(holder + OPTIONS_INNER, inner) && inner && Read(inner + OPTIONS_VALUE, byte)) d.options_value = byte;
    if (Read(difficulty.force_hard, byte)) d.forced_hard = byte != 0;
    return d;
}

Answer ActionStatus() { return From(action_status); }
Answer RunAction(rb::Name row)
{
    if (action_status != "ok") return No(action_status);
    if (!rb::OnGameThread()) return No("not on the game's thread");   // the lane's queue has no lock
    if (!row.index) return No("no such action name");
    uintptr_t g = 0, registry = 0;
    if (!Read(action.g, g) || !g) return No("the game's action registry is not up yet");
    if (!Read(g + Action::RegistryOffset, registry) || !registry) return No("the game's action lanes are not up yet");
    bool faulted = false;
    const bool queued = CallAction(action.runner, Action::raw_name(row.index, row.number), Action::VendingLane, &faulted);
    rb::Log("action %s: %s", rb::NameText(row).c_str(), faulted ? "faulted" : queued ? "queued" : "refused");
    if (faulted) return No("the game's action runner faulted");
    return queued ? Answer{} : No("the game refused the action (unknown name, or its lane is missing)");
}

Answer FieldLoadStatus() { return From(field_status); }
Answer FieldLoad(int slot)
{
    if (slot < 0 || slot > 99) return No("the slot must be 0..99");
    if (field_status != "ok") return No(field_status);
    if (!rb::OnGameThread()) return No("not on the game's thread");
    if (loading) return No("a field load is already running");
    bool faulted = false;
    if (CallBool(field.busy, &faulted) || faulted) return No(faulted ? "IsSaveBusy faulted" : "the save system is busy");
    uintptr_t root, sys;
    if (!SaveSystem(root, sys)) return No("the save system is not up");
    if (!Write<uint32_t>(sys + FieldLoad::SlotA, uint32_t(slot)) || !Write<uint32_t>(sys + FieldLoad::SlotB, uint32_t(slot))) return No("the slot was not writable");
    CallLoad(field.load_request, root, &faulted);
    rb::Log("field load of slot %d: %s", slot, faulted ? "LoadRequest faulted" : "requested");
    if (faulted) return No("LoadRequest faulted");
    loading = true;
    return {};
}
Load FieldLoadTick(std::string* why)
{
    if (!loading) return Load::Idle;
    bool faulted = false;
    if (CallBool(field.busy, &faulted) && !faulted) return Load::Loading;
    loading = false;
    if (faulted) return LoadFailed(why, "IsSaveBusy faulted");
    uintptr_t root, sys;
    uint8_t result = 0;
    if (!SaveSystem(root, sys) || !Read(sys + FieldLoad::Result, result)) return LoadFailed(why, "the result was not readable");
    Write<uint8_t>(root + FieldLoad::RootFlag, 0);
    Write<uint32_t>(root + FieldLoad::RootWord, 0);
    if (result != 1) return LoadFailed(why, "the game reported the load failed (" + std::to_string(result) + ")");
    const uintptr_t s = CallPointer(field.s, &faulted);
    if (faulted || !s) return LoadFailed(why, "the game's singleton was not readable");
    uintptr_t controller = 0, g = 0, holder = 0, flag = 0;
    uint8_t byte = 0;
    Read(s + FieldLoad::Controller, controller);
    if (Read(field.g, g) && g && Read(g + FieldLoad::GFlagHolder, holder) && holder && Read(holder + FieldLoad::GFlag, byte)) flag = holder + FieldLoad::GFlag;
    CallRestart(&field, s, controller, flag, &faulted);
    rb::Log("field load: restart %s", faulted ? "faulted" : "done");
    return faulted ? LoadFailed(why, "the restart faulted") : Load::Restarted;
}
std::string FieldLoadProbe()
{
    std::string line = "status=" + field_status + " loading=" + std::to_string(loading);
    if (field_status != "ok") return line;
    uintptr_t root, sys, controller = 0;
    uint8_t busy = 0, result = 0;
    int32_t pending = 0, state = 0;
    char text[256];
    if (SaveSystem(root, sys)) {
        Read(sys + FieldLoad::Busy, busy);
        Read(sys + FieldLoad::Result, result);
        Read(sys + 0x20, pending);
    }
    bool faulted = false, busy_faulted = false;
    const uintptr_t s = CallPointer(field.s, &faulted);
    if (s && Read(s + FieldLoad::Controller, controller) && controller) Read(controller + 0x18, state);
    const bool is_busy = CallBool(field.busy, &busy_faulted);
    snprintf(text, sizeof(text), " root=%llX sys=%llX busy=%u result=%u pending=%d S=%llX%s ctrl=%llX ctrl_state=%d IsSaveBusy=%s", uint64_t(root), uint64_t(sys), busy, result, pending,
             uint64_t(s), faulted ? "(faulted)" : "", uint64_t(controller), state, busy_faulted ? "faulted" : is_busy ? "true" : "false");
    return line + text;
}
}  // namespace GameParts
