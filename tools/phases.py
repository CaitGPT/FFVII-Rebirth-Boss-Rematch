"""Read each story boss's phase table (m_BattlePhaseInfos) from its AI blueprint in the game's IoStore containers.

    python tools/phases.py --list <allpkgs.tsv> [--out data/boss_phases.json] [--keep <folder>]

<allpkgs.tsv> is `retoc list --path --package` over every base container, one line per package, prefixed with the
container name and a tab. Read only on the game install. The AI blueprints keep tagged (versioned) properties, so the
class default object's `m_BattlePhaseInfos` (TArray<FEndAIBattlePhaseInfo>: HPPercent, HpPercent_Heard (Hard),
HpPercent_Easy, ActionIdType, ReactionID, CutSceneID, bUseManualPhaseChange, ...) can be decoded with the package's
own name map. Entry N describes the change from phase N+1 to N+2 (the boss starts in phase 1).

The packages are cooked with unversioned properties (package flag 0x2000), so there are no tags: each array element is
an unversioned struct (fragment headers, a zero mask, then the non-zero values in the struct's declared order, taken
from the UE4SS header dump, EndGame.hpp `FEndAIBattlePhaseInfo`). The array is found by decoding every candidate offset
and keeping the decodes that are fully consistent (HP values -1..100, names inside the name map, the bytes used up).
"""
from __future__ import annotations

import argparse
import json
import os
import re
import struct
import subprocess
import tempfile
from pathlib import Path

RETOC = os.environ.get("BR_RETOC", "retoc.exe")
PAKS = os.environ.get("BR_PAKS", r"End\Content\Paks")


def name_map(data: bytes) -> list[str]:
    """Zen package (UE4.26/27) summary: names at NameMapNamesOffset, each a big-endian u16 header then the chars."""
    (names_off, names_size) = struct.unpack_from("<ii", data, 24)
    names, pos, end = [], names_off, names_off + names_size
    while pos < end:
        header = struct.unpack_from(">H", data, pos)[0]
        pos += 2
        wide, length = header & 0x8000, header & 0x7FFF  # bit 15 wide, then a 15-bit length
        if wide:
            pos += pos & 1  # UTF-16 names are 2-byte aligned (one pad byte after the header when needed)
            names.append(data[pos:pos + length * 2].decode("utf-16-le", "replace"))
            pos += length * 2
        else:
            names.append(data[pos:pos + length].decode("latin-1"))
            pos += length
    return names


class Reader:
    def __init__(self, data: bytes, names: list[str], pos: int):
        self.d, self.n, self.p = data, names, pos

    def u8(self):
        v = self.d[self.p]; self.p += 1; return v

    def i32(self):
        v = struct.unpack_from("<i", self.d, self.p)[0]; self.p += 4; return v

    def fname(self):
        idx, num = struct.unpack_from("<II", self.d, self.p)
        self.p += 8
        if idx >= len(self.n):
            raise ValueError(f"name index {idx} out of range at {self.p - 8}")
        return self.n[idx] if num == 0 else f"{self.n[idx]}_{num - 1}"

    def tag(self):
        name = self.fname()
        if name == "None":
            return None
        ptype, size, _index = self.fname(), self.i32(), self.i32()
        extra = {}
        if ptype == "StructProperty":
            extra["struct"] = self.fname(); self.p += 16
        elif ptype == "BoolProperty":
            extra["bool"] = self.u8()
        elif ptype in ("ByteProperty", "EnumProperty"):
            extra["enum"] = self.fname()
        elif ptype == "ArrayProperty":
            extra["inner"] = self.fname()
        if self.u8():
            self.p += 16  # property guid
        return name, ptype, size, extra

    def struct_props(self):
        out = {}
        while True:
            t = self.tag()
            if t is None:
                return out
            name, ptype, size, extra = t
            start = self.p
            if ptype == "IntProperty":
                out[name] = self.i32()
            elif ptype == "BoolProperty":
                out[name] = bool(extra["bool"])
            elif ptype in ("NameProperty", "EnumProperty"):
                out[name] = self.fname()
            elif ptype == "ByteProperty":
                out[name] = self.fname() if extra["enum"] != "None" else self.u8()
            elif ptype == "FloatProperty":
                out[name] = struct.unpack_from("<f", self.d, self.p)[0]
            else:
                out[name] = f"<{ptype} {size} bytes>"
            self.p = start + size


# FEndAIBattlePhaseInfo, in declared order (EndGame.hpp, size 0x44).
PHASE_FIELDS = [
    ("HPPercent", "int"), ("HpPercent_Heard", "int"), ("HpPercent_Easy", "int"), ("ActionIdType", "byte"),
    ("ReactionID", "name"), ("FloatReactionID", "name"), ("CutSceneID", "name"), ("CutSceneStateTrigger", "name"),
    ("LastCutSceneID", "name"), ("ExtraConditionTag", "name"), ("bUseManualPhaseChange", "bool"),
    ("bManualPhaseChangeAndHpLimit", "bool"), ("bEnableHpLimitUIAlways", "bool"),
]
ZERO = {"int": 0, "byte": 0, "name": "None", "bool": False}


