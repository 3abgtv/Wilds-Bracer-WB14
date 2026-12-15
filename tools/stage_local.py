"""Reversible local installer/uninstaller for WB14 into Retail Monster Hunter Wilds."""
from __future__ import annotations

import argparse
import hashlib
import json
import subprocess
import zipfile
from pathlib import Path

WB14_ROOT = Path(__file__).resolve().parent.parent
DIST_DIR = WB14_ROOT / "dist"
DEFAULT_ZIP = DIST_DIR / "WB14-AllWeapons-Fluffy.zip"
MANIFEST_PATH = DIST_DIR / "wb14_local_installed.json"
PROBE_SRC = WB14_ROOT / "tools" / "wb14_input_probe.lua"
PROBE_REL = "reframework/autorun/wb14_input_probe.lua"
GAME_ROOT = Path(r"E:\SteamLibrary\steamapps\common\MonsterHunterWilds")
EXPECTED_DINPUT8_SHA256 = "748d6543b45a5ddd6b2d5170d1ba16ed56219c7f0d52141797a95c3bda189e5f"

ALLOWED_PREFIXES = (
    "reframework/autorun/wb14_",
    "reframework/autorun/wb14/",
    "reframework/images/WB14/",
    "reframework/images/WB14_HUD/",
    "reframework/images/WB14_HUD_CB/",
    "reframework/images/ls_radiance_",
    "reframework/fonts/LongSwordBoostUI",
    "reframework/fonts/ChargeBladeUI",
    "reframework/fonts/WB14UI",
    "natives/stm/wb_boost/",
    "natives/stm/ls_boost/",
    "natives/stm/cb_boost/",
)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def ensure_game_not_running() -> None:
    r = subprocess.run(
        ["tasklist", "/FI", "IMAGENAME eq MonsterHunterWilds.exe", "/NH"],
        capture_output=True,
        text=True,
        check=False,
    )
    assert "MonsterHunterWilds.exe" not in (r.stdout or ""), "MonsterHunterWilds.exe is currently running! Close the game first."


def verify_prereqs() -> dict:
    assert GAME_ROOT.is_dir(), f"Missing game root: {GAME_ROOT}"
    dinput8 = GAME_ROOT / "dinput8.dll"
    assert dinput8.is_file(), f"Missing {dinput8}"
    dinput_hash = sha256_bytes(dinput8.read_bytes())
    assert dinput_hash == EXPECTED_DINPUT8_SHA256, f"Unexpected dinput8.dll hash: {dinput_hash}"

    d2d = GAME_ROOT / "reframework" / "plugins" / "reframework-d2d.dll"
    assert d2d.is_file(), f"Missing REFramework-D2D plugin: {d2d}"

    cfg = GAME_ROOT / "re2_fw_config.txt"
    assert cfg.is_file(), f"Missing {cfg}"
    cfg_txt = cfg.read_text(encoding="utf-8", errors="ignore")
    assert "LooseFileLoader_Enabled=true" in cfg_txt, "LooseFileLoader_Enabled=true not set in re2_fw_config.txt"

    return {
        "dinput8_sha256": dinput_hash,
        "d2d_bytes": d2d.stat().st_size,
        "loose_file_loader": True,
    }


def uninstall_local() -> int:
    ensure_game_not_running()
    if not MANIFEST_PATH.is_file():
        print("No wb14_local_installed.json manifest found; nothing to remove.")
        return 0
    data = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    removed = 0
    for rel in data.get("files", []):
        if not rel.startswith(ALLOWED_PREFIXES):
            continue
        p = GAME_ROOT / rel
        if p.is_file():
            p.unlink()
            removed += 1
    for drel in (
        "reframework/autorun/wb14",
        "reframework/images/WB14",
        "reframework/images/WB14_HUD",
        "reframework/images/WB14_HUD_CB",
        "reframework/images/ls_radiance_slash_v2",
        "reframework/images/ls_radiance_flash_v110b",
        "natives/stm/wb_boost/wp10",
        "natives/stm/wb_boost",
        "natives/stm/ls_boost/motion",
        "natives/stm/ls_boost/sound",
        "natives/stm/ls_boost/vfx",
        "natives/stm/ls_boost",
        "natives/stm/cb_boost/motion",
        "natives/stm/cb_boost/sound",
        "natives/stm/cb_boost/vfx",
        "natives/stm/cb_boost",
    ):
        d = GAME_ROOT / drel
        if d.is_dir():
            try:
                d.rmdir()
            except OSError:
                pass
    MANIFEST_PATH.unlink()
    print(f"UNINSTALLED {removed} WB14 files cleanly.")
    return removed


