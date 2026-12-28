# Changelog: Boss Rematch

## 1.1.0

- **UE4SS is no longer needed.** The mod starts by itself, beside UE4SS or without it. The old version is switched off at the
  first start, and your settings are taken over.
- With reLink 2.1 or later, the mod can be switched off in Options > Mods, from the next start on. Without reLink it starts by itself as before.
  Switched off in the middle of a rematch, it still puts your saves back.
- **The game no longer freezes while your saves are copied.** Begin and Return to your game do that work in the background. The main menu can't open meanwhile.
- **The last picture of the memory no longer shows** for a few seconds after the loading screen of Return to your game: it stays up
  until the game says its world runs.
- With both the Epic and the Steam version on one PC, the saves of the one you are playing are used.
- The game's own loading can get stuck, rarely, on a black screen. The mod repairs that fault on game version 1.005.
- A failure while your saves are being put back can't leave some changed and some not checked: every copy is checked first.

## 1.0.5

- **Materia Guardian uses your own set-up.** The rematch ran on the flashback's own Cloud, with the few Materia and the
  gear he has in Chapter 1, instead of your level, gear and Materia. The game keeps a separate set of characters for
  the Nibelheim flashback, and uses yours there only once the story is finished; the memory came from a new game, so
  it lacked that mark. No other memory takes place in the flashback, and none of them changes. If your story isn't finished yet, Cloud also comes with your own level and gear, and Sephiroth at
  the level your save holds for him (19 in the Chapter 3 save we tried), so the fight is harder than before. Tested in the
  game on Steam: the same level, HP, MP, gear, Materia and gil as the player's save; fought, won, and every save file
  back byte for byte. Reported by a player.

## 1.0.4

- **Japanese.** The menu and its messages follow the game's text language (Options > Language Text & Audio). English
  is unchanged. Boss, chapter and difficulty names and the menu words the game has (Close, Back, Cancel, OK) come from
  the game in its own words, in any language; the rest of the Japanese is ours. A failure message keeps its technical
  reason in English, on a line of its own. `language = auto` in settings.txt; `en` or `ja` picks one.

## 1.0.3

