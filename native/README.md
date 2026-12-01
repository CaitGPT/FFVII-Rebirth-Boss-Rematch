# Boss Rematch Native

A UE4SS C++ mod that gives Boss Rematch an in-memory difficulty override. Built for **UE4SS 3.0.1** (`c0a8d4c`) and
checked against FINAL FANTASY VII REBIRTH Epic 1.005.

## What it does

Every difficulty check in the game calls one getter, `GetDifficulty(bool ignoreOverride)` (Epic 1.005: `0x140C215E8`).
The mod finds it at load by the byte signature in `tools/live/difficulty_live.py`, and takes the address of the global
pointer to the difficulty manager `G` from its code. `G+0xBC9`/`G+0xBCA` is a `TOptional<EDifficulty>` (value, then
is-set flag) that the game's own Colosseum and VR code uses. With the flag set, the game plays that difficulty; the
player's Options value and save files are not touched. Clearing the flag brings the player's difficulty back. A crash
or restart drops the override. A Colosseum or VR return to the field also clears it.

Values: 0 Easy, 1 Normal, 2 Hard, 3 Dynamic.

## The game's own Action runner (2026-11-27)

`RunActionOnLane(FName action, bool appendFence, uint8 lane)` at 0x141176A58 (Epic and Steam 1.005, identical bytes): the
function a vending-machine field action's press uses (lane 0x14, `objCmn_Prog20`). It queues the Action row on that lane,
which runs it on its next update. The helper checks the build exactly at UE4SS init (code reads only; details in
`src/action_runner.hpp`) and refuses any other build with the reason; `native-trace.txt` (beside `dlls`) records the check
and each run. Boss Rematch runs `actCmn_JumpToTitlB` with it once a rematch is Ready, so nothing is spawned in the world.

- `BossRematchNativeRunAction(comparison_index, number)` returns `true`, or `false, why`. The FName comes from Lua
  (`FName(name):GetComparisonIndex()`, number 0 for a name with no `_N` suffix). Game thread only: the lane's queue has no
  lock. It checks G and the lane registry `[G+0x170]` before the call, and guards the call.
- `BossRematchNativeActionStatus()` returns `"ok"` or why not, then the build's name (`epic-1.005`, `steam-1.005`) or nil.

`Build.ps1 -Test` also runs `tests/action_test.cpp`: the check over both exes' bytes (`tests/action_fixture.hpp`, read from
the files on disk).

## Loading a save from the field (2026-11-28, untested in the game)

So a rematch goes in and out with no title screen (owner, 2026-11-28). Found offline,
by reading the game's executables: the game's pause-menu controller has a tick
(0x140DCE338, both builds) that loads slot 000 from the field and restarts the world. The helper does the same two steps
with the Load menu's `keep = false` (the controller passes `true`, which carries the running EXP into the loaded save):
the slot into the save system, `LoadRequest(false)`; then, once `IsSaveBusy()` is false and the result byte is 1, the
world restart (`FlowFlag(6,1)`, `FlowFlag(0xB,1)`, `FireRestart()`, `F(0)`, `HidePause(controller, 0)`, the `+0x7E` flag,
`FieldReset(S)`). Every target is resolved from the tick's own bytes, which are checked exactly per build
(`src/field_load.hpp`; `tests/field_load_test.cpp` over both exes' bytes, `tests/field_fixture.hpp`).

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
- `BossRematchNativeStatus()` returns `"ok"` or why not (signature not found, or no difficulty manager yet), then the
  getter's address as hex, or `nil` if the signature wasn't found.

The functions refuse when the signature matches anything other than once, or when `G` is null. Every pointer is
checked before it is read or written.

The functions run on the thread that calls them. The writes are single bytes, so they need no lock. To match the game's
own writes, call Set and Clear from the game thread: from a hook callback or `ExecuteInGameThread`.

## Build

Run `Build.ps1`. It builds against pinned UE4SS v3.0.1 sources and an import library for the `UE4SS.dll` you run, and
prints the DLL's hash. The build runs at BelowNormal priority. The output is `build/native/Release/main.dll`. Each
build's hash differs because the compiler stamps it.

The machine's paths go in `tools/build-config.local.json`, which isn't in git. They're the same as Battle Meters'. The
comments at the top of `Build.ps1` list each one.

`Build.ps1 -Test` builds and runs `tests/scan_test.cpp`, which checks the signature scan over byte buffers. It needs only
CMake.

## Install

Put `main.dll` in `ue4ss/Mods/BossRematchNative/dlls/main.dll` and add an empty `enabled.txt` beside `dlls`, or add
`BossRematchNative : 1` to `mods.txt`. UE4SS starts every C++ mod before any Lua mod, so the load order doesn't matter.
