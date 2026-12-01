"""Build data/bosses.json: every story boss with its checkpoint step, location, party and phases.

    python tools/bosses.py [--party-setup <core data/party_setup.tsv>]

Inputs (read only):
- the BOSSES table below: which step row each boss follows and which AI blueprints are its fighters (matched by the
  rows' developer labels, the boss's area in BattleCharaSpec and the phase cutscene names);
- data/boss_phases.json (tools/phases.py): the phase table of each AI blueprint, from the game's containers;
- the core's data/party_setup.tsv: the step's party action; the area's Action.csv names the PartyEntry row, whose
  PlayerTable/PartyStatus give the members (1 = active, 5 = reserve, 3 = not yet joined, 2 and 4 = away from the party at that point);
- the vanilla DataTable export (BattleCharaSpec names, PartyEntry, Action).

How a phase can be started (field `start`):
- "hp": the AI changes phase when the boss's HP falls under HPPercent (HpPercent_Heard on Hard, HpPercent_Easy on
  Easy; -1 = the Normal value). Setting the boss's HP just under it (UEndBattleAPI SetHPPercent) lets the boss's own
  reaction and cutscene run. Proven for Midgardsormr's phases 2 and 3 (2026-11-21).
- "manual": bUseManualPhaseChange: the AI asks for the change itself (RequestManualPhaseChange) after an event, the
  HP only sets a limit. Mid-fight start needs AEndAIControllerBossBase.SetDebugChangePhase(N) (untried) or the event.
- "territory": a separate fight joined by cutscenes (Jenova Lifeclinger, the finale): start from the step or debug row.
"""
from __future__ import annotations
import os

import argparse
import csv
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
EXPORT = Path(os.environ.get("BR_TABLES", r"exports\Input"))
# The core's main checkout (the Story-Steps clone moved to a branch without this table, 2026-12-01).
CORE_PARTY = Path(os.environ.get("BR_CORE_PARTY", r"..\story-steps-core\data\party_setup.tsv"))

