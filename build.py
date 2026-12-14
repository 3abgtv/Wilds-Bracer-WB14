"""Dual-target Fluffy builder for Wilds Bracer 14-weapon Boost framework (WB14).

Supports:
  python build.py --weapon wp10   -> WB14-Wp10-InsectGlaive-Fluffy.zip
  python build.py --all           -> WB14-AllWeapons-Fluffy.zip
  python build.py                 -> builds all available targets (wp10 + all)
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
import zipfile
from pathlib import Path

WB14_ROOT = Path(__file__).resolve().parent
SRC_DIR = WB14_ROOT / "src"
ASSETS_DIR = WB14_ROOT / "assets"
DIST_DIR = WB14_ROOT / "dist"
HUD_DIR = WB14_ROOT.parent / "phase2" / "local" / "ui025000" / "hud"

VERSION = "0.9.5"

CORE_MODULES = [
    "core/native.lua",
    "core/hotkey.lua",
    "core/config.lua",
    "core/motion_banks.lua",
    "core/player.lua",
    "core/command_result.lua",
    "core/input.lua",
    "core/dodge_delay.lua",
    "core/motion_player.lua",
    "boost/state.lua",
    "combat/damage.lua",
    "combat/offset.lua",
    "ui/locales.lua",
    "ui/hud.lua",
    "ui/menu.lua",
]

WEAPON_REGISTRY = {
    "wp10": {
        "code": "Wp10",
        "module": "weapons/wp10_insect_glaive.lua",
        "asset_dir": ASSETS_DIR / "wp10",
        "standalone_zip": "WB14-Wp10-InsectGlaive-Fluffy.zip",
        "standalone_script": "reframework/autorun/wb14_wp10_insect_glaive.lua",
        "mod_name": "WB14 Insect Glaive Boost (Beta WpEX10)",
        "description": "Wilds Bracer WB14 Wp10 Insect Glaive Ascendance/Boost module. Requires REFramework (LooseFileLoader) + REFramework D2D.",
    },
}


def sha256(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def collect_hud_files() -> dict[str, bytes]:
    assert HUD_DIR.is_dir(), f"Missing HUD sprites directory: {HUD_DIR}"
    out = {}
    cap = HUD_DIR / "cap.png"
    assert cap.is_file(), f"Missing {cap}"
    out["reframework/images/WB14/cap.png"] = cap.read_bytes()
    for prefix, count in (("stock", 33), ("time", 33), ("pulse", 8)):
        for i in range(count):
            name = f"{prefix}{i}.png"
            p = HUD_DIR / name
            assert p.is_file(), f"Missing HUD sprite: {p}"
            out[f"reframework/images/WB14/{name}"] = p.read_bytes()
    assert len(out) == 75
    return out


def assemble_lua(weapon_keys: list[str], script_tag: str, global_key: str) -> str:
    parts = [
        f"-- Wilds Bracer WB14 ({script_tag}) v{VERSION}",
        f"if _G['{global_key}'] then pcall(_G['{global_key}'].shutdown) end",
        "local mod={",
        f"    VERSION='{VERSION}',",
        f"    GLOBAL_KEY='{global_key}',",
        f"    CONFIG_FILE='wb14_{script_tag}_config.json',",
        f"    STATUS_FILE='wb14_{script_tag}_status.json',",
        "    cfg={enabled=true,language='zh',boost_hud=true,hud_scale=1.0,hud_x=0,hud_y=0,",
        "        input_buffer=0.35,boost_key=0x47,driver_key=0x5A,reset_key=0x08,",
        "        ui_toggle_key=0x77,ui_key_auto=true,ui_show_hint=true,ui_tab=1,",
        "        dodge_delay_scope=1,dodge_delay_ms=60,",
        "        enable_driver_chord=true,enable_driver_hotkey=true,",
        "        pad_boost_preset=1,pad_driver_preset=1,weapon_keys={},",
        "        boost_status=true,boost_focus=true,boost_prolonger=true},",
        "    DEV={boost_capacity=300,boost_cost=100,boost_seconds=25.0,",
        "        boost_damage_multiplier=1.05,boost_stun_rate=1.2,boost_wound_rate=1.2,",
        "        boost_parts_rate=1.2,boost_natural_per_second=1.0,boost_hit_points=1,",
        "        boost_hit_action_cap=2,passive_max_step_seconds=0.25},",
        "    stats={},last_log=-10,",
        "}",
        "local function initialize_runtime()",
    ]
    for rel in CORE_MODULES:
        parts.append((SRC_DIR / rel).read_text(encoding="utf-8"))
    for wk in weapon_keys:
        wmeta = WEAPON_REGISTRY[wk]
        parts.append((SRC_DIR / wmeta["module"]).read_text(encoding="utf-8"))
    parts.append((SRC_DIR / "lifecycle.lua").read_text(encoding="utf-8"))
    parts.append("end")
    parts.append((SRC_DIR / "core/bootstrap.lua").read_text(encoding="utf-8"))
    parts.append("initialize_bootstrap(mod,initialize_runtime)")
    parts.append("return mod")
    return "\n".join(parts) + "\n"


def build_package(weapon_keys: list[str], zip_name: str, script_path: str, mod_name: str, desc: str, script_tag: str, global_key: str) -> dict:
    DIST_DIR.mkdir(parents=True, exist_ok=True)
    files: dict[str, bytes] = {}
    lua_src = assemble_lua(weapon_keys, script_tag, global_key)
    files[script_path] = lua_src.encode("utf-8")
    files["modinfo.ini"] = f"name={mod_name}\nversion={VERSION}\nauthor=WildsBracer\ndescription={desc}\n".encode("utf-8")
    files.update(collect_hud_files())

    for wk in weapon_keys:
        adir = WEAPON_REGISTRY[wk]["asset_dir"]
        if adir.is_dir():
            for f in adir.rglob("*"):
                if f.is_file():
                    rel = f.relative_to(adir).as_posix()
                    files[rel] = f.read_bytes()

    dest = DIST_DIR / zip_name
    with zipfile.ZipFile(dest, "w", compression=zipfile.ZIP_DEFLATED) as z:
        for rel, blob in sorted(files.items()):
            zi = zipfile.ZipInfo(rel, (2026, 12, 14, 0, 0, 0))
            z.writestr(zi, blob, compress_type=zipfile.ZIP_DEFLATED)

    with zipfile.ZipFile(dest, "r") as z:
        assert z.testzip() is None, f"Zip test failed: {dest}"
        assert {n: z.read(n) for n in z.namelist()} == files

    return {
        "zip": str(dest),
        "sha256": sha256(dest.read_bytes()),
        "zip_bytes": dest.stat().st_size,
        "file_count": len(files),
        "script_path": script_path,
        "lua_lines": len(lua_src.splitlines()),
        "weapons": weapon_keys,
    }


def build_target(weapon: str | None = None, build_all: bool = False, build_all_standalones: bool = False) -> dict:
    manifest = {}
    standalone_keys = sorted(WEAPON_REGISTRY.keys()) if build_all_standalones else ([weapon] if weapon else [])
    for wk in standalone_keys:
        assert wk in WEAPON_REGISTRY, f"Unknown weapon: {wk}"
        w = WEAPON_REGISTRY[wk]
        manifest[wk] = build_package(
            [wk],
            w["standalone_zip"],
            w["standalone_script"],
            w["mod_name"],
            w["description"],
            wk,
            f"WildsBracer_{w['code']}",
        )
    if build_all:
        keys = sorted(WEAPON_REGISTRY.keys())
        manifest["all"] = build_package(
            keys,
            "WB14-AllWeapons-Fluffy.zip",
            "reframework/autorun/wb14_all_weapons_boost.lua",
            "WB14 All-Weapons Boost Bracer (Bundle)",
            "Unified all-in-one WB14 Boost Bracer framework + implemented weapon modules. Requires REFramework (LooseFileLoader) + D2D.",
            "all",
            "WildsBracer_All",
        )

    mpath = DIST_DIR / "build_manifest.json"
    mpath.write_text(json.dumps(manifest, indent=2, ensure_ascii=False), encoding="utf-8")
    return manifest


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--weapon", help="Build standalone package for a specific weapon key (e.g. wp10)")
    ap.add_argument("--all", action="store_true", help="Build unified All-Weapons bundle")
    args = ap.parse_args()
    if not args.weapon and not args.all:
        res = build_target(None, True, True)
    else:
        res = build_target(args.weapon, args.all, False)
    for k, info in res.items():
        print(f"BUILT [{k}]: {Path(info['zip']).name} ({info['file_count']} files, {info['zip_bytes']} B, sha256={info['sha256'][:16]}...)")


if __name__ == "__main__":
    main()
