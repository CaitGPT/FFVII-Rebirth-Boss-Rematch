"""Graft a checkpoint's story and world state into a copy of the player's save (DESIGN.md, "The plan").

    python tools/graft.py <player save> <checkpoint save> <out.sav> [--report report.json]
    python tools/graft.py check <player save> <checkpoint save> <graft.sav>   # verify a graft against both inputs

A save is a path (.sav / .sav.gz) or a save library id. Nothing is written except <out.sav>, which must not exist.

Rules (data/save_map.json, data/ownership.json):
- each resident copy (the main block and its older snapshot) starts as the player's main block, so every
  player-owned byte is the player's current value;
- inside it, the checkpoint's same copy supplies: story flags bit by bit (flags classed 'story'), resident work row
  by row (rows classed 'story'), and the listed story ranges (the battle party lists);
- the other sections (per-location blocks and the rest) come from the checkpoint whole;
- a checkpoint in the Nibelheim flashback gets the finished-game flag (own_records), so the player's records are used.
"""
from __future__ import annotations

import hashlib
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import ownership  # noqa: E402
import savefile as sf  # noqa: E402

MAP = Path(__file__).resolve().parents[1] / "data" / "save_map.json"


def _int(v) -> int:
    return int(v, 16) if isinstance(v, str) else int(v)


# The resident block holds the character records once per mode: 0 normal, 1 the Nibelheim flashback, 2 Zack's story. In
# mode 1 the game reads the flashback's own records (a separate Cloud with his own level, gear and Materia) until this
# flag is set, then the normal ones, which is how the game's Chapter Select keeps the player's set-up there.
MODE = 0x3D99
FLASHBACK = 1
FINISHED_FLAG = "stfCmn_FF7RemakeCleared"


def own_records(checkpoint: bytes, smap: dict) -> bytes:
    """The checkpoint; in the flashback, with the finished-game flag set in every resident copy. A checkpoint from a new
    game lacks it, and its rematch then ran on the save's leftover flashback Cloud (player report 2026-12-23)."""
    if checkpoint[_int(smap["resident_copies"][0]["offset"]) + MODE] != FLASHBACK:
        return checkpoint
    bit = next(i for i, name in sf.flag_names().items() if name == FINISHED_FLAG)
    if ownership.flag_owners()[bit] != "story":
        raise ValueError(f"{FINISHED_FLAG} must be story-owned, or the player's save decides whose records are used")
    out = bytearray(checkpoint)
    for copy in smap["resident_copies"]:
        out[_int(copy["offset"]) + _int(smap["resident_fields"]["story_flags"]["offset"]) + (bit >> 3)] |= 1 << (bit & 7)
    return bytes(out)


def load_map() -> dict:
    return json.loads(MAP.read_text(encoding="utf-8"))


def _flag_bits(kind_owner: str) -> list[int]:
    return [i for i, o in ownership.flag_owners().items() if o == kind_owner]


def _work_rows(kind_owner: str) -> list[int]:
    return [i for i, o in ownership.work_owners().items() if o == kind_owner]


def resident_graft(player_main: bytes, checkpoint_copy: bytes, smap: dict) -> bytearray:
    """One resident copy: the player's main block, with the checkpoint copy's story-owned parts."""
    out = bytearray(player_main)
    fields = smap["resident_fields"]
    flags = _int(fields["story_flags"]["offset"])
    for bit in _flag_bits("story"):
        byte, mask = flags + (bit >> 3), 1 << (bit & 7)
        out[byte] = (out[byte] & ~mask) | (checkpoint_copy[byte] & mask)
    work = _int(fields["resident_work"]["offset"])
    for row in _work_rows("story"):
        at = work + 4 * row
        out[at:at + 4] = checkpoint_copy[at:at + 4]
    for r in smap["resident_story_ranges"]:
        start, end = _int(r["start"]), _int(r["end"])
        out[start:end] = checkpoint_copy[start:end]
    return out


def graft(player: bytes, checkpoint: bytes, smap: dict | None = None) -> bytes:
    smap = smap or load_map()
    checkpoint = own_records(checkpoint, smap)
    length = smap["resident_length"]
    out = bytearray(len(player))
    for section in smap["sections"]:
        start, end = _int(section["start"]), _int(section["end"])
        out[start:end] = (player if section["source"] == "player" else checkpoint)[start:end]
    main = _int(smap["resident_copies"][0]["offset"])
    player_main = player[main:main + length]
    for copy in smap["resident_copies"]:
        at = _int(copy["offset"])
        out[at:at + length] = resident_graft(player_main, checkpoint[at:at + length], smap)
    # Anything the map does not cover stays the player's (the inverted default).
    covered = bytearray(len(player))
    for section in smap["sections"]:
        covered[_int(section["start"]):_int(section["end"])] = b"\x01" * (_int(section["end"]) - _int(section["start"]))
    for copy in smap["resident_copies"]:
        at = _int(copy["offset"])
        covered[at:at + length] = b"\x01" * length
    for i in range(0, len(player), 4096):
        if not all(covered[i:i + 4096]):
            for j in range(i, min(i + 4096, len(player))):
                if not covered[j]:
                    out[j] = player[j]
    return bytes(out)


def story_mask(smap: dict | None = None) -> bytearray:
    """1 for each resident byte the checkpoint owns (whole bytes for flag bytes holding a story bit)."""
    smap = smap or load_map()
    story = bytearray(smap["resident_length"])
    fields = smap["resident_fields"]
    for bit in _flag_bits("story"):
        story[_int(fields["story_flags"]["offset"]) + (bit >> 3)] = 1
    for row in _work_rows("story"):
        at = _int(fields["resident_work"]["offset"]) + 4 * row
        story[at:at + 4] = b"\x01" * 4
    for r in smap["resident_story_ranges"]:
        story[_int(r["start"]):_int(r["end"])] = b"\x01" * (_int(r["end"]) - _int(r["start"]))
    return story


def check(player: bytes, checkpoint: bytes, result: bytes, smap: dict | None = None) -> dict:
    """Recompute the graft and compare; also confirm the player-owned main-block bytes equal the player's."""
    smap = smap or load_map()
    expected = graft(player, checkpoint, smap)
    length = smap["resident_length"]
    main = _int(smap["resident_copies"][0]["offset"])
    story = story_mask(smap)
    player_main, result_main = player[main:main + length], result[main:main + length]
    player_owned_mismatch = sum(1 for i in range(length) if not story[i] and player_main[i] != result_main[i])
    return {"matches_recomputed_graft": expected == result, "player_owned_bytes_differing": player_owned_mismatch,
            "story_owned_bytes": sum(story), "progress": [sf.chapter_progress(player), sf.chapter_progress(checkpoint),
                                                         sf.chapter_progress(result)]}


def main(argv: list[str]) -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    if argv and argv[0] == "check":
        print(json.dumps(check(sf.load(argv[1]), sf.load(argv[2]), sf.load(argv[3])), indent=1))
        return 0
    if len(argv) < 3:
        print(__doc__)
        return 2
    out = Path(argv[2])
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite")
    player, checkpoint = sf.load(argv[0]), sf.load(argv[1])
    result = graft(player, checkpoint)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(result)
    report = {"out": str(out), "sha256": hashlib.sha256(result).hexdigest(), **check(player, checkpoint, result),
              "diff_vs_player": sf.diff(player, result)["byte_ranges"],
              "diff_vs_checkpoint": sf.diff(checkpoint, result)["byte_ranges"]}
    if "--report" in argv:
        Path(argv[argv.index("--report") + 1]).write_text(json.dumps(report, indent=1), encoding="utf-8")
    print(json.dumps(report, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