# name, chapter, step row(s), area, AI blueprints (fighters), checkpoint (library save id), notes
BOSSES = [
    ("Materia Guardian", 1, ["Chapt_0001_070"], "2660-NIBLM", ["EB2000_00_MateriaKeeper_Standard_AIBP"], "7950a98fc006",
     "Nibelheim flashback (Mt. Nibel reactor); Cloud and Sephiroth; checkpoint made 2026-11-26 by a step jump from 038ffefe7352 (1010) and a harness save at Start_Chapt_0001_070; the fight arms only after the boss door (obl2660_Door_BossInBefore, step 1071), then obl2660_Box_Boss01"),
    ("Midgardsormr", 2, ["Chapt_0002_180"], "1220-SWAMP", ["EB2010_00_MidgarZolom_Standard_AIBP"], "63bb0dc943f5",
     "proven: graft v3, fight, return (2026-11-23)"),
    ("Rude and Elena (Mythril Mine)", 3, ["Chapt_0003_040"], "1230-MYTHM",
     ["EB0005_03_Rude_MythrilMine_AIBP", "EB2020_00_Elena_MythrilMine_AIBP"], "1b2faafd7532",
     "proven: graft v3, fight, return (2026-11-23); the story ends it at 1 HP (staggered)"),
    ("Mythril Golem", 3, ["Chapt_0003_080"], "1230-MYTHM", ["EB2030_00_MythrilGolem_Standard_AIBP"], "bac5fe36bf6d", "checkpoint made 2026-11-26: step jump from 3040 + test teleport to the start point, game save"),
    ("Terror of the Deep (Bottomswell)", 4, ["Chapt_0004_080"], "1310-JNONV", ["EB2040_00_BottomSwell_Standard_AIBP"],
     "097e752bb932", "row number 080, step 4025; checkpoint made 2026-11-26 by Chapter Select Plus on the fixed row (core 736f12b): Yuffie at the boat, the cutscene plays"),
    ("Roche (Junon)", 4, ["Chapt_0004_660"], "1300-JUNOA", ["EN0007_01_Soldier3rd_Locche_AIBP"], "5b6f0b4b2b8d",
     "the Junon facility boss is Roche (deep review 2026-11-27: no Roche battle outside 1350-JNONT and 2600-NIBLA, so the old 'Roche (Junon outskirts)' entry was this fight; merged, owner 2026-11-27); prompt start at the boss-room lever, Cloud alone; no phase table found; checkpoint: CSP's vetted save at 4660 (2026-11-27)"),
    ("Jenova Emergent", 5, ["Chapt_0005_080"], "1360-FERRY", ["EB2050_00_JenovaBirth_Standard_AIBP"], "d170a21162e7",
     "cargo ship; EB2051 JenovaBirthP2 is the second form; checkpoint: CSP's vetted save at 5080 (2026-11-27); the fight "
     "starts after a ~70 m walk through two boxes (EV_JUNOE_8210), which sets Cloud, Barret, Tifa (party_Ch05_040). "
     "Before it stands a Daemonic Entity lead-in fight in the hold's container aisle (after box ShipHold_03, then the "
     "aisle at _04). Owner 2026-11-28: \"Start Jenova after the warm up fight\": the checkpoint is to be remade just "
     "past the lead-in, right before Jenova's box (one making-run; test tools such as the Entities' HP set low are for "
     "making the checkpoint only), so the rematch starts there and skips the lead-in; turn 25: made library d57d37e8f661 past the warm-up (Entities' HP set to 1 % in the making-run; objective 'To Catch a Fiend', 5080); the boss's trigger from there not found yet (boxes _05, _06 and the objective point start nothing): the memory kept db81130e8497 until it is; 2026-11-30: CSP's d170a21162e7 (5080 as the jump leaves it, reload check passed; Yuffie, Aerith and Red XIII where the story has them; db81130e8497 had lost them) is the checkpoint, to try: walk the control room, ControlRoomCorridor_01, then EngineRoom_01"),
    ("Grasptropod", 6, ["Chapt_0006_0600"], "2110-COSTT", ["EB2060_00_CatchMech_Standard_AIBP"], "d38a22281724",
     "Hojo's beach show at Costa del Sol; step row is a developer row (6600); turn 8: the in-place jump to 6600 works but "
     "walking up to Hojo starts a scene that freezes (no pawn); owner 2026-11-29: \"try from an earlier step, its basically "
     "all cutscenes anyway\": checkpoint d38a22281724 (CSP's verified 6411 round 3, core b3d5210 with post_flags, "
     "2026-11-27 09:05; Aerith's part, TifaRoom) plus the story step Chapt_0006_0500 (before the fashion show), so the "
     "game's own chain runs AerithPart, ev_costa_0510, HojoArtifice, ev_costa_0600 into the fight (to try, turn 28)"),
    ("Custom Valkyrie", 7, ["Chapt_0007_090"], "2250-CORLM", ["EB2070_00_HeliGunnerCustom_Standard_AIBP"], "b6ff6c91d7d2",
     "checkpoint made 2026-11-26: core jump from 7000 (Aerith and Red XIII moved to Cloud in memory), harness save"),
    ("Gigatrice", 7, ["Chapt_0007_350"], "2250-CORLM", ["EB2080_00_Gigatolis_Standard_AIBP"], "c40c447470cf", "checkpoint made 2026-11-26: core jump from 7000 (unvetted gather: Tifa and Barret moved to Yuffie in memory), harness save"),
    ("Dyne", 8, ["Chapt_0008_600"], "2360-UNDRS", ["EB2090_00_Dyne_Standard_AIBP"], "409e64e2ca73",
     "Cloud and Barret; checkpoint (to try, turn 28): CSP's slot-10 save after its core jump to 8600 (just before Dyne's hut, 2026-11-28 15:00, Evidence-20261128f, pawn 1803, 39467, 3500)"),
    ("Anuran Suppressor (Palmer)", 8, ["Chapt_0008_610"], "2360-UNDRS", ["EB2100_00_PalmerMech_Standard_AIBP"], "ebfdd6e35693",
     ""),
    ("Specimen H1024", 9, ["Chapt_0009_420"], "2420-GONGM", ["EB2110_00_BiologicalBoss_Standard_AIBP"], "47059403f500",
     "Cloud's part of the old reactor; checkpoint: CSP chapter-reset save at 9_420 (vet3, 2026-11-28); turn 25: won on Easy (an Amalgam fight first, then obl2420_Box_BOWBoss starts the boss)"),
    ("Crimson Mare Mk. II (Scarlet)", 9, ["Chapt_0009_630"], "2420-GONGM",
     ["EB2120_00_ScrMagArmorCustom_Standard_AIBP"], "bedafb6a24ef", "Tifa's part; the step row is a developer row; checkpoint (to try, turn 28): CSP's slot-10 save after its core jump to 9_620 (9620, after coming out above ground, 2026-11-29 21:33), plus the story step Chapt_0009_630 (before the mako pool)"),
    ("Gi Nattak", 10, ["Chapt_0010_280"], "2550-GIZOK", ["EB2140_00_GiNattak_Standard_AIBP"], "4eb025c9b1b5",
     "phase 3 tag 'Doom'; checkpoint: CSP chapter-reset save at 10_270 (vet3, 2026-11-28); turn 25: 10_270 puts Red XIII at the gate puzzles (The Third Gate, Find a way across, The Broken Hook), not at the boss: needs a checkpoint at 10_280"),
    ("Forgotten Specimen (Lost Number)", 11, ["Chapt_0011_545_Debug"], "2650-NIBLS",
     ["EB2150_00_LostNumber_Standard_AIBP"], "c582a01536bf", "the only row before it is a developer row; turn 24 (2026-11-28): a cross-chapter core jump from the Ch12 save (library 7d4c54920058) places Cait Sith, Aerith and Barret at the B2 vault door, but the battle box obl2650_Box_LostnumberBattle then hangs on a scripted camera with no pawn: needs a checkpoint made after a chapter reset (CSP's location jump); checkpoint c582a01536bf (turn 25): the core's same-chapter jump from CSP's 11_550 save 0c5f02847aed (core said not_ready at stage=ready, set-up right: Cait Sith leading, Aerith and Barret at the vault door); stepping into obl2650_Box_LostnumberBattle starts the fight"),
    ("Galian Beast (Vincent)", 11, ["Chapt_0011_560"], "2650-NIBLS", ["EB2160_00_VincentValentine_Standard_AIBP"],
     "0c5f02847aed", "checkpoint row: Chapt_0011_550 (Cloud rejoined), as 11_560 arrives in the fight itself (CSP); the turn-24 cross-chapter save (library eb066ccb5856) is untried and made the same unusable way as Lost Number's; checkpoint: CSP chapter-reset save at 11_550 (vet3, 2026-11-28); turn 25: from 0c5f02847aed Cloud is at the terminal search (Step160), several scenes before Vincent: needs a later checkpoint"),
    ("Roche (Nibelheim)", 11, ["Chapt_0011_800"], "2600-NIBLA", ["EN0007_02_Soldier3rd_LoccheSEnd2_AIBP"], "cda4f87d1eae", "turn 24 (2026-11-28): a cross-chapter core jump from the Ch12 save (library e1f797aaa4d4) puts Cloud alone at the manor gate, but walking toward the village starts a scene that hangs ('Skipping', no pawn, 3+ min): needs a checkpoint made after a chapter reset; checkpoint: CSP chapter-reset save at 11_800 (vet3, 2026-11-28); turn 25: won on Easy (walking from the gate toward the village starts it)"),
    ("Abzu (colosseum)", 12, ["Chapt_0012_138debug1"], "2350-GOLDS", ["EB0007_10_Aps_ColosseumEnd2_AIBP"], "5f344d74840c",
     "colosseum rows are developer rows ('boss team only'); checkpoint made 2026-11-26 from real play: the Tifa 12130 save at the colosseum entrance (raw ChangeChapter to Chapt_0012_130 from ebaf38a7469d); the counter's Yes starts the gauntlet, Aps is its 4th match (lead-ins shortened)"),
    ("Rude and Elena (colosseum)", 12, ["Chapt_0012_138debug2"], "2350-GOLDS", ["EB0005_04_Rude_Colosseum_AIBP"],
     "25982146ee21", "Elena's colosseum AI has no phase table; checkpoint made 2026-11-26 from real play: saved in the arena after the Aps win; talk to Dio, Yes"),
    ("Rufus and Darkstar (colosseum)", 12, ["Chapt_0012_138debug3"], "2350-GOLDS", ["EB0016_00_Rufus_Standard_AIBP"],
     "25982146ee21", "checkpoint (to try, turn 28): the Turks checkpoint; Rufus follows the Turks' end by himself "
     "(EV_GOLDE_8800, Cloud alone); the Turks are shortened in steps (59 %, then 1 %) so Rude's 60 % change plays"),
    ("Red Dragon", 13, ["Chapt_0013_180"], "3110-TEMPL", ["EB2170_00_RedDragon_Standard_AIBP"], "ab95f1c98354", "checkpoint: CSP chapter-reset save at 13_180 (vet3, 2026-11-28)"),
    ("Reno and Rude (Temple)", 13, ["Chapt_0013_265"], "3110-TEMPL",
     ["EB0003_00_Reno_Standard_AIBP", "EB0005_05_Rude_Temple_AIBP"], "cfbda2c0e672", "EM mines EB0004: decoded 21 %, doubtful; checkpoint: CSP chapter-reset save at 13_265 (vet3, 2026-11-28); turn 25: won on Easy (the fight starts at the 13_268 start point, about 23 m on)"),
    ("Tseng and Elena (Temple)", 13, ["Chapt_0013_285"], "3110-TEMPL", ["EB2020_03_Elena_Temple_AIBP"], "c4d45464cebc", "; checkpoint: CSP chapter-reset save at 13_282 (vet3, 2026-11-28); turn 25: 13_282 stands at Aerith's lifestream puzzle (Harness the lifestream), so the checkpoint moves to CSP's 13_285 save c4d45464cebc (untried)"),
    ("Demon Gate", 13, ["Chapt_0013_440"], "3110-TEMPL", ["EB2180_00_DemonsGate_Standard_AIBP"], "b1ce35794039",
     "spec has P1/P2 rows (Phase2); the AI's decoded table (0 %) looks spurious: measure live; checkpoint: CSP chapter-reset save at 13_440 (vet3, 2026-11-28); turn 25: won on Easy from b1ce35794039 (the walk to the objective starts it)"),
    ("Jenova Lifeclinger", 14, ["Chapt_0014_060"], "3120-CAPTL", ["EB2200_00_JenovaLife_Standard_AIBP"], "32231293cd18",
     "final battle part 1; spec rows P1, P3, P4, P5; developer rows only; checkpoint (to try, turn 28): CSP's slot-10 save after its core jump to 14_040 (14400, the reunioned world, 2026-11-30 00:36); CSP's 14_050 jump was held (party far)"),
    ("Sephiroth Reborn", 14, ["Chapt_0014_065_Debug"], "3120-CAPTL",
     ["EB2210_00_BizarroSephiroth_Standard_P2FA_AIBP"], "32231293cd18", "final battle; developer rows only; checkpoint as Lifeclinger (to try, turn 28)"),
]


