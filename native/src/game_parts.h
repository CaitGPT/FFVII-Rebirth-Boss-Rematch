// The three things Boss Rematch does in the game's own code: play another difficulty, run one of the game's Actions, and load
// a save from the field. What the UE4SS helper offered to Lua as BossRematchNative*, as plain functions.
#pragma once
#include <rb.h>
#include <string>

namespace GameParts {

struct Answer {                         // ok, or why not
    bool ok = true;
    std::string why;
    explicit operator bool() const { return ok; }
};

void Search();                          // in the mod's `search`. A part that isn't found stays off; the others work on

// The rest: the game's thread only.
struct DifficultyState {
    bool known = false;                 // false: `why` says why, and the rest means nothing
    std::string why;
    bool override_set = false;
    int override_value = 0;             // the raw byte; means something only while override_set
    int options_value = -1;             // the player's own choice in Options; -1: not readable
    int forced_hard = -1;               // 1 when the player's own Hard is on (then the game plays Hard whatever Options says); -1: not readable
};
Answer DifficultyStatus();              // also not ok while the game has no difficulty manager yet
Answer SetDifficulty(int value);        // 0 Easy, 1 Normal, 2 Hard, 3 Dynamic. In memory only; the player's choice isn't touched
Answer ClearDifficulty();
DifficultyState Difficulty();

Answer ActionStatus();
Answer RunAction(rb::Name row);         // queues the row on the vending machine's lane, as its press does

enum class Load { Idle, Loading, Restarted, Failed };
Answer FieldLoadStatus();
Answer FieldLoad(int slot);             // asks the game to load the slot from where the player is; then FieldLoadTick until it ends
Load FieldLoadTick(std::string* why);
std::string FieldLoadProbe();           // one line of what the field load would read, for a log

}  // namespace GameParts
