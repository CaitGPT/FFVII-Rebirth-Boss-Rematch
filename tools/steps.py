"""The story's steps, from the developers' step-start table Chapter.csv, with our English labels.

    python tools/steps.py list [--chapter N] [--boss] [--all]   # step rows in story order
    python tools/steps.py show <row>                            # one row's start data
    python tools/steps.py at <step number>                      # the row(s) for a game step (rswChapterProgress)
    python tools/steps.py check                                 # every labelled row exists; every story row is labelled

Reads Resident\\Chapter.csv from a data-table export (BR_CHAPTER_TABLE) (Epic 1.005 export). Writes nothing.
"""
from __future__ import annotations
import os

import csv
import json
import re
import sys
from functools import lru_cache
from pathlib import Path

TABLE = Path(os.environ.get("BR_CHAPTER_TABLE", r"exports\Input\Resident\Chapter.csv"))
LABELS = Path(__file__).resolve().parents[1] / "data" / "step_labels.tsv"
SKIP = re.compile(r"^Chapt_(VRTST|DEMO|All$|None$|BattleTest|debug_|DEBUG_|00XX|0001_01$|0001_E3$|0012_150_Debug_Chadlie)")


def _arrays(header: list[str]) -> list[tuple[str, list[int]]]:
    groups: list[tuple[str, list[int]]] = []
    for i, name in enumerate(header):
        if name.isdigit() and groups:
            groups[-1][1].append(i)
        else:
            groups.append((name, [i]))
    return groups


@lru_cache(maxsize=None)
def rows() -> list[dict]:
    with open(TABLE, encoding="utf-8", newline="") as handle:
        data = list(csv.reader(handle))
    groups = _arrays(data[0])
    out = []
    for raw in data[1:]:
        row = {}
        for name, cols in groups:
            values = [raw[i] for i in cols if i < len(raw) and raw[i] not in ("", "0    | ")]
            row[name] = values if name.endswith("_Array") else (values[0] if values else "")
        work = dict(zip(row.get("ResidentWorkIDList_Array", []), row.get("ResidentWorkValueList_Array", [])))
        row["step"] = int(work["rswChapterProgress"]) if "rswChapterProgress" in work else None
        out.append(row)
    return out


@lru_cache(maxsize=None)
def labels() -> dict[str, tuple[str, str]]:
    out = {}
    for line in LABELS.read_text(encoding="utf-8").splitlines():
        if line.startswith("#") or not line.strip():
            continue
        parts = line.split("\t")
        out[parts[0]] = (parts[1], parts[2] if len(parts) > 2 else "")
    return out


def story_rows() -> list[dict]:
    return [r for r in rows() if not SKIP.match(r["Name"])]


def summary(row: dict) -> dict:
    label, note = labels().get(row["Name"], ("", ""))
    return {"row": row["Name"], "step": row["step"], "kind": "chapter_start" if row["Type"] == "0" else "step",
            "label": label, "note": note, "boss": "boss" in note,
            "usable": not any(w in note for w in ("unconnected", "do not select")),
            "point": row["debugTargetPointName"], "party": row["DebugPartyListID"],
            "actions": len(row["DebugActionIdList_Array"]), "flags": len(row["DebugStoryFlag_Array"])}


def main(argv: list[str]) -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    if not argv:
        print(__doc__)
        return 2
    command = argv[0]
    if command == "list":
        chapter = int(argv[argv.index("--chapter") + 1]) if "--chapter" in argv else None
        for row in (rows() if "--all" in argv else story_rows()):
            s = summary(row)
            if chapter is not None and (s["step"] is None or s["step"] // 1000 != chapter):
                continue
            if "--boss" in argv and not s["boss"]:
                continue
            print(f"{s['step'] or '':>6}  {s['row']:<28} {s['label']}" + (f"  [{s['note']}]" if s["note"] else ""))
    elif command == "show":
        row = next(r for r in rows() if r["Name"] == argv[1])
        print(json.dumps({**summary(row), "raw": row}, indent=1, ensure_ascii=False))
    elif command == "at":
        for row in rows():
            if row["step"] == int(argv[1]):
                print(json.dumps(summary(row), ensure_ascii=False))
    elif command == "check":
        names = {r["Name"] for r in rows()}
        unknown = sorted(set(labels()) - names)
        unlabelled = sorted(r["Name"] for r in story_rows() if r["Name"] not in labels())
        print(json.dumps({"labels": len(labels()), "story_rows": len(story_rows()), "unknown_labels": unknown,
                          "unlabelled_rows": unlabelled}, indent=1))
        return 1 if unknown or unlabelled else 0
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
