"""Party strand check for a save (the Chapter 2 crash cause, core docs/CORE.md): how far each party member's stored
position is from Cloud's.

    python tools/strand_check.py <save> [<save> ...] [--limit 200]

The placement block (resident 0x3C28, file 0x3C38) holds a location value (8 bytes) then 15 member positions
(float32 x, y, z; file 0x3C40 + i*12, slot 0 = the controlled character). A member stored far from Cloud is in
another location; if that location unloads while the member's state still points into it, the next save or Chapter
Select crashes (core 0.1.6 refuses a jump that leaves a member further than 200 m). Zeroed slots are unused.

Slots that share one position with two or more others are parked: the game's own saves keep characters who are not in
the party on one common spot (seen 2026-11-25: slots 5-14 at (-35080, -207483, 3521) in the 2180 and 3040
checkpoints, which are the game's own saves). Only the remaining slots can be stranded. Slot order as seen: 0 Cloud,
1 Barret, 2 Tifa, 3 Aerith, 4 Red XIII (the 3040 split party puts 1 and 4 together, 137 m below the others); slots
5 and 6 are taken to be Yuffie and Cait Sith. Slots 7-14 hold other characters (slot 8 has its own far spot in both
checkpoints) and are listed, not counted.
Read only.
"""
from __future__ import annotations

import math
import struct
import sys
from pathlib import Path

PLACEMENT = 0x3C40  # file offset of slot 0's position
SLOTS = 15


def positions(data: bytes) -> list[tuple[float, float, float]]:
    return [struct.unpack_from("<3f", data, PLACEMENT + i * 12) for i in range(SLOTS)]


def report(path: str, limit_m: float) -> dict:
    data = Path(path).read_bytes()
    pos = positions(data)
    leader = pos[0]
    shared = {p: pos.count(p) for p in pos}
    rows = []
    for i, p in enumerate(pos):
        if p == (0.0, 0.0, 0.0):
            continue
        d = math.dist(leader, p) / 100.0  # cm -> m
        rows.append((i, p, d, i > 0 and (shared[p] >= 3 or i > 6)))
    worst = max((d for i, _, d, parked in rows if i > 0 and not parked), default=0.0)
    return {"save": path, "members": rows, "worst_m": worst, "stranded": worst > limit_m}


def main(argv: list[str]) -> int:
    limit = 200.0
    if "--limit" in argv:
        i = argv.index("--limit")
        limit = float(argv[i + 1])
        del argv[i:i + 2]
    bad = 0
    for path in argv:
        r = report(path, limit)
        bad += r["stranded"]
        print(f"{Path(path).name}: worst {r['worst_m']:.1f} m {'STRANDED' if r['stranded'] else 'ok'}")
        for i, p, d, parked in r["members"]:
            print(f"   slot {i:2d}  ({p[0]:10.0f} {p[1]:10.0f} {p[2]:8.0f})  {d:8.1f} m{'  parked/other' if parked else ''}")
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
