"""Classify the main block's unknown varying ranges from natural experiments in the save library.

    python tools/classify.py [--out build/classify.json]

For consecutive saves of one playthrough (same Cloud level band, sorted by play time), each pair is typed by what
changed in the mapped fields:
- "same":    neither the story (step, flags) nor the loadout (member records, gear, weapons, Materia) changed;
- "story":   the story changed, the loadout didn't;
- "loadout": the loadout changed, the story didn't;
- "both".
Then each unknown range (build/census.json) is labelled by the pair types it changes in:
  runtime  if it changes in "same" pairs (clocks, counters, positions),
  story    if it changes in "story" pairs and never in "loadout" pairs,
  player   if it changes in "loadout" pairs and never in "story" pairs,
  mixed / unseen otherwise.
Reads the library (read only). Labels are evidence for the save map, not proof.
"""
from __future__ import annotations
import os

import gzip
import hashlib
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import savefile as sf  # noqa: E402

LIB = Path(os.environ.get("BR_SAVE_LIBRARY", r"SaveLibrary"))
R = 0x10
LOADOUT = [(0x20, 0x20 + 45 * 256), (0x4FA5C, 0x4FA5C + 4096 * 32), (0xB3A40, 0xB3A40 + 0x60 * 512),
           (0xBFA58, 0xBFA58 + 32 * 4096)]
STORY = [(0x448AC, 0x448AC + 2048), (0x32AE0 + 38 * 4, 0x32AE0 + 39 * 4)]


def region_hash(data: bytes, ranges) -> str:
    h = hashlib.sha256()
    for s, e in ranges:
        h.update(data[R + s:R + e])
    return h.hexdigest()


def main() -> int:
    census = json.loads(Path("build/census.json").read_text(encoding="utf-8"))
    unknown = [(int(a, 16), int(b, 16)) for a, b, _ in census["resident_unknown_ranges"]]
    saves = []
    for p in (LIB / "entries").glob("*.json"):
        e = json.loads(p.read_text(encoding="utf-8"))
        data = gzip.decompress((LIB / "blobs" / f"{e['sha256']}.sav.gz").read_bytes())
        lvl = sf.levels(data)["cloud"]
        if lvl >= 30 and sf.chapter_progress(data) < 12000:
            continue  # a Boss Rematch graft (post-game party, early story): not a natural save
        band = "story" if lvl < 30 else "poc" if lvl < 60 else "download"
        saves.append({"id": e["id"], "band": band, "hours": e["summary"]["play_time_hours"], "data": data,
                      "story": region_hash(data, STORY), "loadout": region_hash(data, LOADOUT)})
    seen: dict[tuple[int, int], set] = {r: set() for r in unknown}
    pairs = {"same": 0, "story": 0, "loadout": 0, "both": 0}
    for band in ("story", "poc", "download"):
        group = sorted((s for s in saves if s["band"] == band), key=lambda s: s["hours"])
        for a, b in zip(group, group[1:]):
            kind = ("both" if a["story"] != b["story"] and a["loadout"] != b["loadout"] else
                    "story" if a["story"] != b["story"] else "loadout" if a["loadout"] != b["loadout"] else "same")
            pairs[kind] += 1
            for s, e in unknown:
                if a["data"][R + s:R + e] != b["data"][R + s:R + e]:
                    seen[(s, e)].add(kind)
    labels = {}
    for r, kinds in seen.items():
        if "same" in kinds:
            label = "runtime"
        elif "story" in kinds and "loadout" not in kinds:
            label = "story"
        elif "loadout" in kinds and "story" not in kinds:
            label = "player"
        elif kinds:
            label = "mixed"
        else:
            label = "unseen"
        labels[f"{r[0]:#x}-{r[1]:#x}"] = {"label": label, "bytes": r[1] - r[0], "changed_in": sorted(kinds)}
    summary: dict[str, list[int]] = {}
    for v in labels.values():
        summary.setdefault(v["label"], [0, 0])
        summary[v["label"]][0] += 1
        summary[v["label"]][1] += v["bytes"]
    out = Path(sys.argv[sys.argv.index("--out") + 1]) if "--out" in sys.argv else Path("build/classify.json")
    out.write_text(json.dumps({"pairs": pairs, "summary": summary, "ranges": labels}, indent=1), encoding="utf-8")
    print(json.dumps({"pairs": pairs, "summary (ranges, bytes)": summary}, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
