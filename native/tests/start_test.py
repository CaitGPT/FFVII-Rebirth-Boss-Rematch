"""The whole start without the game: the real starter and our real DLL in a made-up game folder, with the mod base's stand-in for the game.
python start_test.py <BossRematch.mod.dll> <ticket_tool.exe> <mod base>\\build\\starter"""
import os, pathlib, shutil, subprocess, sys, tempfile
sys.stdout.reconfigure(encoding="utf-8")
DLL, TOOL, STARTER = (pathlib.Path(a).resolve() for a in sys.argv[1:4])
fails = 0
def check(name, ok, detail=""):
    global fails
    print(("PASS " if ok else "FAIL ") + name + ("" if ok else f"\n     {detail}"))
    fails += not ok
def run(root, marker, relink=False):   # relink: with reLink in the game and the mod switched off there.
    # a rematch was cut off with its marker in `marker`; then the game starts
    win64, mod = root / "End/Binaries/Win64", root / "End/Mods/BossRematch"
    saves, ret = root / "Docs/EOS/abc", root / "Docs/BossRematch-return"
    for d in (win64, mod, saves, ret): d.mkdir(parents=True)
    if marker: marker = root / marker; marker.mkdir(parents=True, exist_ok=True)
    shutil.copy(STARTER / "d3d9.dll", win64); shutil.copy(STARTER / "ff7rebirth_.exe", win64); shutil.copy(DLL, mod)
    if relink:
        lib = STARTER.parent / "lib"
        shutil.copy(lib / "relink_game.exe", win64 / "ff7rebirth_.exe"); shutil.copy(lib / "relink_host2.dll", win64 / "D3DCompiler_43.dll")
        shutil.copy(DLL.with_name("BossRematch-reLink.dll"), mod); shutil.copy(pathlib.Path(__file__).parents[2] / "BossRematch/reFramework.json", mod)
    original = {"ff7rebirth000.sav": os.urandom(100000), "ff7rebirthcommon.sav": b"common"}
    for n, d in original.items(): (saves / n).write_bytes(d)
    if marker:
        assert subprocess.run([TOOL, "open", saves, ret, marker], capture_output=True).stdout.startswith(b"1|")
        (saves / "ff7rebirth000.sav").write_bytes(b"the rematch's")
    p = subprocess.run([win64 / "ff7rebirth_.exe"], capture_output=True, timeout=60, cwd=root)
    log = mod / "return-log.txt"
    starter = (root / "End/Mods/RebirthStarter.log").read_text("utf-8")
    back = {q.name: q.read_bytes() for q in saves.iterdir()} == original
    return p.returncode, back, marker and (marker / "return-pending.txt").exists(), log.read_text("utf-8") if log.exists() else "", starter
with tempfile.TemporaryDirectory() as tmp:
    tmp = pathlib.Path(tmp).resolve()
    for i, place in enumerate(("End/Mods/BossRematch", "End/Mods/StoryStepsCore", "End/Binaries/Win64/ue4ss/Mods/BossRematch", "End/Binaries/Win64/ue4ss/Mods/StoryStepsCore", "End/Binaries/Win64/Mods/BossRematch")):
        r = run(tmp / f"g{i}", place)
        check(f"saves back after a start, marker in {place}", r[0] == 0 and r[1] and not r[2] and "restored 1 of 2 files" in r[3] and "started in" in r[4], r)
    r = run(tmp / "ファイナル é", "End/Mods/BossRematch")
    check("in a folder with other letters", r[0] == 0 and r[1] and not r[2], r)
    r = run(tmp / "off", "End/Mods/BossRematch", relink=True)
    held = (tmp / "off/End/Mods/BossRematch/BossRematch.log").read_text("utf-8")
    check("switched off in reLink: the saves come back all the same, and the mod doesn't start", r[0] == 0 and r[1] and not r[2] and "reLink starts this mod" in held and "started by reLink" not in held, (r, held))
    r = run(tmp / "none", None)
    check("nothing pending: nothing written", r[0] == 0 and r[1] and r[3] == "", r)
print("start: " + ("all passed" if not fails else f"{fails} FAILED"))
sys.exit(fails)