- **Native helper on any game build.** The helper now finds the game code it needs (the difficulty override, the
  game's Action runner and the field load) by name, through the address map library, instead of a table of addresses
  for the two 1.005 builds. Checked offline on the five older Steam builds from January 2025 to November 2025, Steam
  1.005 and Epic 1.005: found on each, and on both 1.005 builds the same addresses as 1.0.2. Tested in the game on Epic and Steam 1.005. Helper 1.1.0.

## 1.0.2

- **Smoother rematches.** During a rematch the picture stuttered about once a second, in scenes and fights alike. The
  mod looked for the title screen once a second, and in the game each look held the game for 0.4 to 0.6 seconds.
  Looking only while no party was on screen was not enough: in the game the lookups went on through the memory. The
  mod now takes the title screen's menu and its "press any button" screen as the game makes them, and looks for each
  at most once per game session. Checked in the game: the once-a-second freeze is gone in scenes and fights, and
  game-thread stalls there fell from 200-270 to under 20 ms a second. 1.0.1 has the same lookups.
- **Voices after a rematch.** A player reported voice lines going missing at random. Chapter Select Plus found that a
  loading screen raised by a mod can leave the game's voice sound category silent. The mod now resets the game's sound
  categories once whenever its loading screen comes down, at Begin, Fight again, Return to your game and the title
  screen. Checked in the game (Reno and Rude with Fight again): voices played after each loading screen both before
  and after this change, so the reported problem was not reproduced; the reset runs at all three and changes nothing
  else we measured.
- **Black screen right at Begin.** The screen went black 0.7 to 2.1 seconds after you chose Begin, showing your own
  field in between. The black now goes up as the window closes. Checked in the game: black within half a second, with
  0.1 to 0.3 seconds of your field still showing first.
- **No glimpse of your own field at Lost Number.** Arriving at Lost Number from another area, the loading screen could
  lift onto your own field, half drawn, for about 10 seconds. It now stays up until the memory's area is drawn, its
  scene begins, or a minute passes. Checked in the game: no frame of your field in later Lost Number arrivals; each
  time the scene began before the longer wait was needed.
- **No Combat Simulator banners after a rematch.** After the first fight in a rematch, the game announced Combat
  Simulator Region Intel levels you had already unlocked, one banner after another (seen after Demon Gate, Lost
  Number and the opening fight before Reno and Rude), and in a memory set in a world region, World Intel entries you
  had already opened. A rematch took that progress from the boss's point in the
  story, including the enemy-encounter goals that open the Region Intel courses, which the game checks after every
  battle. It now keeps your own simulator, summon, intel, Chadley report and battle report progress, so nothing is
  announced again. Checked offline on every memory: only those flags change, and each keeps your value. Checked in
  the game: no banners after Demon Gate, Lost Number or Reno and Rude.
- **No freeze on Return to your game.** Putting your save files back froze the picture for 7 to 9 seconds before your
  game loaded. A loading screen now shows first, and the files go back in steps. Checked in the game: black within
  0.3 seconds of the window closing, then your own field.

## 1.0.1

- **Level 3 Limit Breaks kept.** A rematch took the flags that the Folio's level 3 Limit Break node sets from the
  boss's point in the story instead of from your save, so every character was capped at limit level 2. A rematch now
  keeps the level 3 Limit Breaks you have learned. Reported by roofusshinra on Nexus Mods. Checked in the game: Demon
  Gate relived from a level 70 save; Cloud's Limit list had Finishing Touch, and it could be used.
- **Camera on arrival.** Arriving at a fight's starting point sometimes left the camera pointing at the sky (Jenova
  Lifeclinger's memory). The camera now starts level, behind the party, facing the way they arrive. Checked in the
  game: 10 arrivals (Jenova Lifeclinger 8, Gi Nattak, Red Dragon), all level.
- **Title screen after a rematch.** After staying in a memory and leaving through System > Title Screen, the title's
  Continue named the rematch's own autosave. Continue loaded your own autosave, but not your newest save if that was
  in another slot. Your save files now go back before the title checks them, so Continue names and loads your newest
  save. Checked in the game with a manual save as the newest.

## 1.0.0

First release. Relive Memories at Chadley's machine: fight any of 27 story bosses again.

- **27 memories**, Chapter 1 to the finale: Materia Guardian, Midgardsormr, Rude and Elena (Mythril Mine), Mythril
  Golem, Terror of the Deep (Bottomswell), Roche (Junon), Jenova Emergent, Grasptropod, Custom Valkyrie, Gigatrice,
  Dyne, Anuran Suppressor (Palmer), Specimen H1024, Crimson Mare Mk. II (Scarlet), Gi Nattak, Forgotten Specimen (Lost
  Number), Galian Beast (Vincent), Roche (Nibelheim), Abzu, Rude and Elena, and Rufus and Darkstar (colosseum), Red
  Dragon, Reno and Rude, and Tseng and Elena (Temple), Demon Gate, Jenova Lifeclinger, Sephiroth Reborn. Each one was
  won in the game through the machine, with every save file put back afterwards.
- Pick a memory, where to begin (from the start, or a later phase with its HP %) and the difficulty (Easy, Normal or
  Dynamic, plus Hard once the save has finished the story).
- **Your own set-up.** A rematch starts from your newest save with only the boss's story grafted in: your levels,
  weapons, Materia and AP, Folio skills, items and gil are yours. Where the story fixes the party, the fight uses the
  story's members, each with your records.
- **Straight there and back.** Begin loads the memory without the title screen and, where the fight's starting point
  is known, places you there behind the loading screen. After the fight a window offers Fight again, Return to your
  game, or Stay here for now.
- **Practice only.** Every save file is copied aside before a rematch and put back on return, at the title screen, or
  at the next start if the game closed mid-rematch.
- **Lead-in fights shortened** where a boss ends a chain (the colosseum gauntlet before Abzu, the Turks before Rufus,
  H1024's lead-in): their enemies start with very low HP; prompts and scenes play as usual.
- **The finale.** Jenova Lifeclinger's and Sephiroth Reborn's memories play on through the rest of the finale, the
  ending and the credits, as the story does; there is no window mid-finale. Return with System > Title Screen.
- The rematch's difficulty is an in-memory override (BossRematchNative, a small UE4SS C++ helper); your own setting is
  never changed.
- With Chapter Select Plus installed, Relive Memories follows the shared Story Steps core's rules (no rematch while a
  step jump is pending); without it, the mod's own.
