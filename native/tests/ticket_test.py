"""The return ticket in C++ against the Lua one (return_ticket.lua, 1.0.5): same files, and each can finish what the other began.
Runs in temporary folders only.   python ticket_test.py <ticket_tool.exe>   (needs lupa)"""
import ctypes, os, pathlib, re, subprocess, sys, tempfile, time
from lupa import lua54
sys.stdout.reconfigure(encoding="utf-8")
TOOL = sys.argv[1]
SCRIPTS = pathlib.Path(__file__).resolve().parent / "lua-1.0.5"
lua = lua54.LuaRuntime(unpack_returned_tuples=True, encoding=None)
lua.execute(f'package.path = "{SCRIPTS.as_posix()}/?.lua;" .. package.path'.encode())
rt = lua.eval(b'(require("return_ticket"))')
kernel = ctypes.windll.kernel32
kernel.CreateFileW.restype = ctypes.c_void_p
kernel.CloseHandle.argtypes = [ctypes.c_void_p]
fails = 0
def check(name, ok, detail=""):
    global fails
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else f"\n     {detail}"))
    fails += not ok
def cpp(*a):
    out = subprocess.run([TOOL, *map(str, a)], capture_output=True, timeout=120).stdout.decode("utf-8").strip().split("|")
    return out[0] == "1", out[1], tuple(map(int, out[2:]))
def lock(path, access):   # opened so that nobody else can
    h = kernel.CreateFileW(str(path), ctypes.c_uint32(access), 0, None, 3, 0, None)
    assert h != ctypes.c_void_p(-1).value, path
    return h
def b(path): return str(path).encode("mbcs", "strict")   # Lua's io takes paths in Windows' code page
class Lua:
    def open(s, saves, ret, m): return rt[b"open"](b(saves), b(ret), b(m), lua.table_from({b"note": b"test", b"return_slot": 13}))
    def restore(s, ret, m): return rt[b"restore"](b(ret), b(m))
    def recover(s, m): return rt[b"recover_at_start"](b(m))
class Cpp:
    def open(s, *a): return cpp("open", *a)
    def restore(s, *a): return cpp("restore", *a)
    def recover(s, m): return cpp("recover", m)
SAVES = {"ff7rebirth000.sav": os.urandom(3_000_000), "ff7rebirth013.sav": os.urandom(1 << 20), "ff7rebirth099.sav": b"x",
         "ff7rebirthcommon.sav": b"", "ff7rebirthdevice.sav": b"device"}
class World:
    def __init__(s, root, markers=1):
        s.root, s.saves, s.ret = root, root / "EOS" / "abc", root / "BossRematch-return"
        s.m = [root / f"marker{i}" for i in range(markers)]
        for d in (s.saves, s.ret, *s.m): d.mkdir(parents=True)
        for n, d in SAVES.items(): (s.saves / n).write_bytes(d)
    def play(s):   # what a rematch leaves
        (s.saves / "ff7rebirth000.sav").write_bytes(b"the rematch's save")
        (s.saves / "ff7rebirthcommon.sav").write_bytes(b"changed")
        (s.saves / "ff7rebirth026.sav").write_bytes(b"made in the rematch")
        (s.saves / "ff7rebirth099.sav").unlink()
    def back(s): return {p.name: p.read_bytes() for p in s.saves.iterdir()} == SAVES
    def files(s): return {str(p.relative_to(s.root)): p.read_bytes() for p in s.root.rglob("*") if p.is_file()}
    def plain(s):   # times and folders aside
        return {re.sub(r"created-\d+", "created-T", k): re.sub(rb"(time|since)=\d+", rb"\1=T", v.replace(str(s.root).encode(), b"ROOT")) for k, v in s.files().items()}
    def marked(s): return (s.m[0] / "return-pending.txt").exists()
    def ticket(s): return (s.ret / "ticket.txt").exists()

