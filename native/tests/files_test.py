"""Preparing a rematch: the right folder and save, the graft the same as 1.0.5's (graft_build.lua), and nothing changed after a failure.
python files_test.py <ticket_tool.exe> [<checkpoint packs> <a real save>...]   Runs in temporary folders only; real saves are only read."""
import os, pathlib, struct, subprocess, sys, tempfile, time
from lupa import lua54
sys.stdout.reconfigure(encoding="utf-8")
TOOL, PACKS, REAL = sys.argv[1], sys.argv[2:3], sys.argv[3:]
lua = lua54.LuaRuntime(unpack_returned_tuples=True, encoding=None)
lua.execute(f'package.path = "{(pathlib.Path(__file__).resolve().parent / "lua-1.0.5").as_posix()}/?.lua;" .. package.path'.encode())
old_build = lua.eval(b"function(p, k) local g = require('graft_build'); local pk, e = g.parse(k); if not pk then return nil, e end return g.build(p, pk) end")
TIME, EPOCH = 0x3DC0, 621355968000000000
fails = 0
def check(name, ok, detail=""):
    global fails
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else f"\n     {detail}"))
    fails += not ok
def stamp(data, ticks): return data[:TIME] + struct.pack("<q", ticks) + data[TIME + 8:]
def u(*n): return struct.pack(f"<{len(n)}I", *n)
SIZE = 0x4000
def pack():   # the story block at 0x10 and 0x2000 (0x100 long), a section 0x3000-0x3100 with one chunk, a whole run and a masked one
    return b"BRGP" + u(1, SIZE, 0x100) + u(2, 0x10, 0x2000) + u(1, 0x3000, 0x3100) + u(1, 0x3010, 4) + b"CKPT" + u(2) + u(0x20, 2) + b"\1S1S2" + u(0x30, 1) + b"\0\x0f\xa5\x5a"
class World:
    def __init__(s, root, saves):   # saves: {"EOS/abc": {slot: bytes}}
        s.root, s.game = root, root / "My Games/FINAL FANTASY VII REBIRTH"
        s.pack, s.marker = root / "cp.bin", root / "mod"
        s.marker.mkdir(parents=True); s.pack.write_bytes(pack())
        for folder, slots in saves.items():
            d = s.game / folder; d.mkdir(parents=True)
            (d / "ff7rebirthcommon.sav").write_bytes(b"common")
            for n, data in slots.items(): (d / f"ff7rebirth{n:03}.sav").write_bytes(data)
    def files(s): return {p.relative_to(s.game).as_posix(): p.read_bytes() for p in s.game.rglob("*.sav") if "BossRematch-return" not in str(p)}
    def prepare(s, store="", how="once"):
        out = subprocess.run([TOOL, "prepare", str(s.root).replace("\\", "/") + "/", store, s.pack, how, s.marker], capture_output=True, timeout=300).stdout.decode("utf-8").strip()
        ok, why, player, slot, files, again = out.rsplit("|", 5)[0:6] if out.count("|") == 5 else ("0", out, "", "-1", "0", "")
        return ok == "1", why, player, int(slot), int(files), again
    def ticket(s): return (s.game / "BossRematch-return/ticket.txt").exists()
    def back(s): return subprocess.run([TOOL, "recover", s.marker], capture_output=True).stdout.startswith(b"1|")