def load_csv(path: Path) -> list[dict]:
    return list(csv.DictReader(open(path, encoding="utf-8")))


def party_members(area: str, action: str) -> dict | None:
    act_file = EXPORT / "Field" / area / "Action.csv"
    if not action or not act_file.exists():
        return None
    party_id = None
    for row in csv.reader(open(act_file, encoding="utf-8")):
        if len(row) > 3 and row[1] == action:
            party_id = row[3]
            break
    if not party_id:
        return None
    table = list(csv.reader(open(EXPORT / "Resident" / "PartyEntry.csv", encoding="utf-8")))
    header = table[0]

    def arr(row, name):  # an array column and the numbered columns after it (DictReader would merge those)
        i = header.index(name)
        j = i + 1
        while j < len(header) and header[j].isdigit():
            j += 1
        return row[i:j]

    for row in table[1:]:
        if row[1] == party_id:
            players = arr(row, "PlayerTable_Array")
            status = arr(row, "PartyStatus_Array")
            pairs = [(p, s) for p, s in zip(players, status) if p]
            players, status = [p for p, _ in pairs], [s for _, s in pairs]
            meaning = {"1": "active", "5": "reserve", "3": "not_joined", "2": "away", "4": "away_4"}  # 2, 4: not with the party at that point (4 seen on the cargo ship)
            return {"party_entry": party_id,
                    "members": {p.replace("pt_", ""): meaning.get(s, s) for p, s in zip(players, status)}}
    return {"party_entry": party_id, "members": None}


