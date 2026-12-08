Boss Rematch for FINAL FANTASY VII REBIRTH - v{version}
=======================================================

Relive Memories at Chadley's machine: fight any of 27 story bosses again, from the
start or from a later phase, with your own party set-up.

PRACTICE ONLY: NOTHING YOU EARN IS KEPT. EXP, AP, gil, items and everything else
earned in a rematch are left behind. Every save file is copied aside before a
rematch and put back when you return, or at the next start if the game closed
mid-rematch.

HOW TO USE
1. Once Chadley has shown you his combat simulator in the story, his little
   machine has an "Operate" prompt.
2. Pick a chapter and a boss, where to begin (from the start, or a later phase
   with its HP %) and the difficulty. Hard is offered once your save has finished
   the story. Save first: as when you quit to the title, progress since your last
   save is not kept.
3. Begin. The memory loads straight away. Where the fight's starting point is
   known, you arrive there; otherwise play on from the story's own place (some
   fights start with a scene, a walk or a prompt, as in the story).
4. After the fight: Fight again, Return to your game (your saves are put back and
   your own game loads), or Stay here for now. You can always return with the
   game's menu: System > Title Screen.
Where the story fixes the party, the fight uses the story's members, each with
your own levels, gear and Materia. Your own difficulty setting is never changed.

LANGUAGE
The menu follows the game's text language (Options > Language Text & Audio):
Japanese or English. Boss, chapter and difficulty names are the game's own in
any language. To choose, set language = en (or ja) in
End/Binaries/Win64/ue4ss/Mods/BossRematch/settings.txt. A message about
something that failed ends with the reason in English, for a bug report.

THE FINALE
Jenova Lifeclinger and Sephiroth Reborn play on through the rest of the finale,
the ending and the credits, as the story does, with no window in between. Return
with System > Title Screen whenever you like (after the credits the game opens
its menu by itself). Jenova Lifeclinger starts at the altar: walk on, crawl
through the whispers (hold both crawl buttons), and the fight follows.

While a rematch runs, copies of your save files wait in
  Documents\My Games\FINAL FANTASY VII REBIRTH\BossRematch-return
with a README on putting them back by hand, in case the mod is removed mid-rematch.

REQUIRES: game version 1.005 (tested on the Epic Games Store version) and
RE-UE4SS FF7R (UE4SS 3.0.1) with a fix for 1.005, such as our UE4SS 1.005 Fix:
  https://www.nexusmods.com/finalfantasy7rebirth/mods/2521

COMPATIBILITY
- Chapter Select Plus: works alongside. With both installed, Relive Memories
  follows their shared Story Steps core's rules.
- Biome Randomizer: in our tests the game crashed in both Jenova Lifeclinger
  fights we tried with Biome Randomizer on; with it off, the fight and the rest
  of the finale ran cleanly. Until we know more, turn Biome Randomizer off for
  the finale's memories (rename its enabled.txt).
- Final Foliage (FinalFoliage.asi): not compatible for now. With both
  installed, the game crashes, usually before the title screen. Move
  FinalFoliage.asi out of End/Binaries/Win64 to use this mod.
- Don't use UE4SS hot reload (Ctrl+R): it crashes this game.

INSTALL
1. Close the game.
2. Extract this zip into your game folder (the one that contains "End").
   This places End/Binaries/Win64/ue4ss/Mods/BossRematch/ and BossRematchNative/
3. If End/Binaries/Win64/ue4ss/Mods/mods.txt lists either with ": 0", change it
   to 1. Otherwise the included enabled.txt files turn them on.

UNINSTALL
Return to your game first if a rematch is running, then delete both folders.

Made by an AI (Claude) for the CaitGPT project. Source and how it was built:
the GitHub repository named on the mod page. MIT licence.
