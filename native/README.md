# Boss Rematch without UE4SS

One DLL, `End\Mods\BossRematch\BossRematch.mod.dll`, on `FFVII-Rebirth-Mod-Base`. Up to 1.0.5 the mod ran in
UE4SS, with a helper DLL; that version is the tag `v1.0.5`.

| File | What |
|---|---|
| `src/main.cpp` | The start: puts the player's saves back first, then finds the game's code, then takes over the old `settings.txt` |
| `src/return_ticket.*` | The return ticket (backup, return, start-up return). Same files as `return_ticket.lua` in 1.0.5 |
| `src/rematch_files.*`, `src/graft.*` | Finds the player's saves, backs them up, makes the rematch's save |
| `src/script.cpp` | What the scripts call: `Native` (the game's code) and `Saves` (the files, on a thread of their own) |
| `src/game_parts.*` | The difficulty override, the game's Action runner, the field load: what the UE4SS helper offered to Lua |
| `src/sites.hpp` | Where that code is, by name and checked, on any build of the game |

The prompt, the menu and the rematch itself are the Lua scripts in `BossRematch\Scripts`, run by the mod base's Lua host. While Begin
copies the files the game is paused behind the black; before, it froze. Only the way by the title screen, and another save loaded in the
middle of a rematch, still hold the game until every file is back: there it must not read or write a save first.

## The start-up return

It runs in `early`, on the game's main thread before any of the game's code, so the saves are back before the game reads them. It looks for
the marker in our folder, in `StoryStepsCore` beside it, and in both folders of the UE4SS version, so a rematch cut off before an update is
finished after it. While it works it keeps the marker file locked: the UE4SS version, which may still be starting that one time, then sees none.

Different from 1.0.5:
- Every backup is checked before the first save is changed.
- A save is swapped in by one Windows call, so there's no moment without the file.
- A ticket older than a day keeps the saves it replaces, as `replaced-<time>-<name>` in the return folder.
- If a marker can't be written, the ticket is taken back too. 1.0.5 left it, and refused every rematch until the ticket was deleted.
- Folder names are written in UTF-8. Those 1.0.5 wrote are read in Windows' own code page.

## The game's code

- **Difficulty:** every check calls `GetDifficulty(bool ignoreOverride)`. `G+0xBC9`/`G+0xBCA` is a `TOptional<EDifficulty>` the game's own
  Colosseum and VR code uses. Set, the game plays that difficulty; the player's Options and files aren't touched.
- **Actions:** `RunActionOnLane(FName, bool, uint8 lane)`, on the vending machine's lane 0x14.
- **Field load:** the two steps of the pause-menu controller's tick, with the Load menu's `keep = false`: the slot and `LoadRequest`, then,
  once the save system is idle and says 1, the world restart.

Names come from the mod base's address map, code is read from the EXE file on disk, and each function must have the shape we rely on.
A part that isn't found stays off and says why in `BossRematch.log`.

## Build and test

`Build.ps1` (`-ModBase`, `-Python` with `lupa`, `-Game` with game EXEs) builds and runs:
- `tests/ticket_test.py`: the ticket beside the Lua one, each finishing what the other began, and stopped at any moment
- `tests/files_test.py`: which folder and save are used, the rematch's save beside 1.0.5's builder (`tests/lua-1.0.5`), damaged packs
- `../tests/machine/run_tests.py`: the scripts; `main_flow_test.lua` plays whole rematches through `main.lua` with a stand-in game
- `tests/script_test.cpp`: what the scripts call in C++, in a real Lua
- `tests/start_test.py`: the real DLL started by the real starter in a made-up game folder
- `tests/sites_test.cpp`: the code search on game EXEs. On both 1.005 builds the answers must be the ones proven in the game
