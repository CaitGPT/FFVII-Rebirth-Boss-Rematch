"""Build the release zip, laid out so a player extracts it into the game folder.

    python tools/make_release.py <version> --starter <mod base>/build/starter/d3d9.dll --licences <mod base> --packs <checkpoints folder>
        [--dll build/native/BossRematch.mod.dll] [--installed <the game folder you tested in>] [--out build/release]

End/Binaries/Win64/d3d9.dll (the mod base's starter, the same in each of our mods) and End/Mods/BossRematch: the DLL, the tracked scripts,
settings-default.txt and the packs that memories.lua names. With --installed, every file must match the tested copy. Prints the SHA-256.
"""
import argparse
import hashlib
import pathlib
import re
import subprocess
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
MOD = "End/Mods/BossRematch"


def digest(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("version")
    p.add_argument("--starter", type=pathlib.Path, required=True)
    p.add_argument("--licences", type=pathlib.Path, required=True)
    p.add_argument("--packs", type=pathlib.Path, default=ROOT / "BossRematch" / "checkpoints")
    p.add_argument("--dll", type=pathlib.Path, default=ROOT / "build" / "native" / "BossRematch.mod.dll")
    p.add_argument("--installed", type=pathlib.Path)
    p.add_argument("--out", type=pathlib.Path, default=ROOT / "build" / "release")
    a = p.parse_args()

    if f"## {a.version}" not in (ROOT / "CHANGELOG.md").read_text(encoding="utf-8"):
        raise SystemExit(f"CHANGELOG.md has no entry for {a.version}")
    if f'"{a.version}"'.encode() not in (ROOT / "native/src/main.cpp").read_bytes():
        raise SystemExit(f"native/src/main.cpp has another version than {a.version}")
    if "machine_enabled = off" in (ROOT / "BossRematch/settings-default.txt").read_text(encoding="utf-8"):
        raise SystemExit("the settings turn the machine off: not a release default")
    tracked = subprocess.run(["git", "-C", str(ROOT), "ls-files", "BossRematch"], capture_output=True, text=True, check=True).stdout.split()
    memories = (ROOT / "BossRematch/Scripts/memories.lua").read_text(encoding="utf-8")
    packs = sorted(set(re.findall(r'checkpoint = "([0-9a-f]{12})"', memories)))
    if not packs:
        raise SystemExit("memories.lua names no checkpoints")
    files = [(a.starter, "End/Binaries/Win64/d3d9.dll"), (a.dll, f"{MOD}/BossRematch.mod.dll"),
             (a.dll.with_name("BossRematch-reLink.dll"), f"{MOD}/BossRematch-reLink.dll")]
    files += [(ROOT / f, f"End/Mods/{f}") for f in tracked]
    files += [(a.packs / f"{x}.bin", f"{MOD}/checkpoints/{x}.bin") for x in packs]
    files += [(ROOT / "LICENSE", f"{MOD}/LICENSE.txt"), (ROOT / "CHANGELOG.md", f"{MOD}/CHANGELOG.md")]
    files += [(a.licences / "LICENSE", f"{MOD}/licences/Rebirth mod base.txt"), (a.licences / "third_party/lua/LICENSE", f"{MOD}/licences/Lua.txt"),
              (a.licences / "third_party/rebirth_addr/LICENSE", f"{MOD}/licences/Address map.txt")]
    missing = [str(src) for src, _ in files if not src.exists()]
    if missing:
        raise SystemExit(f"missing: {missing}")
    if a.installed:
        for src, arc in files:
            if not (a.installed / arc).exists() or digest(src) != digest(a.installed / arc):
                raise SystemExit(f"{arc} differs from the tested copy: install it and test again first")
        print("every file matches the tested copy")

    readme = (ROOT / "tools/README-in-zip.txt").read_text(encoding="utf-8").replace("{version}", a.version)
    out = a.out / f"BossRematch-v{a.version}.zip"
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for src, arc in files:
            z.write(src, arc)
        z.writestr("README-BossRematch.txt", readme.replace("\r\n", "\n").replace("\n", "\r\n"))
    with zipfile.ZipFile(out) as z:
        for info in z.infolist():
            print(f"{info.file_size:>10}  {info.filename}")
    print(out, out.stat().st_size, digest(out))
    print("DLL", digest(a.dll))


if __name__ == "__main__":
    main()
