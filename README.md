# Boss Rematch

A mod for FINAL FANTASY VII REBIRTH (PC). In the game it is **Relive Memories**, at Chadley's machine. You fight a
story boss again, from the start or from a later phase, with your own party set-up. Afterwards your saves are back
exactly as they were. Replaying story sections is a separate mod, Chapter Select Plus.

**Practice only: nothing you earn is kept.** EXP, AP, gil, items and everything else earned in a rematch are left
behind. Your save files return exactly as they were, even if the game closes mid-rematch: they are put back at the
next start.

Status: **1.1.0**, the first version that needs no UE4SS (1.0.0 was released on 2026-12-01). An AI (Claude) built it for the project's owner. All 27 story bosses on
the list have a memory that has been won in the game through the machine, with every save file put back afterwards.
Changes are in [CHANGELOG.md](CHANGELOG.md).

**Download:** [Nexus Mods](https://www.nexusmods.com/finalfantasy7rebirth/mods/2575) · **Video:** [the mod in action, and how we built it](https://www.youtube.com/watch?v=U3tkBzBaNrI)

## Install

1. Close the game and extract the release zip into the game folder (the one that contains `End`). It adds `End\Mods\BossRematch` and
   `End\Binaries\Win64\d3d9.dll`, a small file that starts our mods with the game. All our mods without UE4SS bring the same one.
2. **Updating from 1.0.5 or older**, which ran in UE4SS: return to your game first if a rematch is running. Extract over it and start
   the game. A message says that the old version is switched off now; close the game and start it again. That second start takes over
   your settings, so only after it delete `BossRematch` and `BossRematchNative` in `End\Binaries\Win64\ue4ss\Mods`. Left there, they do nothing.

With [reLink](https://www.nexusmods.com/finalfantasy7rebirth/mods/2635) 2.1 or later, Options > Mods can switch the mod off, from the next
start on. An older reLink doesn't stop it. To uninstall, return to your game, then delete `End\Mods\BossRematch`, and `d3d9.dll` too unless another
folder in `End\Mods` has a file ending in `.mod.dll`.

## How to use it

1. Once Chadley has shown you his combat simulator in the story, his little machine has an **Operate** prompt.
2. Relive Memories lists the chapters with bosses ready. Pick a chapter (and the boss, if it has more than one).
3. The start screen opens on **Begin**: from the start, at your own difficulty. To change either, pick **Start** (a
   later phase, each with its HP %) or **Difficulty** (Easy, Normal or Dynamic, plus Hard once your save has finished
   the story) first.
4. **Begin.** The mod copies every save file aside and takes you to the memory. Where a boss's starting point is known,
   you arrive right where the fight begins.
5. Fight. A later phase starts with the first hit: the boss's HP is set just under that phase's threshold.
6. Once the fight is over, choose **Fight again**, **Return to your game** (every save file is put back and your own
   game continues), or stay. You can always come back through the game's menu: System > Title Screen. Every save
   file is put back and the title screen stays, so you choose what to load.

**The finale.** Jenova Lifeclinger's and Sephiroth Reborn's memories play on through the rest of the finale, the
ending and the credits, as the story does, with no window in between: return with System > Title Screen. Jenova
Lifeclinger starts at the altar; walk on, crawl through the whispers, and the fight follows.

**Language.** The menu and its messages follow the game's text language (Options > Language Text & Audio): Japanese
or English. Boss, chapter and difficulty names and the menu words the game has (Close, Back, Cancel) are the game's
own, in any language; in other languages the rest is English. `language = en` (or `ja`) in
`End/Mods/BossRematch/settings.txt` picks one whatever the game's setting. A message about something that failed ends
with the reason in English, as a detail for a bug report.

**Compatibility.** UE4SS isn't needed; it can stay for other mods. Chapter Select Plus works alongside. Final Foliage (`FinalFoliage.asi`) crashed the game together with 1.0.5; we haven't tried it with 1.1.0. With Biome Randomizer on, the game crashed in both Jenova Lifeclinger fights we tried; with
it off, the fight and the finale ran cleanly. Until we know more, turn Biome Randomizer off for the finale's memories.
The mod finds the game code it needs by name, so it works on any build of the game; if it can't find
something, that part stays off and the mod says why.

**Known issues.**

- With Biome Randomizer on, the game crashed in both Jenova Lifeclinger fights we tried (above).

While a rematch runs, a copy of every save file waits in
`Documents\My Games\FINAL FANTASY VII REBIRTH\BossRematch-return`, with a README on putting it back by hand.

## How it works

- **Your exact set-up.** A rematch starts from a copy of your newest save. The mod grafts into it only the story and
  world state the boss needs, from a checkpoint save that stands before that boss. Everything that is yours (levels,
  weapons, Materia and its AP, Folio skills, items, gil, settings) stays yours. Where the story fixes the party, the
  fight uses the story's members, each with your records. In the Nibelheim flashback the game has a second set of
  character records; the memory sets the finished-game mark that makes it use yours.
- **Nothing kept.** Before anything changes, every save file is copied out and read back. The rematch then uses
  only the autosave slot. The return puts every file back and compares each one.
- **Difficulty.** The game has an in-memory difficulty override, used by its Colosseum. The rematch sets it, so your
  own setting and its file are never touched, and the return clears it.
- **Phases.** Each boss's phase thresholds come from its AI data, with separate Normal, Hard and Easy values.
- **Shortened lead-in fights.** Some bosses come at the end of a chain of fights: Abzu is the last match of the
  colosseum gauntlet, and Rufus follows the Turks. In those memories, every fight before the chosen boss starts with
  the enemies' HP very low, so a few hits clear it. The game's own prompts, scenes and transitions play as usual,
  and the chosen boss has its normal HP, difficulty and phase start.
- **Starting past a warm-up fight.** Jenova Emergent's memory starts after the Daemonic Entity fight in the ship's
  hold, right before Jenova (the owner's choice): the warm-up is skipped, not shortened.

[docs/HOW-WE-BUILT-IT.md](docs/HOW-WE-BUILT-IT.md) has the story, dead ends included.

## What's in this repository

- `BossRematch/`: the scripts (the machine's prompt, the menu, the rematch).
- `native/`: the DLL that runs them, on our Rebirth mod base: the save files, and the parts in the game's own code.
- `tools/`: the offline tools (save reader and map, the graft and its checkpoint packs, the boss list and phase
  decoder). Paths to your own game-data export, save collection and tools come from environment variables
  (`BR_TABLES`, `BR_SAVE_LIBRARY`, `BR_CORE_PARTY`, `BR_RETOC`, `BR_PAKS`).
- `data/`: the boss list (`bosses.json`), phase tables, and the save map.
- `tests/`: the offline tests (`python tests/machine/run_tests.py`).

Licence: MIT. No game files are included. The checkpoint packs are built from the developer's own saves and hold
only game state.
