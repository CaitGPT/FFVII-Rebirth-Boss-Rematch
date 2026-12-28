#include "script.h"
#include <rb_lua.h>
#include <chrono>
#include <future>
#include <thread>
#include "game_parts.h"
#include "rematch_files.h"

namespace {
int Push(lua_State* L, bool ok, const std::string& why)
{
    lua_pushboolean(L, ok);
    lua_pushlstring(L, why.data(), why.size());
    return 2;
}
int Push(lua_State* L, const GameParts::Answer& a) { return Push(L, a.ok, a.why); }

// ---- Native: each gives ok, why ----
int DifficultyStatus(lua_State* L) { return Push(L, GameParts::DifficultyStatus()); }
int SetDifficulty(lua_State* L) { return Push(L, GameParts::SetDifficulty(int(luaL_checkinteger(L, 1)))); }
int ClearDifficulty(lua_State* L) { return Push(L, GameParts::ClearDifficulty()); }
int ActionStatus(lua_State* L) { return Push(L, GameParts::ActionStatus()); }
int RunAction(lua_State* L) { return Push(L, GameParts::RunAction(rb::MakeName(rb::Wide(luaL_checkstring(L, 1))))); }
int FieldLoadStatus(lua_State* L) { return Push(L, GameParts::FieldLoadStatus()); }
int FieldLoadProbe(lua_State* L) { lua_pushstring(L, GameParts::FieldLoadProbe().c_str()); return 1; }
int FieldLoad(lua_State* L) { return Push(L, GameParts::FieldLoad(int(luaL_checkinteger(L, 1)))); }
int FieldLoadTick(lua_State* L)                 // "idle", "loading", "restarted" or "failed"; why
{
    std::string why;
    const char* const names[] = {"idle", "loading", "restarted", "failed"};
    lua_pushstring(L, names[int(GameParts::FieldLoadTick(&why))]);
    lua_pushstring(L, why.c_str());
    return 2;
}

// ---- Saves: one job at a time, on a thread of its own ----
std::vector<std::wstring> markers;
RematchFiles::Rematch rematch;                  // the game's thread only
std::future<RematchFiles::Rematch> job;         // gives the rematch as it is after the job

template <class F> void Start(lua_State* L, F work)
{
    if (job.valid()) luaL_error(L, "the saves are still being worked on");
    std::packaged_task<RematchFiles::Rematch()> task([work]() mutable {
        try { return work(); }
        catch (const std::exception& e) { RematchFiles::Rematch r; r.why = e.what(); return r; }
    });
    job = task.get_future();
    std::thread(std::move(task)).detach();
}
std::wstring Pack(lua_State* L, int i) { return rb::ModFolder() + L"\\checkpoints\\" + rb::Wide(luaL_checkstring(L, i)) + L".bin"; }
void ShareState() { rb::Share("StoryStepsCore.ReturnPending", Ticket::State(markers)); }

int Begin(lua_State* L)                         // Saves.Begin(documents, checkpoint, memory)
{
    RematchFiles::Request q;
    q.documents = rb::Wide(luaL_checkstring(L, 1));
    q.pack = Pack(L, 2);
    q.note = std::string("rematch ") + luaL_checkstring(L, 3);
    q.markers = markers;
    const std::wstring& game = rb::GameFolder();
    if (GetFileAttributesW((game + L"\\..\\..\\..\\.egstore").c_str()) != INVALID_FILE_ATTRIBUTES) q.store = "EOS";
    else if (game.find(L"\\steamapps\\") != std::wstring::npos) q.store = "Steam";
    Start(L, [q] { return RematchFiles::Prepare(q); });
    return 0;
}
int Return(lua_State* L)                        // Saves.Return(): every file back as it was
{
    Start(L, [r = rematch, folders = markers]() mutable {
        const Ticket::Result back = Ticket::Restore(r.return_dir, folders, true);
        r.ok = back.ok;
        r.why = back.what == "restored" ? "restored " + std::to_string(back.restored) + " of " + std::to_string(back.files) + " files, set aside " + std::to_string(back.set_aside) : back.what;
        return r;
    });
    return 0;
}
int Result(lua_State* L)                        // Saves.Result([wait]): nil while the job runs, then ok, text, the player's slot
{
    if (!job.valid()) return luaL_error(L, "no work on the saves was started");
    if (!lua_toboolean(L, 1) && job.wait_for(std::chrono::seconds(0)) != std::future_status::ready) return 0;
    rematch = job.get();
    ShareState();
    Push(L, rematch.ok, rematch.why.empty() ? std::to_string(rematch.files) + " files backed up" : rematch.why);
    lua_pushinteger(L, rematch.slot);
    return 3;
}
int Renew(lua_State* L)                         // Saves.Renew(checkpoint): ok, "unchanged" or "rebuilt" or why not
{
    std::string what;
    const bool ok = RematchFiles::Renew(&rematch, Pack(L, 1), &what);
    return Push(L, ok, what);
}
int State(lua_State* L)                         // "pending" or "restored" while a return is due, else ""
{
    lua_pushstring(L, Ticket::State(markers).c_str());
    return 1;
}
}  // namespace

void OpenScript(lua_State* L, std::vector<std::wstring> marker_folders)
{
    using rb::lua::Safe;
    markers = std::move(marker_folders);
    const luaL_Reg native[] = {{"DifficultyStatus", Safe<DifficultyStatus>}, {"SetDifficulty", Safe<SetDifficulty>}, {"ClearDifficulty", Safe<ClearDifficulty>},
                               {"ActionStatus", Safe<ActionStatus>}, {"RunAction", Safe<RunAction>}, {"FieldLoadStatus", Safe<FieldLoadStatus>},
                               {"FieldLoadProbe", Safe<FieldLoadProbe>}, {"FieldLoad", Safe<FieldLoad>}, {"FieldLoadTick", Safe<FieldLoadTick>}, {nullptr, nullptr}};
    const luaL_Reg saves[] = {{"Begin", Safe<Begin>}, {"Return", Safe<Return>}, {"Result", Safe<Result>}, {"Renew", Safe<Renew>}, {"State", Safe<State>}, {nullptr, nullptr}};
    luaL_newlib(L, native);
    lua_setglobal(L, "Native");
    luaL_newlib(L, saves);
    lua_setglobal(L, "Saves");
}