with tempfile.TemporaryDirectory() as tmp:
    tmp = pathlib.Path(tmp).resolve()
    count = 0
    def world(markers=1, name="w"):
        global count
        count += 1
        return World(tmp / f"{name}{count}", markers)
    def begun(markers=1, name="w", who=Cpp()):
        w = world(markers, name)
        assert who.open(w.saves, w.ret, *w.m)[0]
        w.play()
        return w
    # Side by side, step by step
    x, y = world(), world()
    for who, w in ((Lua(), x), (Cpp(), y)): assert who.open(w.saves, w.ret, *w.m)[0]
    check("open leaves the same files as 1.0.5", x.plain() == y.plain(), [k for k in x.plain() if x.plain()[k] != y.plain().get(k)])
    for who, w in ((Lua(), x), (Cpp(), y)):
        w.play()
        assert who.restore(w.ret, *w.m)[0]
    check("restore leaves the same files as 1.0.5", x.plain() == y.plain(), [k for k in x.plain() if x.plain()[k] != y.plain().get(k)])
    check("the saves are as they were", x.back() and y.back())
    check("the marker says restored", cpp("state", *y.m)[1] == "restored")
    check("no new rematch until the save has loaded", cpp("open", y.saves, y.ret, *y.m)[:2] == (False, "return_pending"))
    # Across the update, both ways
    for first, second, name in ((Lua(), Cpp(), "begun in 1.0.5, ended here"), (Cpp(), Lua(), "begun here, ended in 1.0.5"), (Cpp(), Cpp(), "begun and ended here")):
        w = begun(who=first)
        r = second.recover(w.m[0])
        check("start-up return, " + name, r[0] and w.back() and not w.marked() and not w.ticket(), r)
        check("  the rematch's own save is kept aside", [re.sub(r"\d{6,}", "T", p.name) for p in w.ret.iterdir()] == ["created-T-ff7rebirth026.sav"], list(w.ret.iterdir()))
    # Other letters. What 1.0.5 can write depends on this PC's code page
    try:
        w = begun(name="Zoé ", who=Lua())
        check("a folder with é, written by 1.0.5", cpp("recover", w.m[0])[0] and w.back())
    except UnicodeEncodeError: print("SKIP a folder with é, written by 1.0.5: not in this PC's code page")
    w = begun(name="ファイナル é ")
    check("folder names in Japanese", cpp("recover", w.m[0])[0] and w.back())
    # Two markers (a mod folder and the old core folder)
    w = begun(2)
    check("both markers written", all((m / "return-pending.txt").exists() for m in w.m))
    r1, r2 = cpp("recover", w.m[0]), cpp("recover", w.m[1])
    check("the first restores, the second is only cleared", r1[1] == "restored" and r2[1] == "cleared_restored" and w.back() and cpp("state", *w.m)[1] == "", (r1, r2))
    # Things going wrong
    w = begun()
    before = w.files()
    (w.ret / "ff7rebirth099.sav").write_bytes(b"xx")
    r = cpp("recover", w.m[0])
    (w.ret / "ff7rebirth099.sav").write_bytes(b"x")
    check("a damaged backup: nothing is touched", not r[0] and w.files() == before, r)
    check("  and it still blocks", cpp("state", *w.m)[1] == "pending")
    # Each save held open by another program, one after the other; then free again
    bad = []
    for name in ("ff7rebirth000.sav", "ff7rebirth013.sav", "ff7rebirthcommon.sav", "ff7rebirthdevice.sav", "ff7rebirth026.sav"):
        w = begun()
        h = lock(w.saves / name, 0x80000000)
        r = cpp("recover", w.m[0])
        kernel.CloseHandle(h)
        if r[0] or not w.ticket() or not w.marked(): bad.append((name, r))
        r = cpp("recover", w.m[0])
        if not r[0] or not w.back(): bad.append((name, "again", r))
    check("a save in use: fails, the ticket stays, and the next start finishes it", not bad, bad)
    w = begun()
    with open(w.m[0] / "return-pending.txt", "rb"): r = cpp("recover", w.m[0])
    check("another copy has the marker open: left alone", r[1] == "busy" and not w.back(), r)
    h = lock(w.m[0] / "return-pending.txt", 0x80010000)
    r = Lua().recover(w.m[0])
    kernel.CloseHandle(h)
    check("while ours is returning, 1.0.5 sees no marker", r[1] == b"nothing_pending" and not w.back(), r)
    for text, what in ((b"nonsense", "marker_unreadable"), (b"format=2\nstate=pending\nreturn_dir=x\n", "marker_format_2")):
        (w.m[0] / "return-pending.txt").write_bytes(text)
        r = cpp("recover", w.m[0])
        check(f"{what}: blocks and stays", r[1] == what and cpp("state", *w.m)[1] == "pending" and not w.back(), r)
    w = world()
    r = cpp("open", w.saves, w.ret, w.m[0], tmp / "missing")
    check("a marker can't be written: all taken back", not r[0] and not w.ticket() and not w.marked() and w.back(), r)
    w = world()
    cpp("open", w.saves, w.ret, *w.m)
    t = w.ret / "ticket.txt"
    t.write_bytes(t.read_bytes() + b"file=..\\x.txt 1\n")
    check("a ticket may only name save files", not cpp("recover", w.m[0])[0] and w.back())
    # A ticket left for days
    for days, kept in ((0, 0), (3, 2)):
        w = begun()
        t = w.ret / "ticket.txt"
        t.write_bytes(re.sub(rb"time=(\d+)", lambda m: b"time=%d" % (int(m[1]) - days * 86400), t.read_bytes()))
        r = cpp("recover", w.m[0])
        check(f"a ticket {days} days old: {kept} replaced files kept", r[0] and w.back() and len(list(w.ret.glob("replaced-*"))) == kept, (r, list(w.ret.iterdir())))
    # Stopped at any moment, then started again
    bad, cut_open, cut_back = [], 0, 0
    for i in range(60):
        w = world()
        p = subprocess.Popen([TOOL, "open", w.saves, w.ret, *w.m], stdout=subprocess.DEVNULL)
        time.sleep(i * 0.003)
        p.kill(); p.wait()
        cut_open += not w.marked()
        if not w.back(): bad.append((i, "open changed the saves"))
        w = begun()
        p = subprocess.Popen([TOOL, "recover", w.m[0]], stdout=subprocess.DEVNULL)
        time.sleep(i * 0.003)
        p.kill(); p.wait()
        cut_back += w.marked()
        r = cpp("recover", w.m[0])
        left = [q for q in w.saves.iterdir() if q.suffix != ".sav"]
        for q in left: q.unlink()              # a temporary file cut off half-way; the game doesn't read those
        if not r[0] or not w.back() or w.ticket() or w.marked(): bad.append((i, r))
    check(f"stopped at any moment (backup cut off {cut_open} times of 60, return {cut_back}): the next start finishes it", not bad and cut_open > 5 and cut_back > 5, bad)
print("ticket: " + ("all passed" if not fails else f"{fails} FAILED"))
sys.exit(fails)
