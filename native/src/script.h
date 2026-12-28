// What our Lua (BossRematch\Scripts) calls in C++: `Native`, the parts in the game's code, and `Saves`, the player's files.
#pragma once
#include <string>
#include <vector>
struct lua_State;
void OpenScript(lua_State* L, std::vector<std::wstring> marker_folders);
