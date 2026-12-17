"""Offline Windows regression for WB14 Setup. Only generated game fixtures are writable."""
from __future__ import annotations

import argparse
import hashlib
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import time
import zipfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from tools import build_installer as setup

ENTRY = "reframework/autorun/wb14_all_weapons_boost.lua"
ENGINE = "reframework/autorun/wb14/wp09_engine.lua"
CUSTOM = "reframework/data/wb14_all_config.json"
HUD02_SHA = "b892ab9698d1806af9019dd5bbce445186c8c45b5d80706d8e821f64c43cd1e6"
SENTINELS = {CUSTOM: b"personal", "reframework/autorun/other.lua": b"other", "local.dat": b"keep"}


def fixture(base, seed, player):
    game = base/"自填目录 Game 01"
    home = base/"local"
    game.mkdir(parents=True)
    home.mkdir()
    (home/"fixture").write_text(str(game), "utf8")
    pe = bytearray(512)
    struct.pack_into("<H", pe, 0, 0x5A4D)
    struct.pack_into("<I", pe, 60, 128)
    struct.pack_into("<IH", pe, 128, 0x4550, 0x8664)
    struct.pack_into("<H", pe, 152, 0x20B)
    (game/"MonsterHunterWilds.exe").write_bytes(pe)
    (game/"re_chunk_000.pak").write_bytes(b"KPKA"+bytes(16))
    if seed == "core":
        with zipfile.ZipFile(home/"bad.zip", "w") as z:
            z.writestr("../dinput8.dll", b"invalid")
        with zipfile.ZipFile(home/"duplicates.zip", "w") as z:
            z.writestr("first/reframework-d2d.dll", b"one")
            z.writestr("second/reframework-d2d.dll", b"two")
    if seed in ("partial", "crash", "conflict", "hud02"):
        with zipfile.ZipFile(player) as z:
            for name in z.namelist():
                if name == "modinfo.ini" or (name == ENTRY and seed != "hud02"):
                    continue
                dest = game/name
                setup.require(dest.resolve().is_relative_to(game) and not dest.exists(), name)
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(b"previous" if name == ENGINE and seed != "hud02" else z.read(name))
    if seed == "junction":
        target = base/"outside"
        target.mkdir()
        setup.require(not (game/"reframework").exists(), "Occupied test link")
        subprocess.run(["powershell.exe", "-NoProfile", "-NonInteractive", "-Command",
                        "$ErrorActionPreference='Stop'; New-Item -ItemType Junction -Path "
                        "'reframework' -Target $env:WB14_FIXTURE_TARGET | Out-Null"],
                       cwd=game, env=dict(os.environ, WB14_FIXTURE_TARGET=str(target)), check=True)
        setup.require((game/"reframework").is_junction(), "Expected an isolated directory junction")
    elif seed != "core":
        for name, data in SENTINELS.items():
            file = game/name
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(data)
    return home, game


def snapshot(game):
    return {p.relative_to(game).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
            for p in game.rglob("*") if p.is_file()}


def check(args):
    setup.require(os.name == "nt" and sys.version_info >= (3, 12), "Use Python 3.12+ on Windows x64")
    player = args.player.resolve()
    manifest = args.manifest.resolve() if args.manifest else player.with_name("manifest.json")
    setup.inputs(player, manifest)
    deps = [s.resolve() for s in (args.ascendance, args.ref, args.d2d) if s]
    setup.require(len(deps) in (0, 3), "Provide all three optional dependency inputs or none")
    cases = ["core", "partial", "crash", "conflict", "junction", "full"]
    if args.hud02:
        setup.require(setup.sha(args.hud02.read_bytes()) == HUD02_SHA, "Unexpected HUD02 input")
        cases.insert(1, "hud02")
    if args.preview:
        cases.insert(0, "preview")
    lab = ROOT/"dist/installer-tests"
    lab.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(dir=lab) as folder:
        work = Path(folder)
        test = work/"Tests.exe"
        setup.compile_exe(test, player, manifest, ROOT/"tests/installer/Tests.cs")
        for case in cases:
            base = work/case
            home, game = fixture(base, case, args.hud02 if case == "hud02" else player)
            if case == "hud02":
                setup.require(len(snapshot(game)) == 933 + len(SENTINELS) + 2, "Unexpected HUD02 runtime files")
                if deps:
                    subprocess.run([test, home, game, "prepare", *deps], check=True, cwd=base, timeout=240)
                before = snapshot(game)
            for mode in ([case, "recover"] if case == "crash" else [case]):
                extra = deps if mode in ("full", "hud02") else []
                start = time.monotonic()
                p = subprocess.run([test, home, game, mode, *extra], cwd=base, timeout=420)
                setup.require(p.returncode == (73 if mode == "crash" else 0), f"{mode} failed ({p.returncode})")
                print(f"{mode} {time.monotonic()-start:.1f}s", flush=True)
            setup.require(not list(game.rglob("*.tmp")), "Incomplete transaction")
            if case == "hud02":
                setup.require(snapshot(game) == before, "HUD02 restore mismatch")
                print("PASS all 933 HUD02 runtime files and fixture sentinels restored", flush=True)
            if case == "junction":
                setup.require(not list((base/"outside").iterdir()), "Junction traversal")
                os.rmdir(game/"reframework")  # Remove only the test junction, never its target.
            elif case != "core":
                for name, data in SENTINELS.items():
                    setup.require((game/name).read_bytes() == data, f"Unexpected change to {name}")
            if case == "preview":
                for i in range(3):
                    data = (home/f"preview-{i}.png").read_bytes()
                    setup.require(data.startswith(b"\x89PNG") and len(data)>10000, "Missing UI preview")
                    (lab/f"preview-{i}.png").write_bytes(data)
    print("PASS isolated Windows setup regression", "with local prerequisites" if deps else "without external mods")


if __name__ == "__main__":
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--player", required=True, type=Path)
    for flag in ("manifest", "ascendance", "ref", "d2d", "hud02"):
        ap.add_argument("--"+flag, type=Path)
    ap.add_argument("--preview", action="store_true", help="Also render and verify editable directory UI")
    check(ap.parse_args())
