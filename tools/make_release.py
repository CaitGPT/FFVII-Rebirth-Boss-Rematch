"""Build the release zip, laid out so a player extracts it into the game folder.

    python tools/make_release.py <version> --dll <built BossRematchNative main.dll> [--installed <Mods folder>] [--out <folder>]

Takes the scripts, the checkpoint packs, settings.txt and enabled.txt from ue4ss/BossRematch, the native helper DLL given
(as BossRematchNative), and the readme, licence and changelog. With --installed (the game's ue4ss/Mods folder you tested),
every script, pack and the DLL must match the tested copies byte for byte, or the build stops. Never ships dev.txt or
logs. Prints the zip's SHA-256 and its contents. Default output: build/release/.
"""
import argparse
import hashlib
import pathlib
import re
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
MOD, NATIVE = "BossRematch", "BossRematchNative"
SOURCE = ROOT / "ue4ss" / MOD


def digest(path):
    return hashlib.sha256(pathlib.Path(path).read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("version")
    parser.add_argument("--dll", required=True)
    parser.add_argument("--installed")
    parser.add_argument("--out", default=str(ROOT / "build" / "release"))
    args = parser.parse_args()

    changelog = (ROOT / "CHANGELOG.md").read_text(encoding="utf-8")
    if f"## {args.version}" not in changelog:
        raise SystemExit(f"CHANGELOG.md has no entry for {args.version}")
    settings = (SOURCE / "settings.txt").read_text(encoding="utf-8") if (SOURCE / "settings.txt").exists() else ""
    if "machine_enabled = off" in settings:
        raise SystemExit("settings.txt turns the machine off: not a release default")

    scripts = sorted((SOURCE / "Scripts").glob("*.lua"))
    # Only the packs the memories use: the folder also keeps packs of earlier checkpoints, which never ship.
    memories = (SOURCE / "Scripts" / "memories.lua").read_text(encoding="utf-8")
    wanted = sorted(set(re.findall(r'checkpoint = "([0-9a-f]{12})"', memories)))
    if not wanted:
        raise SystemExit("memories.lua names no checkpoints")
    packs = [SOURCE / "checkpoints" / f"{w}.bin" for w in wanted]
    missing = [p.name for p in packs if not p.exists()]
    if missing:
        raise SystemExit(f"checkpoint packs missing: {missing}: run tools/build_memories.py")
    dll = pathlib.Path(args.dll)

    base, native = f"End/Binaries/Win64/ue4ss/Mods/{MOD}", f"End/Binaries/Win64/ue4ss/Mods/{NATIVE}"
    files = [(lua, f"{base}/Scripts/{lua.name}") for lua in scripts]
    files += [(p, f"{base}/checkpoints/{p.name}") for p in packs]
    files += [(SOURCE / "enabled.txt", f"{base}/enabled.txt")]
    if (SOURCE / "settings.txt").exists():
        files += [(SOURCE / "settings.txt", f"{base}/settings.txt")]
    files += [(dll, f"{native}/dlls/main.dll")]

    if args.installed:
        mods = pathlib.Path(args.installed)
        for src, arc in files:
            rel = arc.split("ue4ss/Mods/", 1)[1]
            tested = mods / rel
            if src.name == "settings.txt":
                continue
            if not tested.exists() or digest(src) != digest(tested):
                raise SystemExit(f"{rel} differs from the tested copy: install it and test again first")
        print("scripts, packs and helper match the tested copies")

    readme = (ROOT / "tools" / "README-in-zip.txt").read_text(encoding="utf-8").replace("{version}", args.version)
    out = pathlib.Path(args.out) / f"{MOD}-v{args.version}.zip"
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as z:
        for src, arc in files:
            z.write(src, arc)
        z.writestr(f"{native}/enabled.txt", "")
        z.writestr(f"README-{MOD}.txt", readme.replace("\r\n", "\n").replace("\n", "\r\n"))
        z.write(ROOT / "LICENSE", f"LICENSE-{MOD}.txt")
        z.write(ROOT / "CHANGELOG.md", f"CHANGELOG-{MOD}.md")
    print(out, out.stat().st_size, digest(out))
    with zipfile.ZipFile(out) as z:
        for info in z.infolist():
            print(f"{info.file_size:>10}  {info.filename}")
    print("helper", digest(dll))


if __name__ == "__main__":
    main()
