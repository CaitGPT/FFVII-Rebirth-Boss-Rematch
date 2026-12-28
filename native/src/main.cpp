// Boss Rematch, on the mod base (FFVII-Rebirth-Mod-Base). Here: the start-up return of the player's saves. The prompt, the menu and the
// rematch itself are Lua (BossRematch\\Scripts), which calls the C++ in script.cpp.
#include <rb.h>
#include <rb_lua.h>
#include <cstdio>
#include "game_parts.h"
#include "return_ticket.h"
#include "script.h"

namespace {
std::vector<std::wstring> MarkerFolders()       // every place a version of this mod has written its marker
{
    std::vector<std::wstring> all = {rb::ModFolder(), rb::ModFolder() + L"\\..\\StoryStepsCore"};
    for (const char* name : {"BossRematch", "StoryStepsCore"})
        for (const wchar_t* mods : {L"\\ue4ss\\Mods\\", L"\\Mods\\"}) all.push_back(rb::GameFolder() + mods + rb::Wide(name));
    return all;
}
void ReturnLog(const std::wstring& folder, const Ticket::Result& r)   // return-log.txt, kept over starts
{
    char detail[600];
    if (r.what == "restored") snprintf(detail, sizeof(detail), "restored %d of %d files, set aside %d", r.restored, r.files, r.set_aside);
    else snprintf(detail, sizeof(detail), "%s", r.what.c_str());
    rb::Log("start-up return (%s): %s, %s", rb::Utf8(folder).c_str(), r.ok ? "ok" : "FAILED", detail);
    FILE* out = nullptr;
    if (_wfopen_s(&out, (rb::ModFolder() + L"\\return-log.txt").c_str(), L"ab") || !out) return;
    SYSTEMTIME t;
    GetSystemTime(&t);
    fprintf(out, "%04u-%02u-%02uT%02u:%02u:%02uZ\tstart-up return\t%s\t%s\n", t.wYear, t.wMonth, t.wDay, t.wHour, t.wMinute, t.wSecond, r.ok ? "true" : "false", detail);
    fclose(out);
}

// Before any of the game's code: the game hasn't read its saves yet, so the player's own are back before it lists them.
bool Early()
{
    const std::vector<std::wstring> folders = MarkerFolders();
    for (const std::wstring& folder : folders) {
        const Ticket::Result r = Ticket::RecoverAtStart(folder);
        if (r.what != "nothing_pending") ReturnLog(folder, r);
    }
    rb::Share("StoryStepsCore.ReturnPending", Ticket::State(folders));
    return true;                                // a failed return blocks rematches (State), not the mod
}
bool Search()
{
    GameParts::Search();
    return true;
}
bool Ready()
{
    const std::wstring old = rb::OldFolder("BossRematch");
    if (!old.empty()) rb::CopyOnce(old + L"\\settings.txt", rb::ModFolder() + L"\\settings.txt");
    rb::CopyOnce(rb::ModFolder() + L"\\settings-default.txt", rb::ModFolder() + L"\\settings.txt");
    std::vector<std::wstring> folders;          // a new marker goes to those that are there
    for (const std::wstring& folder : MarkerFolders())
        if (GetFileAttributesW(folder.c_str()) != INVALID_FILE_ATTRIBUTES) folders.push_back(folder);
    return rb::lua::Start({.open = [folders](lua_State* L) { OpenScript(L, folders); }});
}
}  // namespace

RB_START({ .id = "BossRematch", .name = "Boss Rematch", .version = "1.1.0", .old_folders = {"BossRematch", "BossRematchNative"},
           .early = Early, .search = Search, .ready = Ready, .held = [] { Early(); } })   // saves come back even when it is switched off in reLink