def install_local(zip_path: Path) -> dict:
    ensure_game_not_running()
    prereqs = verify_prereqs()
    assert zip_path.is_file(), f"Missing WB14 zip: {zip_path}"

    # Remove any prior WB14 local install first so switched targets don't leave duplicates
    if MANIFEST_PATH.is_file():
        uninstall_local()

    installed = {}
    with zipfile.ZipFile(zip_path, "r") as z:
        assert z.testzip() is None, f"Corrupt zip: {zip_path}"
        for name in sorted(z.namelist()):
            if name == "modinfo.ini" or name.endswith("/"):
                continue
            assert name.startswith(ALLOWED_PREFIXES), f"Refusing unexpected zip member outside WB14 paths: {name}"
            blob = z.read(name)
            dest = GAME_ROOT / name
            dest.parent.mkdir(parents=True, exist_ok=True)
            dest.write_bytes(blob)
            disk_hash = sha256_bytes(dest.read_bytes())
            zip_hash = sha256_bytes(blob)
            assert disk_hash == zip_hash, f"Hash mismatch writing {dest}"
            installed[name] = {"bytes": len(blob), "sha256": disk_hash}

    manifest = {
        "source_zip": str(zip_path),
        "source_zip_sha256": sha256_bytes(zip_path.read_bytes()),
        "game_root": str(GAME_ROOT),
        "prereqs": prereqs,
        "file_count": len(installed),
        "files": installed,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"PREREQS OK: dinput8={prereqs['dinput8_sha256'][:16]}... d2d={prereqs['d2d_bytes']} B LooseFileLoader=true")
    print(f"INSTALLED {len(installed)} WB14 runtime files from {zip_path.name} -> {GAME_ROOT}")
    print(f"Manifest saved: {MANIFEST_PATH}")
    return manifest


def install_probe() -> str:
    ensure_game_not_running()
    assert PROBE_SRC.is_file(), f"Missing probe script: {PROBE_SRC}"
    blob = PROBE_SRC.read_bytes()
    src_hash = sha256_bytes(blob)
    dest = GAME_ROOT / PROBE_REL
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(blob)
    dest_hash = sha256_bytes(dest.read_bytes())
    assert dest_hash == src_hash, f"Hash mismatch writing {dest}"
    print(f"INSTALLED probe ({len(blob)} B, sha256={dest_hash[:16]}...) -> {dest}")
    return dest_hash


def uninstall_probe() -> bool:
    ensure_game_not_running()
    dest = GAME_ROOT / PROBE_REL
    if dest.is_file():
        dest.unlink()
        print(f"UNINSTALLED probe: {dest}")
        return True
    print(f"Probe not installed at {dest}; nothing to remove.")
    return False


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--install", action="store_true", help="Install WB14 into local game folder")
    ap.add_argument("--uninstall", action="store_true", help="Uninstall WB14 files recorded in manifest")
    ap.add_argument("--install-probe", action="store_true", help="Install standalone wb14_input_probe.lua into autorun")
    ap.add_argument("--uninstall-probe", action="store_true", help="Uninstall wb14_input_probe.lua from autorun")
    ap.add_argument("--zip", type=Path, default=DEFAULT_ZIP, help="Source zip archive")
    args = ap.parse_args()
    if args.uninstall_probe:
        uninstall_probe()
    elif args.install_probe:
        install_probe()
    elif args.uninstall:
        uninstall_local()
    else:
        install_local(args.zip)


if __name__ == "__main__":
    main()