# The party in the fight itself, where the fight's own cutscene sets one other than the step row's (deep review
# 2026-11-27, work/fights-ch4-8.md and fights-ch9-11.md): a PartyEntry row id. The rematch must not set the step row's
# party after the graft loads; the cutscene sets this one.
FIGHT_PARTY = {
    "Jenova Emergent": "party_Ch05_040",   # EV_JUNOE_8210 sets Cloud, Barret, Tifa (the step row has 030)
    "Dyne": "party_Ch08_150",              # Barret alone
    "Roche (Nibelheim)": "party_Ch11_060", # Cloud alone
}


def party_by_entry(party_id: str) -> dict:
    table = list(csv.reader(open(EXPORT / "Resident" / "PartyEntry.csv", encoding="utf-8")))
    header = table[0]

    def arr(row, name):
        i = header.index(name)
        j = i + 1
        while j < len(header) and header[j].isdigit():
            j += 1
        return row[i:j]

    meaning = {"1": "active", "5": "reserve", "3": "not_joined", "2": "away", "4": "away_4"}
    for row in table[1:]:
        if row[1] == party_id:
            pairs = [(pl, s) for pl, s in zip(arr(row, "PlayerTable_Array"), arr(row, "PartyStatus_Array")) if pl]
            return {"party_entry": party_id, "members": {pl.replace("pt_", ""): meaning.get(s, s) for pl, s in pairs}}
    raise SystemExit(f"FIGHT_PARTY: no PartyEntry row {party_id}")


