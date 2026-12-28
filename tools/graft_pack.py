"""Pack a checkpoint for the mod, so the game can graft it into the player's save itself (native/src/graft.cpp).

    python tools/graft_pack.py <checkpoint save> <out.bin>          # write a pack (refuses to overwrite)
    python tools/graft_pack.py check <player save> <checkpoint> <pack>  # the Lua builder's graft == graft.py's

A pack holds only what the checkpoint supplies (graft.py's rules, data/save_map.json and data/ownership.json):
the checkpoint's sections without their zero runs (a 23 MB save packs to about 1 MB), and for each resident copy the
checkpoint's story-owned bytes with their masks (whole bytes, or single bits in the story flag bytes). The player's
save is read in the game; everything the pack doesn't name stays the player's.

Format (little-endian), version 1:
    "BRGP" u32 version u32 save_size u32 resident_length
    u32 copies, then u32 file offset each (the first is the main block, whose player bytes seed every copy)
    u32 sections, then u32 start, u32 end each (checkpoint-sourced, sorted, inside the save)
    u32 chunks, then u32 offset, u32 length, bytes each (non-zero data in those sections; the rest is zero)
    u32 runs, then u32 resident offset, u32 length, u8 full, [mask bytes if not full], value bytes per copy
"""
from __future__ import annotations

import hashlib
import json
import re
import struct
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import graft as gr  # noqa: E402
import savefile as sf  # noqa: E402

MAGIC, VERSION = b"BRGP", 1
ZERO_RUN = 32  # zero runs at least this long are left out of a chunk


def story_masks(smap: dict) -> bytearray:
    """Per resident byte, which bits the checkpoint owns (0xFF for whole bytes)."""
    mask = bytearray(smap["resident_length"])
    fields = smap["resident_fields"]
    flags = gr._int(fields["story_flags"]["offset"])
    for bit in gr._flag_bits("story"):
        mask[flags + (bit >> 3)] |= 1 << (bit & 7)
    work = gr._int(fields["resident_work"]["offset"])
    for row in gr._work_rows("story"):
        mask[work + 4 * row:work + 4 * row + 4] = b"\xff" * 4
    for r in smap["resident_story_ranges"]:
        start, end = gr._int(r["start"]), gr._int(r["end"])
        mask[start:end] = b"\xff" * (end - start)
    return mask


def runs_of(mask: bytearray) -> list[tuple[int, int]]:
    return [m.span() for m in re.finditer(rb"[^\x00]+", bytes(mask))]


def pack(checkpoint: bytes, smap: dict | None = None) -> bytes:
    smap = smap or gr.load_map()
    checkpoint = gr.own_records(checkpoint, smap)
    length = smap["resident_length"]
    copies = [gr._int(c["offset"]) for c in smap["resident_copies"]]
    sections = sorted((gr._int(s["start"]), gr._int(s["end"])) for s in smap["sections"] if s["source"] == "checkpoint")
    out = [MAGIC, struct.pack("<III", VERSION, len(checkpoint), length)]
    out.append(struct.pack("<I", len(copies)) + b"".join(struct.pack("<I", c) for c in copies))
    out.append(struct.pack("<I", len(sections)) + b"".join(struct.pack("<II", a, b) for a, b in sections))
    chunks = []
    for start, end in sections:
        for m in re.finditer(rb"(?:[^\x00]|\x00{1,%d}(?=[^\x00]))+" % (ZERO_RUN - 1), checkpoint[start:end]):
            a, b = m.span()
            chunks.append(struct.pack("<II", start + a, b - a) + checkpoint[start + a:start + b])
    out.append(struct.pack("<I", len(chunks)) + b"".join(chunks))
    mask = story_masks(smap)
    runs = runs_of(mask)
    body = [struct.pack("<I", len(runs))]
    for a, b in runs:
        full = all(x == 0xFF for x in mask[a:b])
        body.append(struct.pack("<IIB", a, b - a, 1 if full else 0))
        if not full:
            body.append(bytes(mask[a:b]))
        for c in copies:
            body.append(checkpoint[c + a:c + b])
    out.append(b"".join(body))
    return b"".join(out)


def lua_graft(player: bytes, pack_bytes: bytes) -> bytes:
    """Run 1.0.5's builder (graft_build.lua; native/tests/files_test.py holds the C++ one to it) through lupa."""
    from lupa import lua54
    scripts = Path(__file__).resolve().parents[1] / "native" / "tests" / "lua-1.0.5"
    lua = lua54.LuaRuntime(unpack_returned_tuples=True, encoding=None)
    lua.execute(f'package.path = "{scripts.as_posix()}/?.lua;" .. package.path'.encode())
    build = lua.eval(b"function(p, k) local g = require('graft_build'); local pk, e = g.parse(k); if not pk then return nil, e end; local r, e2 = g.build(p, pk); return r, e2 end")
    result, err = build(player, pack_bytes)
    if result is None:
        raise RuntimeError(err)
    return bytes(result)


def main(argv: list[str]) -> int:
    sys.stdout.reconfigure(encoding="utf-8")
    if argv and argv[0] == "check":
        player, checkpoint, pack_bytes = sf.load(argv[1]), sf.load(argv[2]), Path(argv[3]).read_bytes()
        expected, got = gr.graft(player, checkpoint), lua_graft(player, pack_bytes)
        same = expected == got
        print(json.dumps({"identical_to_graft_py": same, "sha256": hashlib.sha256(got).hexdigest(),
                          "first_difference": None if same else next(
                              (i for i in range(len(got)) if got[i] != expected[i]), len(got))}, indent=1))
        return 0 if same else 1
    if len(argv) != 2:
        print(__doc__)
        return 2
    out = Path(argv[1])
    if out.exists():
        raise SystemExit(f"{out} exists; refusing to overwrite")
    data = pack(sf.load(argv[0]))
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(data)
    print(json.dumps({"out": str(out), "bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}, indent=1))
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
