// `Saves` and `Native` as the scripts call them, in a real Lua without a game.   script_test <empty folder with a trailing slash>
#include <windows.h>
#include <lua.hpp>
#include <cstdio>
#include "../src/script.h"
int wmain(int n, wchar_t** a)
{
    if (n < 2) return 2;
    const std::wstring root = a[1];
    for (const wchar_t* f : {L"My Games", L"My Games\\FINAL FANTASY VII REBIRTH", L"My Games\\FINAL FANTASY VII REBIRTH\\EOS", L"My Games\\FINAL FANTASY VII REBIRTH\\EOS\\abc", L"mod"})
        CreateDirectoryW((root + f).c_str(), nullptr);
    for (const wchar_t* f : {L"ff7rebirthcommon.sav", L"ff7rebirth013.sav"}) {
        const HANDLE h = CreateFileW((root + L"My Games\\FINAL FANTASY VII REBIRTH\\EOS\\abc\\" + f).c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, 0, nullptr);
        const std::string data(0x4000, 1);
        DWORD done;
        WriteFile(h, data.data(), DWORD(data.size()), &done, nullptr);
        CloseHandle(h);
    }
    char folder[600];
    WideCharToMultiByte(CP_UTF8, 0, root.c_str(), -1, folder, sizeof(folder), nullptr, nullptr);
    lua_State* L = luaL_newstate();
    luaL_openlibs(L);
    OpenScript(L, {root + L"mod"});
    lua_pushstring(L, folder);
    lua_setglobal(L, "DOCS");
    const char* const test = R"(
        assert(Saves.State() == "")
        assert(not pcall(Saves.Result), "no job yet")
        for _, name in ipairs{"DifficultyStatus", "ActionStatus", "FieldLoadStatus", "ClearDifficulty"} do
            local ok, why = Native[name]()
            assert(ok == false and #why > 0, name)
        end
        assert(Native.SetDifficulty(2) == false and Native.FieldLoad(0) == false)
        assert(not pcall(Native.SetDifficulty, "Hard") and not pcall(Native.FieldLoad, 1.5))
        assert(Native.FieldLoadTick() == "idle" or Native.FieldLoadTick() == "failed")
        Saves.Begin(DOCS, "nothing", "M1")
        assert(not pcall(Saves.Begin, DOCS, "nothing", "M1"), "one job at a time")
        local ok, text, slot = Saves.Result(true)
        assert(ok == false and text:find("checkpoint pack can't be read", 1, true) and slot == 13, tostring(text))
        assert(Saves.State() == "", "all taken back")
        Saves.Return()
        local polls = 0
        repeat ok, text = Saves.Result(); polls = polls + 1 until ok ~= nil
        assert(ok and text == "nothing_pending", text)
        ok, text = Saves.Renew("nothing")
        assert(ok == false and #text > 0)
    )";
    const bool ok = luaL_dostring(L, test) == LUA_OK;
    printf("script: %s\n", ok ? "all passed" : lua_tostring(L, -1));
    lua_close(L);
    return !ok;
}
