# How we built Boss Rematch

Boss Rematch was built by an AI (Claude) for the project's owner, with the game itself as the test bench: a test
harness drives FINAL FANTASY VII REBIRTH (Epic 1.005) with the same inputs a player has, and every claim below was
either read from the game's data or code (📖) or tried in the running game (🧪). This page is the short story, dead
ends included.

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

**Chadley's machine.** 🧪 The first version spawned one of the game's vending-machine interaction points on the
machine. It worked, but a spawned point stays registered after it is destroyed, even through loads, and once took a
later Talk press: Dio's conversation at the Gold Saucer ran our row. So the mod spawns nothing now. It shows the HUD's
own field-action prompt with a button glyph on the machine, and reads the interact key itself. The menu is the game's
own message window, so the keyboard and pad keys are the game's.

**Getting there and back.** 📖🧪 There is no reflected call to load a save. Reading the game's code offline, we found
the tick the pause menu's Load uses: it loads slot 000 from the field and restarts the world. A small native helper
(BossRematchNative) does the same two steps. It finds that code, and the difficulty getter and the game's Action
runner, by name through the address map library, so it needs no table of addresses per game build. So Begin writes the graft into the autosave slot and loads it straight
from the field, with no trip to the title screen. After the fight a window offers **Fight again** (the graft is built
again and loaded), **Return to your game** (every file is put back and the player's own save loads the same way) or
**Stay here for now**. System > Title Screen also returns: every file is put back and the player stays at the title
menu, with no automatic Continue (owner, 2026-12-06: "Stay at the title screen"). The next start after a crash
returns too.

**Story steps and arrival points.** 📖🧪 Many fights don't start from a checkpoint save on their own: a scene has to
play, a trigger area has to be walked into, or the story has to be one step further. So each memory can carry a story
step, the game's own non-debug `ChangeChapter` row, which keeps the player's loadout, and an arrival point taken from
the game's tables and confirmed in the game: Red Dragon starts at the dragon room's door, Rufus beside Dio, Jenova
Lifeclinger at the altar after passing the box that wakes the finale's story manager.

**Shortened lead-ins.** 🧪 Abzu ends the colosseum gauntlet and Rufus follows the Turks. In those memories every fight
before the chosen boss starts with its enemies at very low HP. The game's own prompts and scenes still play. For the
Turks the HP is lowered in two steps, so the scene at Rude's 60 % still plays and the game counts the fight as won.

**Testing.** 🧪 All 27 memories were won in the game through the machine, each with every save file put back
afterwards. Forced closes and crashes in the middle of a rematch were put back at the next start. The two finale
memories play on through the rest of the finale, the ending and the credits, as the story does.

**Without UE4SS.** 🧪 Up to 1.0.5 players had to install UE4SS and our fix for it. Version 1.1.0 runs on a small library of our own, and the
scripts stayed Lua. In its first game test a load sometimes never finished: 6 of about 70, with the screen black for good. The game's loading
thread was waiting for a mesh whose two reads had both ended, but the step after them was never taken. It is a timing fault in the game's own code, and it
also came with our other new mods. The library now asks the game's own question once more, and the load goes on. After that change 11 ordinary
loads and 86 meshes delayed on purpose all finished.

## Bugs the game found for us

- **Esc in the field opens the game's Main Menu.** 🧪 Esc on our first screen closed our window, and then the game
  opened its Main Menu as soon as we unpaused. The fix keeps the game paused a moment longer and closes the Main
  Menu whenever it shows.
- **Quick pad taps were missed.** 🧪 The menu read the pad every 250 ms, and a tap lasts about 100 ms. Now the pad
  is read every 30 ms while the menu is open.
- **A save library entry was labelled with the wrong step.** 🧪 One "7410" save loaded at step 2000.
- **One press did two things.** 🧪 Our zone reached into the area where the game offers Chadley's Talk, and both use
  the same button: one press opened our menu, then Chadley's conversation once it closed. Across 8 machines the game
  offered Talk up to 2.25 m from Chadley and never from 2.36 m, so the Operate zone now starts 2.45 m from him (and ends
  3 m from the machine).
- **The glyph floated beside the machine.** 🧪 It was drawn over the stand spot, 1 m out. Now it sits on the machine.
- **One stand spot couldn't be reached.** 🧪 At Cosmo Canyon the ground in front of the machine stopped 1.6 m short of
  it. Measuring the zone from the machine fixed that too; we checked six locations.
