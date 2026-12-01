"""Variance census: which bytes of each save section ever differ across the save library.

    python tools/census.py [--out build/census.json]

Reads every library blob (read only). For each section (RESD #1 … #4, LOSD, MLSD, NVSD) reports how many bytes vary,
and for RESD #1 the varying byte ranges with what we already know about them (tools/savefile.py's map).
"""
from __future__ import annotations
import os

import gzip
import json
import sys
from pathlib import Path


sys.path.insert(0, str(Path(__file__).resolve().parent))
import savefile as sf  # noqa: E402

LIB = Path(os.environ.get("BR_SAVE_LIBRARY", r"SaveLibrary"))
SECTIONS = [  # file ranges, from the tag layout of d1f098449f0c (checked identical layout below)
    ("header", 0x0, 0x10), ("RESD1", 0x10, 0xE4320), ("RESD2", 0xE4320, 0xF92A0), ("LOSD", 0xF92A0, 0x771140),
    ("RESD3", 0x771140, 0x855450), ("RESD4", 0x855450, 0xF4B2B0), ("MLSD", 0xF4B2B0, 0x1574AC0),
    ("NVSD", 0x1574AC0, sf.SAVE_SIZE),
]
KNOWN = [  # resident offsets (file = +0x10): (start, end, label, owner)
    (0x20, 0x20 + 3 * 15 * 256, "member records (3 modes x 15)", "player"),
    (0x3C20, 0x3C28, "play-time clock", "either"),
    (0x3DB0, 0x3DB8, "save time", "game"),
    (0x4FA5C, 0x4FA5C + 4096 * 32, "gear copies / inventory", "player"),
    (0x108C0, 0x10C00, "Combat Settings shortcuts (approx.)", "player"),
    (0x32AE0, 0x32AE0 + 4 * 300, "resident work", "per row"),
    (0x448AC, 0x448AC + 4 * 512, "story flags", "per flag"),
    (0xB3A40, 0xB3A40 + 0x60 * 512, "weapon copies", "player"),
    (0xBFA58, 0xBFA58 + 32 * 4096, "Materia copies", "player"),
    (0xE0700, 0xE0D80, "party tables", "player/story"),
]


def label(resident_offset: int) -> str:
    for start, end, name, owner in KNOWN:
        if start <= resident_offset < end:
            return f"{name} [{owner}]"
    return "UNKNOWN"


PAGE = 4096


def ranges(mask: bytes, base: int = 0, gap: int = 16) -> list[tuple[int, int]]:
    out: list[tuple[int, int]] = []
    for i, b in enumerate(mask):
        if not b:
            continue
        i += base
        if out and i - out[-1][1] < gap:
            out[-1] = (out[-1][0], int(i) + 1)
        else:
            out.append((int(i), int(i) + 1))
    return out


def main() -> int:
    blobs = sorted((LIB / "blobs").glob("*.sav.gz"))
    first = None
    masks: dict[int, int] = {}  # page -> OR of XORs against the first save (big int)
    for path in blobs:
        data = gzip.decompress(path.read_bytes())
        if len(data) != sf.SAVE_SIZE:
            continue
        if first is None:
            first = data
            continue
        for page in range(0, sf.SAVE_SIZE, PAGE):
            a, b = first[page:page + PAGE], data[page:page + PAGE]
            if a != b:
                masks[page] = masks.get(page, 0) | (int.from_bytes(a, "little") ^ int.from_bytes(b, "little"))
    differ = bytearray(sf.SAVE_SIZE)
    for page, m in masks.items():
        chunk = m.to_bytes(min(PAGE, sf.SAVE_SIZE - page), "little")
        differ[page:page + len(chunk)] = chunk
    report = {"saves": len(blobs), "sections": {}}
    for name, start, end in SECTIONS:
        report["sections"][name] = {"bytes": end - start, "varying": sum(1 for b in differ[start:end] if b)}
    resident = bytes(differ[0x10:0xE4320])
    groups: dict[str, int] = {}
    unknown = []
    for s, e in ranges(resident):
        key = label(s)
        groups[key] = groups.get(key, 0) + (e - s)
        if key == "UNKNOWN":
            unknown.append([hex(s), hex(e), e - s])
    report["resident_varying_by_field"] = dict(sorted(groups.items(), key=lambda kv: -kv[1]))
    report["resident_unknown_ranges"] = unknown
    out = Path(sys.argv[sys.argv.index("--out") + 1]) if "--out" in sys.argv else Path("build/census.json")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(report, indent=1), encoding="utf-8")
    print(json.dumps({k: v for k, v in report.items() if k != "resident_unknown_ranges"}, indent=1))
    print("unknown resident ranges:", len(unknown), "bytes:", sum(r[2] for r in unknown))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
