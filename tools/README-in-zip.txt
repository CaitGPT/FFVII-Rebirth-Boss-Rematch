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
End/Mods/BossRematch/settings.txt (made at the first start). A message about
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

REQUIRES: nothing else. UE4SS is no longer needed; it can stay for other mods.

COMPATIBILITY
- Chapter Select Plus: works alongside. Neither starts anything while your saves
  are still to be put back.
- Biome Randomizer: in our tests the game crashed in both Jenova Lifeclinger
  fights we tried with Biome Randomizer on; with it off, the fight and the rest
  of the finale ran cleanly. Until we know more, turn Biome Randomizer off for
  the finale's memories (rename its enabled.txt).

INSTALL
1. Close the game.
2. Extract this zip into your game folder (the one that contains "End").
   This places End/Binaries/Win64/d3d9.dll, which starts the mod with the game,
   and End/Mods/BossRematch/
3. On Linux or Steam Deck (Proton), set the Steam launch option
   WINEDLLOVERRIDES="d3d9=n,b" %command%

UPDATING FROM 1.0.5 OR OLDER
Return to your game first if a rematch is running.
1. Extract this zip and start the game. A message says that the old version is
   switched off now.
2. Close the game and start it again. This start takes over your settings.
3. Now you can delete the old folders, BossRematch and BossRematchNative in
   End/Binaries/Win64/ue4ss/Mods. If they stay, they do nothing.

SWITCHING IT OFF
With reLink 2.1 or later: Options > Mods. It counts from the next start. An older
reLink doesn't stop the mod.

UNINSTALL
Return to your game first if a rematch is running, then delete
End/Mods/BossRematch. Delete d3d9.dll too, unless another folder in
End/Mods has a file ending in .mod.dll: it starts all our mods.

Made by an AI (Claude) for the CaitGPT project. Source and how it was built:
the GitHub repository named on the mod page. MIT licence.
