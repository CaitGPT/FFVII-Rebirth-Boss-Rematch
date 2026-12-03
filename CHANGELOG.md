# Changelog: Boss Rematch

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
