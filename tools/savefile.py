"""Read FINAL FANTASY VII REBIRTH .sav files offline: story step, story flags, resident work, and byte diffs.

Offsets are file offsets. The resident save block starts at file +0x10 (memory note save-file-format), so a
resident offset R is at file R + 0x10.

    python tools/savefile.py info  <save>             # step, chapter, flag count, levels
    python tools/savefile.py diff  <a> <b>            # what differs, by field, then by byte range
    python tools/savefile.py step  <save>             # just rswChapterProgress

A <save> is a .sav, a .sav.gz (save library blob), or a save library entry id (12 hex characters).
Nothing here writes a file.
"""
from __future__ import annotations
import os

import csv
import gzip
import json
import struct
import sys
from functools import lru_cache
from pathlib import Path

SAVE_SIZE = 23_381_104
RESIDENT = 0x10
# ResidentWork: an int32 per row, indexed by ResidentWork.csv's UniqueIndex. Found 2026-11-21 by scanning library
# saves for rswChapterProgress (UniqueIndex 38): file 0x32B88 held 1010 (new game), 2190, 3000/3040/3050, 12005-12980,
# matching Chapter.csv's ResidentWorkValueList values; rswChapterSelect_LastStartChapter and the favour rows beside it
# read sensibly too.
RESIDENT_WORK = 0x32AF0
CHAPTER_PROGRESS_INDEX = 38
# Story flags: one bit each, LSB first, indexed by StoryFlag.csv's UniqueIndex (resident +0x448AC).
STORY_FLAGS = RESIDENT + 0x448AC
PLAY_TIME = RESIDENT + 0x3C20      # float64? read as seconds in the library; we report the raw doubles' change only
SAVED_TIME = 0x3DC0                # FDateTime UTC ticks (int64)
MEMBER_LEVEL = RESIDENT + 0x20     # + i * 256, one byte per party member record
MEMBERS = ("cloud", "barret", "tifa", "aerith", "redxiii", "yuffie", "caitsith", "cid", "vincent")

TABLES = Path(os.environ.get("BR_TABLES_RESIDENT", r"exports\Input\Resident"))
LIBRARY = Path(os.environ.get("BR_SAVE_LIBRARY", r"SaveLibrary"))


def load(ref: str | Path) -> bytes:
    path = Path(ref)
    if not path.exists() and len(str(ref)) == 12 and all(c in "0123456789abcdef" for c in str(ref)):
        entry = json.loads((LIBRARY / "entries" / f"{ref}.json").read_text(encoding="utf-8"))
        path = LIBRARY / "blobs" / f"{entry['sha256']}.sav.gz"
    data = gzip.decompress(path.read_bytes()) if path.suffix == ".gz" else path.read_bytes()
    if len(data) != SAVE_SIZE:
        raise ValueError(f"{path}: {len(data)} bytes, expected {SAVE_SIZE}")
    return data


@lru_cache(maxsize=None)
def _table(name: str) -> list[dict[str, str]]:
    with open(TABLES / f"{name}.csv", encoding="utf-8", newline="") as handle:
        return list(csv.DictReader(handle))


@lru_cache(maxsize=None)
def flag_names() -> dict[int, str]:
    return {int(r["UniqueIndex"]): r["Name"] for r in _table("StoryFlag")}


@lru_cache(maxsize=None)
def work_names() -> dict[int, str]:
    return {int(r["UniqueIndex"]): r["Name"] for r in _table("ResidentWork")}


def chapter_progress(data: bytes) -> int:
    return struct.unpack_from("<i", data, RESIDENT_WORK + CHAPTER_PROGRESS_INDEX * 4)[0]


def resident_work(data: bytes) -> dict[str, int]:
    return {name: struct.unpack_from("<i", data, RESIDENT_WORK + index * 4)[0]
            for index, name in work_names().items()}


def story_flags(data: bytes) -> set[str]:
    names = flag_names()
    top = max(names) + 1
    raw = data[STORY_FLAGS:STORY_FLAGS + (top + 7) // 8]
    return {names[i] for i in names if raw[i >> 3] >> (i & 7) & 1}


def levels(data: bytes) -> dict[str, int]:
    return {m: data[MEMBER_LEVEL + i * 256] for i, m in enumerate(MEMBERS)}


def saved_ticks(data: bytes) -> int:
    return struct.unpack_from("<q", data, SAVED_TIME)[0]


def info(data: bytes) -> dict:
    flags = story_flags(data)
    return {"chapter_progress": chapter_progress(data), "story_flags_set": len(flags), "levels": levels(data),
            "last_chapter_select_start": resident_work(data).get("rswChapterSelect_LastStartChapter")}


def byte_ranges(a: bytes, b: bytes, gap: int = 16) -> list[tuple[int, int]]:
    """Differing byte ranges [start, end), merging ranges closer than `gap`."""
    ranges: list[tuple[int, int]] = []
    view_a, view_b = memoryview(a), memoryview(b)
    step = 4096
    for page in range(0, len(a), step):
        if view_a[page:page + step] == view_b[page:page + step]:
            continue
        for i in range(page, min(page + step, len(a))):
            if a[i] != b[i]:
                if ranges and i - ranges[-1][1] < gap:
                    ranges[-1] = (ranges[-1][0], i + 1)
                else:
                    ranges.append((i, i + 1))
    return ranges


KNOWN_REGIONS = [  # (start, end, label): file offsets of the fields we can name
    (SAVED_TIME, SAVED_TIME + 8, "saved time"),
    (RESIDENT_WORK, RESIDENT_WORK + 4 * 300, "resident work"),
    (STORY_FLAGS, STORY_FLAGS + 0x2000, "story flags"),
]


def diff(a: bytes, b: bytes) -> dict:
    fa, fb = story_flags(a), story_flags(b)
    wa, wb = resident_work(a), resident_work(b)
    ranges = byte_ranges(a, b)
    unexplained = [r for r in ranges if not any(s <= r[0] and r[1] <= e for s, e, _ in KNOWN_REGIONS)]
    return {
        "identical": a == b,
        "chapter_progress": [chapter_progress(a), chapter_progress(b)],
        "flags_set_in_b": sorted(fb - fa),
        "flags_cleared_in_b": sorted(fa - fb),
        "resident_work_changed": {k: [wa[k], wb[k]] for k in wa if wa[k] != wb.get(k)},
        "levels": None if levels(a) == levels(b) else [levels(a), levels(b)],
        "saved_time_changed": saved_ticks(a) != saved_ticks(b),
        "byte_ranges": len(ranges),
        "bytes_differing": sum(e - s for s, e in ranges),
        "unexplained_ranges": [f"{s:#x}-{e:#x}" for s, e in unexplained[:40]],
        "unexplained_count": len(unexplained),
    }


def main(argv: list[str]) -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    if len(argv) < 2:
        print(__doc__)
        return 2
    command, refs = argv[0], argv[1:]
    if command == "step":
        print(chapter_progress(load(refs[0])))
    elif command == "info":
        print(json.dumps(info(load(refs[0])), indent=1))
    elif command == "diff":
        print(json.dumps(diff(load(refs[0]), load(refs[1])), indent=1))
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
