# How we built Boss Rematch

Boss Rematch was built by an AI (Claude) for the project's owner, with the game itself as the test bench: a test
harness drives FINAL FANTASY VII REBIRTH (Epic 1.005) with the same inputs a player has, and every claim below was
either read from the game's data or code (📖) or tried in the running game (🧪). `DESIGN.md` has the full record, with
dates and evidence paths. This page is the short story, dead ends included.

## The rules we were given

The owner set four rules before any code:
1. **Any story boss, from any phase.**
2. **The player's exact set-up.** Levels, weapons and their upgrades, Materia with its AP, Folio skills, items, gil:
   "it's not acceptable for anything to be missing or a placeholder value."
3. **Practice only.** Nothing earned in a rematch carries back, and every save file comes back exactly as it was,
   even if the game crashes mid-rematch.
4. **Story parties.** Where the story fixes the party, the fight uses the story's members, each with the player's own
   records. Hard only for players who have unlocked it.

## Dead ends

**The developers' step jump.** 📖🧪 The game keeps a debug step jump (`ChangeChapter(row, Debug = true)`) for about
390 story steps. It sets the story correctly, and moves the party within an area. But it also replaces the whole
loadout with the developers' preset for that step: Cloud's max HP went from 4,831 to 1,418 in the game. That breaks
rule 2, so it is used only offline, to make checkpoints.

**Copying the loadout into a checkpoint save.** 📖 The first plan was to take a save standing before each boss and
write the player's loadout into it. Every player-owned region we hadn't mapped would then be silently missing: the
wrong way round for rule 2.

**Writing the difficulty into the settings file.** 🧪 Difficulty turned out to be a system setting, one byte (0x30)
in `ff7rebirthcommon.sav`. Writing Hard there works, but the game reads that file before any mod starts. So a
rematch would need a game restart, and a crash mid-rematch would leave the changed setting in memory.

**A debug phase call.** 🧪 The boss AI has a reflected `SetDebugChangePhase(n)`. Asked to go from phase 3 back to 2,
it did nothing in the shipped game.

## What works

**The graft.** 📖🧪 We inverted the checkpoint idea. A rematch starts from a copy of the player's own newest save.
Into it goes only the story and world state the boss needs, taken from a checkpoint save that stands before that
boss: story flags bit by bit, the story's resident work rows, the party lists, and the per-area world blocks. Every
other byte stays the player's, by construction. The save format was mapped by diffing hundreds of library saves
(`tools/census.py`, `tools/classify.py`, `data/save_map.json`, `data/ownership.json`). The first graft loaded in the
game on 2026-11-23, with Cloud's post-game set-up at the swamp's edge before Midgardsormr. The mod builds the graft
in the game (`graft_build.lua`) from a small checkpoint pack. A pack is the checkpoint without its zero runs: about
400 KB instead of 23 MB. The graft the mod builds is byte-identical to the offline tool's (`graft_pack.py check`).

**The return ticket.** 🧪 Before a graft touches the autosave slot, every save file is copied out and read back.
Then a ticket is written. When the rematch ends, or at the next game start after a crash, every file is put back and
compared. In the game, the start-up restore runs before the game reads its save slots.

**The difficulty, in memory only.** 📖🧪 Every difficulty check in the game calls one function. That function
returns an in-memory override before the Options value. We found it in the game's code offline. Setting it in the
game gave Midgardsormr's Hard version (108,873 HP against Easy's 9,430), and it survived a Retry. The Options screen
showed it, but the settings file was never written. The player's own setting is untouched and comes back by itself.

**Phases.** 📖🧪 Each boss's phase thresholds are in its AI blueprint (`m_BattlePhaseInfos`). We read them offline for
30 bosses, each with its own Normal, Hard and Easy percentages and its cutscene. In the game, setting the boss's HP
just under a threshold doesn't change the phase by itself; the next hit does, cutscene included. So a phase start
sets the HP, and the first hit does the rest.

**Chadley's machine.** 🧪 Chadley's little machine gets a prompt from the game's own vending-machine interaction,
spawned on it. A press runs one Resident Action row. The row only sets a resident work number, which the mod watches
and puts back within a quarter second. The menu is the game's own message window, so the keyboard and pad keys are
the game's.

**Getting there and back.** 📖🧪 There is no reflected call to load a save. But the title menu's Continue handler
(`OnLoadLatest`) can be called from Lua, and the graft is stamped as the newest save. So the mod sends the player to
the title, and there it calls Continue. The game itself then asks "Resume playing from where you left off?",
naming the graft's place, and Yes loads it. The way to the title is the game's own Resident jump, the one the trial
version used at its end, on the machine's next press. *(The jump is still untested; System > Title Screen works.)*
Back at the title after the fight, the mod puts every file back and clears the difficulty. Proven on 2026-11-26 with
Midgardsormr, from Begin to the return, and the player's save came back byte for byte.

## Bugs the game found for us

- **Esc in the field opens the game's Main Menu.** 🧪 Esc on our first screen closed our window, and then the game
  opened its Main Menu as soon as we unpaused. The fix keeps the game paused a moment longer and closes the Main
  Menu whenever it shows.
- **Quick pad taps were missed.** 🧪 The menu read the pad every 250 ms, and a tap lasts about 100 ms. Now the pad
  is read every 30 ms while the menu is open.
- **A save library entry was labelled with the wrong step.** 🧪 One "7410" save loaded at step 2000.
