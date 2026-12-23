"""Every packed memory must fight with the player's own character records (needs the save library).

    python tests/own_records_test.py

In the Nibelheim flashback the game uses the flashback's records unless the finished-game flag is set (graft.py,
own_records). Checks each pack in memories.lua against a player save without that flag, the worst case.
"""
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import graft as gr  # noqa: E402
import graft_pack  # noqa: E402
import savefile as sf  # noqa: E402

PLAYER = "2b1964276e83"  # a level 50 save; its finished-game flag is cleared below


def main() -> int:
    smap = gr.load_map()
    bit = next(i for i, n in sf.flag_names().items() if n == gr.FINISHED_FLAG)
    copies = [gr._int(c["offset"]) for c in smap["resident_copies"]]
    at = gr._int(smap["resident_fields"]["story_flags"]["offset"]) + (bit >> 3)
    player = bytearray(sf.load(PLAYER))
    for c in copies:
        player[c + at] &= ~(1 << (bit & 7))
    player = bytes(player)
    memories = (ROOT / "ue4ss/BossRematch/Scripts/memories.lua").read_text(encoding="utf-8")
    bad = 0
    for name, ref in re.findall(r'name = "([^"]+)".*?checkpoint = "([0-9a-f]{12})"', memories):
        pack = (ROOT / f"ue4ss/BossRematch/checkpoints/{ref}.bin").read_bytes()
        got = graft_pack.lua_graft(player, pack)
        main_block = copies[0]
        mode, flag = got[main_block + gr.MODE], got[main_block + at] >> (bit & 7) & 1
        records = got[main_block + 0x20:main_block + 0x20 + 15 * 256] == player[main_block + 0x20:main_block + 0x20 + 15 * 256]
        same = got == gr.graft(player, sf.load(ref))
        ok = (mode != gr.FLASHBACK or flag) and records and same
        bad += not ok
        print("ok  " if ok else "FAIL", ref, f"mode {mode} flag {flag} records {records} graft.py {same}", name)
    print("all passed" if not bad else f"{bad} failure(s)")
    return 1 if bad else 0


if __name__ == "__main__":
    raise SystemExit(main())