def start_kind(p: dict) -> str:
    return "manual" if p.get("bUseManualPhaseChange") else "hp"


# Where the party is placed once the graft has loaded (owner, 2026-11-28: arrive at the fight, not a walk or a puzzle
# away from it): x, y, z (the floor there) and yaw, in the area's own coordinates. Only points a game turn has shown to
# start the fight (or to stand at the thing that starts it); the rest walk from the checkpoint until one is found.
ARRIVE = {
    # Turn 25 (2026-11-28): a test teleport here, out of combat, started the fight at once.
    "Reno and Rude (Temple)": {"x": -30280, "y": -135861, "z": -7211, "yaw": 90},
    "Forgotten Specimen (Lost Number)": {"x": -29558, "y": -233407, "z": 165},  # in obl2650_Box_LostnumberBattle
    "Demon Gate": {"x": -61026, "y": -212138, "z": -18650},  # turn 26: the objective point itself overshoots the start
    # Turns 21-22: at the boss room's lever, facing it; the player holds Operate (the fight's own start). Turn 26: the
    # floor there streams in a few seconds after the load (rematch_run re-places the party until it stands).
    "Roche (Junon)": {"x": -122612, "y": 32296, "z": 6320, "yaw": 270},
    # Turn 27 (2026-11-29): at the dragon room's door (obl3110_Snap_RedDragon_Door), facing it; the player presses
    # Open and the fight starts about 6 s later. Teleporting past the door starts nothing.
    "Red Dragon": {"x": -33291, "y": -70683, "z": -2225, "yaw": 270},
    # Turn 27: Start_Chapt_0010_280 (after the story step below), on the steps up to the arena, facing it; the game sets
    # the step but leaves the party at the 10_270 gate. Walking a few metres toward the arena starts the scene and the
    # fight.
    "Gi Nattak": {"x": -154769, "y": 54230, "z": -47500, "yaw": 214},
    # Turn 28 (2026-11-30), to confirm by a rematch: after the 6500 story step the party stands in Tifa's room, ~190 m
    # (indoors, no route) from the lifeguard. A test teleport here (the hotel lobby by the beach exit) and a few metres
    # toward the beach brought "Head to the beach in these clothes?": Yes plays the fashion show and Hojo's stage, then
    # the team pick (aim at a team, hold Y) and Grasptropod's fight.
    "Grasptropod": {"x": 219861, "y": -111060, "z": 1091, "yaw": 270},
    # Turn 28, to confirm by a rematch: where npc_approach stopped facing the Colosseum Receptionist (Talk shown; Yes to
    # "Participate in the match?" ran the shortened gauntlet to Aps, won).
    "Abzu (colosseum)": {"x": 30176, "y": -22438, "z": 51282, "yaw": 251},  # turn 28: yaw 180 gave no Talk
    # Turn 28: from 13285 (no story step) the party loads ~7 m north of the temple door before the terrace; at the door
    # (Open prompt) the player presses Open and the fight starts ~7 s later (won on Easy). 13_286 is no help: it hides
    # the floor behind and Tseng's scene never starts. (Teleports into the 2470 box start nothing.)
    "Tseng and Elena (Temple)": {"x": -30290, "y": -132702, "z": -38835, "yaw": 270},
    # Turn 28: from d170a21162e7 (the graft stands beside ShipHold_06, past the warm-up) a test teleport to here and a
    # few metres east into obl1360_Box_EngineRoom_01 played EV_JUNOE_8210 and cut to Jenova's fight (won on Easy).
    # Turn 28 recheck: placed here (before EngineRoom_01) nothing started; the corridor box must fire first, and being
    # placed inside it does. The player then walks ~35 m east into the engine room.
    "Jenova Emergent": {"x": 22045, "y": 2570, "z": -2320, "yaw": 0},
    # Turn 28: from 11800 the party stands at the Shinra Manor gate; obl2600_Box_village_exit (-24224, -220352) plays
    # cinema 2730 and starts Roche's fight (won; the after-fight story scene runs ~9 min unskipped). 6 m before it,
    # facing it: to confirm by a rematch.
    "Roche (Nibelheim)": {"x": -24362, "y": -220934, "z": 5600, "yaw": 77},
    # Turn 28: from 8600 Barret goes on alone through the scrapyard (no route through it); at Dyne's door
    # (obl2360_Smoothing_DyneDoor, facing obl2360_APoint_DyneDoor) the field action Check plays the door scene and
    # EV_GOLDE_8010 and starts the fight (won on Easy). No arrival point: the door's Check is switched on only by the
    # gate scene (cinema 3650, ~21 m from the checkpoint) that sends Barret on alone, so the player walks the gate and
    # the scrapyard (~60 m) to the door (-1937, 45085), facing it.
    # Turn 28: from 8610 (the party without Barret, ~76 m away) obl2360_Box_Cinema_2180 (2162, 38858) plays the
    # Riot Control Mechanism scene and starts the fight (won on Easy). 6 m before it, facing it: to confirm.
    "Anuran Suppressor (Palmer)": {"x": 1649, "y": 39169, "z": 3600, "yaw": 329},
    # Turn 28: from 9420 a few metres out of the reactor door obl2420_Box_AppearanceScarlet starts a lead-in fight (not
    # the boss); then obl2420_Box_BowBoss (130388, 331727) starts H1024 (won on Easy; reached by a test teleport here
    # and a walk north). No arrival point: placed before BowBoss (recheck) nothing starts without the lead-in first, and
    # the lead-in's box is a few metres from where the checkpoint loads; the lead-in is shortened (build_memories).
    # Turn 28: the colosseum Turks checkpoint stands ~9 m from Dio in the arena; his Talk asks "Fight the Turks?" (Yes:
    # Left, Enter). Rufus won after the staged Turks shortening (59 %, then 1 %). At Dio, facing him: to confirm.
    "Rufus and Darkstar (colosseum)": {"x": 22605, "y": -18521, "z": 50780, "yaw": 144},
    "Rude and Elena (colosseum)": {"x": 22605, "y": -18521, "z": 50780, "yaw": 144},
    # Turn 28 (with the owner): the 9_630 chapter manager waits for the zipline's start (obl2420_Gmk_SampleZipline_1,
    # its StartVolume ~(145283, 321434, 5880), on the platform above the reactor), then Box_Join beside it: the Join
    # cinema starts the fight. 9_630 itself leaves the party at the pool below. On the platform: walk onto the zipline's
    # blue floor marker (not the one by the stairs, that is the ladder), Terrain Action, the ride, the fight (won).
    "Crimson Mare Mk. II (Scarlet)": {"x": 145170, "y": 321406, "z": 5880, "yaw": 108},
    # Turn 29: from 14_050 (the story row; 14_060, the developer row, crashed after the fight 4 of 4) the graft leaves
    # Cloud at the 14_040 start, ~400 m away. 14_050 (AssignStateChange) sets the story manager to Story_In_Alter_Start,
    # which waits for obl3120_box_LastShop (36359, -235927, ~120 m north-west of the altar): the via point. Then
    # obl3120_box_7280_Play (46431, -243175) starts the whispers' walk (7281-7288), obl3120_box_7290_Play (51652,
    # -243381) the crawl (harness crawl, Ctrl+Shift), and on standing up scg3120_BossBattle_Trigger8510 plays 8510: the
    # scenes and the fight. Arrival: the game's own snap-save point before box 7280, ~7 m west of it, facing east.
    "Jenova Lifeclinger": {"x": 45754, "y": -243196, "z": -29150, "yaw": 0,
                           "via": {"x": 36359, "y": -235927, "z": -29600}},
}