def save(fill, ticks): return stamp(bytes([fill]) * SIZE, ticks)
def unstamped(b): return stamp(b, 0)
with tempfile.TemporaryDirectory() as tmp:
    tmp, count = pathlib.Path(tmp).resolve(), 0
    def world(saves, name="w"):
        global count
        count += 1
        return World(tmp / f"{name}{count}", saves)
    w = world({"EOS/abc": {0: save(97, 100), 13: save(112, 300), 40: save(98, 200)}}, "Zoé 日本 ")
    before = w.files()
    r = w.prepare()
    after = w.files()
    graft = after["EOS/abc/ff7rebirth000.sav"]
    check("made from the newest save, everything backed up", r[:5] == (True, "", "ff7rebirth013.sav", 13, 4) and w.ticket(), r)
    want = old_build(save(112, 300), pack())
    check("the same graft as 1.0.5's", unstamped(graft) == unstamped(want))
    check("  stamped now", abs((struct.unpack_from("<q", graft, TIME)[0] - EPOCH) / 1e7 - time.time()) < 60)
    check("  only the autosave slot changed", {k: v for k, v in after.items() if "000" not in k} == {k: v for k, v in before.items() if "000" not in k})
    r = w.prepare()
    check("a second one is refused, with a way out", not r[0] and "README.txt" in r[1] and w.files() == after, r)
    check("and all goes back", w.back() and w.files() == before and not w.ticket())
    future = EPOCH + int((time.time() + 86400) * 1e7)
    w = world({"EOS/abc": {0: save(97, 100), 13: save(112, future)}})
    r = w.prepare()
    check("still the newest beside a save from a clock set wrong", r[0] and struct.unpack_from("<q", w.files()["EOS/abc/ff7rebirth000.sav"], TIME)[0] > future, r)
    w = world({"EOS/abc": {0: save(97, 100), 13: save(112, 300)}})
    r = w.prepare(how="again")
    check("saved over by the game: made anew, newest again", r[0] and r[5] == "unchanged,rebuilt" and unstamped(w.files()["EOS/abc/ff7rebirth000.sav"]) == unstamped(want), r)
    # Which folder
    two = {"EOS/a": {1: save(1, 100)}, "EOS/b": {2: save(2, 300)}, "Steam/7": {3: save(3, 200)}, "Steam/8": {}}
    for store, slot in (("EOS", 2), ("Steam", 3), ("", 2)):
        r = world(two).prepare(store)
        check(f"of several accounts, store {store or 'unknown'}: slot {slot}", r[0] and r[3] == slot, r)
    r = world({"EOS/a": {1: save(1, 100)}}).prepare("Steam")
    check("no saves of this copy's store: the other's", r[0] and r[3] == 1, r)
    check("no saves at all: says so", world({}).prepare()[:2][0] is False)
    # Failures leave everything as it was
    whole = pack()
    for name, bad in {"cut short": whole[:-1], "too long": whole + b"x", "another file": b"nope" * 20, "empty": b"", "huge count": whole[:16] + u(0xffffffff) + whole[20:],
                      "outside the save": whole.replace(u(0x3000, 0x3100), u(0x3000, 0x9000)), "overlapping": whole.replace(u(2, 0x10, 0x2000), u(2, 0x10, 0x20)),
                      "chunk outside": whole.replace(u(0x3010, 4), u(0x3110, 4)), "run outside": whole.replace(u(0x20, 2), u(0xff, 2)), "missing": None}.items():
        w = world({"EOS/abc": {0: save(97, 100), 13: save(112, 300)}})
        before = w.files()
        w.pack.unlink() if bad is None else w.pack.write_bytes(bad)
        r = w.prepare()
        check(f"pack {name}: refused, all as it was", not r[0] and r[1] and w.files() == before and not w.ticket() and not list(w.marker.iterdir()), r)
    w = world({"EOS/abc": {13: save(112, 300)[:-1]}})
    before = w.files(); r = w.prepare()
    check("a save of another size: refused, all as it was", not r[0] and "bytes" in r[1] and w.files() == before and not w.ticket(), r)
    # Real saves with every real pack
    bad = done = 0
    for path in REAL:
        data = pathlib.Path(path).read_bytes()
        for p in sorted(pathlib.Path(PACKS[0]).glob("*.bin")):
            w = world({"EOS/abc": {13: data}})
            w.pack = p
            r = w.prepare()
            want = old_build(data, p.read_bytes())
            same = r[0] and not isinstance(want, tuple) and unstamped(w.files()["EOS/abc/ff7rebirth000.sav"]) == unstamped(want)
            done += 1
            if not same: bad += 1; print(p.name, r)
            for f in w.root.rglob("*.sav"): f.unlink()
    if REAL: check(f"{done} real grafts the same as 1.0.5's", done > 0 and not bad)
print("files: " + ("all passed" if not fails else f"{fails} FAILED"))
sys.exit(fails)
