# Boss Rematch Native

A UE4SS C++ mod that gives Boss Rematch an in-memory difficulty override, the game's own Action runner and a field
load. Built for **UE4SS 3.0.1** (`c0a8d4c`), tested in the game on FINAL FANTASY VII REBIRTH Epic 1.005.

## Finding the game's code

The helper carries no addresses. At UE4SS init it asks the address map library (`third_party/rebirth_addr`, MIT,
vendored in the namespace `br_addr`) for each function and global by name, then checks that the code there is the shape
it relies on, with patterns of at most 16 bytes, and that the addresses that code uses are the map's answers for the
other names (`src/sites.hpp`). It reads the exe image only. If anything is missing or not as expected, that part (the
difficulty override, the Action runner or the field load) stays off, with the reason in `native-trace.txt` and from
its status function; the other parts work on. Checked offline on seven builds (`tests/sites_test.cpp`): the Steam
builds of 2025-01-23, 2025-02-03, 2025-02-14, 2025-03-06 and 2025-11-04, Steam 1.005 and Epic 1.005. On both 1.005
builds it finds exactly the addresses 1.0.2's tables held.

## What it does

Every difficulty check in the game calls one getter, `GetDifficulty(bool ignoreOverride)`
(`game.difficulty.GetDifficulty`). The mod takes the address of the global pointer to the difficulty manager `G` from
its code, and checks that it tests the byte `game.difficulty.PlayerHard`. `G+0xBC9`/`G+0xBCA` is a `TOptional<EDifficulty>` (value, then
is-set flag) that the game's own Colosseum and VR code uses. With the flag set, the game plays that difficulty; the
player's Options value and save files are not touched. Clearing the flag brings the player's difficulty back. A crash
or restart drops the override. A Colosseum or VR return to the field also clears it.

Values: 0 Easy, 1 Normal, 2 Hard, 3 Dynamic.

## The game's own Action runner (2026-11-27)

`RunActionOnLane(FName action, bool appendFence, uint8 lane)` (`game.action.RunActionOnLane`): the function a
vending-machine field action's press uses (lane 0x14, `objCmn_Prog20`). It queues the Action row on that lane, which runs
it on its next update. The helper finds it at UE4SS init with the lane table, `RunActionOnLaneName` and the global whose
lane registry that reads (code reads only; `src/sites.hpp`); `native-trace.txt` (beside `dlls`) records what it found and
each run. Boss Rematch runs `actCmn_JumpToTitlB` with it once a rematch is Ready, so nothing is spawned in the world.

- `BossRematchNativeRunAction(comparison_index, number)` returns `true`, or `false, why`. The FName comes from Lua
  (`FName(name):GetComparisonIndex()`, number 0 for a name with no `_N` suffix). Game thread only: the lane's queue has no
  lock. It checks G and the lane registry `[G+0x170]` before the call, and guards the call.
- `BossRematchNativeActionStatus()` returns `"ok"` or why not, then the build (`epic-1.005`, `steam-1.005` or `other`)
  or nil.

## Loading a save from the field (2026-11-28, untested in the game)

So a rematch goes in and out with no title screen (owner, 2026-11-28). Found offline,
by reading the game's executables: the game's pause-menu controller has a tick
(`game.fieldload.PauseTick`) that loads slot 000 from the field and restarts the world. The helper does the same two steps
with the Load menu's `keep = false` (the controller passes `true`, which carries the running EXP into the loaded save):
the slot into the save system, `LoadRequest(false)`; then, once `IsSaveBusy()` is false and the result byte is 1, the
world restart (`FlowFlag(6,1)`, `FlowFlag(0xB,1)`, `FireRestart()`, `F(0)`, `HidePause(controller, 0)`, the `+0x7E` flag,
`FieldReset(S)`). Each target is found by name, and the tick's two states must call or read exactly those (`src/sites.hpp`).
On the builds up to 2025-03-06 the two states sit apart from the tick, reached through its jumps, with the clears in another order. The
pause controller's place in `S` (`+0xD8`) is not in that code; it is the same on every build read.

- `BossRematchNativeFieldLoadProbe()` returns one line: the check, the save system's busy/result bytes, the singleton and
  its controller's state (reads, plus the two read-only getters). For the first game test.
- `BossRematchNativeFieldLoad(slot)` returns `true`, or `false, why`; `BossRematchNativeFieldLoadTick()` returns
  `"idle"`, `"loading"`, `"restarted"`, or `"failed", why`. Game thread only.

Boss Rematch uses it for Begin, Fight again and Return to your game, and falls back to the title jump when it isn't
available or fails (`settings.txt`: `field_load = off` forces the title way).

## Lua API

The mod registers these globals into Boss Rematch's Lua state (the Lua mod named `BossRematch`):

- `BossRematchNativeSetDifficulty(n)` returns `true`, or `false, why`. `n` must be 0, 1, 2 or 3. It writes the value,
  then the flag, as the game's own setter does.
- `BossRematchNativeClearDifficulty()` returns `true`, or `false, why`.
- `BossRematchNativeDifficulty()` returns `override_set, override_value, config_value, forced_hard`, or `nil, why`.
  It reads only. `override_value` is the raw byte, which means something only while `override_set` is true.
  `config_value` is the Options value at `[[G+0x100]+0x28]+0x30`, or `nil` if a pointer is missing. `forced_hard` is
  the byte the game uses to store the player's own Hard setting; when it is set, the getter returns Hard whatever
  `config_value` says.
- `BossRematchNativeStatus()` returns `"ok"` or why not (the getter not found or not as expected, or no difficulty
  manager yet), then the getter's address as hex, or `nil` if it wasn't found.

The functions refuse when the getter wasn't found, or when `G` is null. Every pointer is
checked before it is read or written.

The functions run on the thread that calls them. The writes are single bytes, so they need no lock. To match the game's
own writes, call Set and Clear from the game thread: from a hook callback or `ExecuteInGameThread`.

## Build

Run `Build.ps1`. It builds against pinned UE4SS v3.0.1 sources and an import library for the `UE4SS.dll` you run, and
prints the DLL's hash. The build runs at BelowNormal priority. The output is `build/native/Release/main.dll`. Each
build's hash differs because the compiler stamps it.

The machine's paths go in `tools/build-config.local.json`, which isn't in git. They're the same as Battle Meters'. The
comments at the top of `Build.ps1` list each one.

`Build.ps1 -Test -GameExe <ff7rebirth_.exe> [more]` builds `tests/sites_test.cpp` and runs the helper's code search on
those exe files (read from disk, mapped as the loader would; no game runs). It needs only CMake. On the two 1.005 builds
the answer must equal the 1.0.2 helper's addresses; on any other build everything must be found. Each part prints one
line of RVAs.

## Install

Put `main.dll` in `ue4ss/Mods/BossRematchNative/dlls/main.dll` and add an empty `enabled.txt` beside `dlls`, or add
`BossRematchNative : 1` to `mods.txt`. UE4SS starts every C++ mod before any Lua mod, so the load order doesn't matter.