# A checkpoint that stands scenes or puzzles before its fight (the save can't be made later: the next row starts the
# fight, or the area won't save): once the graft has loaded, the game's own ChangeChapter moves the story to this row
# of the same chapter (rematch_run's "step"). Rows a game turn has shown to work, or one marked for the next turn to try.
STEP_AFTER = {
    # To try (turn 28): from the 6411 checkpoint, the row before the fashion show; Hojo's show and the fight should follow
    # as cutscenes (owner, 2026-11-29). If it freezes like 6600 did, the next try is the 6411 graft with no step.
    "Grasptropod": "Chapt_0006_0500",
    # To try (turn 28): CSP's 9620 save, then the developer row before the mako pool.
    "Crimson Mare Mk. II (Scarlet)": "Chapt_0009_630",
    # To try (turn 28): from CSP's 14400 save, the developer rows of the final battle (as Galian's 11_560, which arrives
    # in its fight).
    # Turn 28: from the developer row 14_060 the game crashed ~35 s after the Lifeclinger fight, 4 of 4 (with and
    # without Biome Randomizer, with and without the offer); to try: the story row 14_050 (the altar) and play on.
    "Jenova Lifeclinger": "Chapt_0014_050",
    "Sephiroth Reborn": "Chapt_0014_065_Debug",
    # Turn 27 (2026-11-29): from 11_550 (the terminal search, Step160), the fight began about 12 s after the call.
    "Galian Beast (Vincent)": "Chapt_0011_560",
    # Turn 27: from 10_270 (Red XIII before the last gate mechanism) the step is set (10280) and the party stays put;
    # its arrival point is the row's start point.
    "Gi Nattak": "Chapt_0010_280",
}


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--party-setup", default=str(CORE_PARTY))
    a = ap.parse_args()
    phases = json.loads((ROOT / "data" / "boss_phases.json").read_text(encoding="utf-8"))
    party = {r["row"]: r for r in csv.DictReader(
        (l for l in open(a.party_setup, encoding="utf-8") if not l.startswith("#")), delimiter="\t")}
    out = []
    for name, chapter, rows, area, ais, checkpoint, notes in BOSSES:
        entry = {"boss": name, "chapter": chapter, "rows": rows, "area": area, "checkpoint": checkpoint,
                 "notes": notes, "fighters": [], "party": None}
        if rows:
            p = party.get(rows[0], {})
            entry["step"] = int(p["sort"]) if p.get("sort") else None
            entry["party_action"] = p.get("party_action") or None
            entry["party"] = party_members(p.get("action_table") or area, p.get("party_action"))
        if name in FIGHT_PARTY:
            entry["fight_party"] = party_by_entry(FIGHT_PARTY[name])
        if name in ARRIVE:
            entry["arrive"] = ARRIVE[name]
        if name in STEP_AFTER:
            entry["step_after"] = STEP_AFTER[name]
        for ai in ais:
            table = phases.get(ai, {}).get("phases") or []
            entry["fighters"].append({
                "ai": ai,
                "phases": [{"to_phase": i + 2, "hp_percent": t["HPPercent"],
                            "hp_percent_hard": t["HpPercent_Heard"] if t["HpPercent_Heard"] >= 0 else t["HPPercent"],
                            "hp_percent_easy": t["HpPercent_Easy"] if t["HpPercent_Easy"] >= 0 else t["HPPercent"],
                            "start": start_kind(t), "cutscene": None if t["CutSceneID"] == "None" else t["CutSceneID"],
                            "reaction": None if t["ReactionID"] == "None" else t["ReactionID"],
                            "tag": None if t["ExtraConditionTag"] == "None" else t["ExtraConditionTag"]}
                           for i, t in enumerate(table)],
            })
        out.append(entry)
    (ROOT / "data" / "bosses.json").write_text(json.dumps(out, indent=1) + "\n", encoding="utf-8")
    print(len(out), "bosses ->", ROOT / "data" / "bosses.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