def unversioned_struct(data: bytes, names: list[str], pos: int, fields=PHASE_FIELDS):
    """Decode one unversioned struct at pos; returns (dict, end) or None when the bytes don't fit the schema."""
    frags, covered = [], 0
    while True:
        if pos + 2 > len(data):
            return None
        h = int.from_bytes(data[pos:pos + 2], "little"); pos += 2
        skip, has_zero, last, num = h & 0x7F, (h >> 7) & 1, (h >> 8) & 1, h >> 9
        frags.append((skip, has_zero, num))
        covered += skip + num
        if covered > len(fields):
            return None
        if last:
            break
    zero_bits = sum(num for _, z, num in frags if z)
    zero_mask = 0
    if zero_bits:
        nbytes = 1 if zero_bits <= 8 else 2 if zero_bits <= 16 else 4 * ((zero_bits + 31) // 32)
        zero_mask = int.from_bytes(data[pos:pos + nbytes], "little"); pos += nbytes
    out, index, zbit = {}, 0, 0
    for skip, has_zero, num in frags:
        index += skip
        for _ in range(num):
            name, kind = fields[index]
            is_zero = False
            if has_zero:
                is_zero = bool(zero_mask >> zbit & 1); zbit += 1
            if is_zero:
                out[name] = ZERO[kind]
            elif pos + 4 > len(data):
                return None
            elif kind == "int":
                out[name] = int.from_bytes(data[pos:pos + 4], "little", signed=True); pos += 4
            elif kind in ("byte", "bool"):
                out[name] = data[pos] if kind == "byte" else bool(data[pos]); pos += 1
            else:
                if pos + 8 > len(data):
                    return None
                idx, number = struct.unpack_from("<II", data, pos); pos += 8
                if idx >= len(names) or number > 100000:
                    return None
                out[name] = names[idx] if number == 0 else f"{names[idx]}_{number - 1}"
            index += 1
    for name, kind in fields:
        out.setdefault(name, ZERO[kind])
    for k in ("HPPercent", "HpPercent_Heard", "HpPercent_Easy"):
        if not -1 <= out[k] <= 100:
            return None
    return out, pos


def phase_array(data: bytes, names: list[str]):
    """Every offset where an int32 count (1..9) is followed by that many well-formed phase structs. The class default
    object is the last export, so the last match is the boss's own table."""
    found = []
    header_end = struct.unpack_from("<i", data, 20)[0]  # CookedHeaderSize: export data follows the header
    for pos in range(max(header_end, 0), len(data) - 8):
        count = int.from_bytes(data[pos:pos + 4], "little")
        if not 1 <= count <= 9:
            continue
        p, items = pos + 4, []
        for _ in range(count):
            r = unversioned_struct(data, names, p)
            if r is None:
                break
            items.append(r[0]); p = r[1]
        if len(items) == count and any(i["HPPercent"] > 0 or i["ReactionID"] != "None" for i in items):
            found.append((pos, items))
    return found


def phase_infos(data: bytes) -> list[dict] | None:
    names = name_map(data)
    flags = struct.unpack_from("<I", data, 16)[0]
    if flags & 0x2000:  # unversioned
        found = [f for f in phase_array(data, names)
                 if any(i["ReactionID"] != "None" or i["CutSceneID"] != "None" or i["ExtraConditionTag"] != "None"
                        or i["bUseManualPhaseChange"] for i in f[1])]
        return found[-1][1] if found else []
    try:
        key, arr = names.index("m_BattlePhaseInfos"), names.index("ArrayProperty")
    except ValueError:
        return None
    pattern = struct.pack("<IIII", key, 0, arr, 0)
    pos = data.find(pattern)
    if pos < 0:
        return None
    r = Reader(data, names, pos)
    name, ptype, size, extra = r.tag()
    end = r.p + size
    count = r.i32()
    if extra.get("inner") == "StructProperty":
        r.tag()  # the inner struct tag (name, StructProperty, size, struct name, guid)
    items = [r.struct_props() for _ in range(count)]
    if r.p != end:
        raise ValueError(f"phase array decoded to {r.p}, expected {end}")
    return items


def fetch(container: str, chunk: str, target: Path) -> bytes:
    subprocess.run([RETOC, "get", os.path.join(PAKS, container), chunk, str(target)], check=True,
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    return target.read_bytes()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--list", required=True)
    ap.add_argument("--out", default=str(Path(__file__).resolve().parents[1] / "data" / "boss_phases.json"))
    ap.add_argument("--keep")
    a = ap.parse_args()
    keep = Path(a.keep) if a.keep else Path(tempfile.mkdtemp())
    keep.mkdir(parents=True, exist_ok=True)
    found = {}
    for line in open(a.list, encoding="utf-8", errors="replace"):
        container, rest = line.rstrip("\n").split("\t", 1)
        parts = rest.split()
        path = parts[-1]
        m = re.search(r"/BluePrint/AI/Enemy/[^/]+/((?:EB|EN)\d{4}_\d{2}_\w+?_AIBP)\.uasset$", path)
        if not m or m.group(1) in found:
            continue
        data = fetch(container, parts[1], keep / (m.group(1) + ".uasset"))
        try:
            infos = phase_infos(data)
        except Exception as exc:  # report, keep going
            infos = {"error": str(exc)}
        found[m.group(1)] = {"path": path.replace("../../../", ""), "container": container, "phases": infos}
    Path(a.out).write_text(json.dumps(found, indent=1, sort_keys=True) + "\n", encoding="utf-8")
    with_phases = sum(1 for v in found.values() if isinstance(v["phases"], list) and v["phases"])
    print(f"{len(found)} boss AI blueprints, {with_phases} with a phase table -> {a.out}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
