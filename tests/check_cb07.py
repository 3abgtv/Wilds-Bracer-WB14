"""Check the standalone modules, then optionally run the pinned HUD02 integration."""
import argparse
import json
from pathlib import Path
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
FIXTURES = ROOT / "tests/cb07"
sys.path.insert(0, str(ROOT))
from bench.existing import literals, lua51, lua54, runtime
from tools import build_cb07 as cb


def fixture(name):
    return (FIXTURES / name).read_text("utf8")


def effects(lib, block=None, additional=()):
    mock = fixture("effect.lua")
    assert mock.count("-- EFFECT") == 1
    source = mock.replace("-- EFFECT", cb.FX.read_text("utf8") if block is None else block)
    modes = (
        "body", "canonical", "copy", "owner", "mount", "arm",
        "claimed", "engine", "other", "disabled", "changed", "missing_joint",
        "missing_cog", "bad_joint", "native", "tent", "dead", "slot",
        "list", "foreign", "path", "lost", "timeout", "replace",
        "swapped", "swapped_go", "stale", "loading", "new_owner", "substitute",
        "wrong_type", "dead_holder", "wrong_build", "wrong_type_provider", "stale_serial", "pause",
        "unpaid", "late", "late_callback", "no_receipt", "replaced", "lost_provider",
        "expire", "swap", "toggle", "takeover", "after_swap", "shrink",
    ) + additional
    assert len(set(modes)) == len(modes)
    for mode in modes:
        rt = runtime(lib)
        rt.globals().scenario = mode
        try:
            rt.execute(source, name="@cb07/effect.lua")
        except Exception:
            print("Failed", rt.lua_implementation, mode)
            raise
    print("PASS", rt.lua_implementation, len(modes), "effect ownership and timing cases")



def standalone():
    with tempfile.TemporaryDirectory() as temp:
        bad = Path(temp) / "wrong.zip"
        bad.write_bytes(b"invalid")
        for size in (7, 60568158):
            with bad.open("r+b") as stream:
                stream.truncate(size)
            try:
                cb.baseline(bad)
            except ValueError:
                continue
            raise AssertionError("Unverified baseline accepted")
    for attack in ("missing", "duplicate"):
        try:
            cb.edit("" if attack == "missing" else "xx", [("x", "y")])
        except AssertionError:
            continue
        raise AssertionError(attack)
    code = "\n".join(p.read_text("utf8") for p in (cb.SOURCE, cb.GUI, cb.DRIVER, cb.RESTART))
    for lib in (lua51, lua54):
        effects(lib)
        rt = runtime(lib)
        rt.execute("local mod={stats={}}\n" + code + "\n" + fixture("unit.lua"), name="@cb07/unit.lua")
        print("PASS CB07", rt.lua_implementation, "driver, ownership, catalog and timer")


def integration(path):
    package = cb.make(path)
    assert cb.make(path) == package
    manifest = json.loads(package.with_name("manifest.json").read_bytes())
    assert manifest["zip"] == cb.sha(package.read_bytes())
    assert manifest["before"] == cb.BEFORE and manifest["after"] == cb.AFTER
    with zipfile.ZipFile(package) as z:
        assert z.namelist() == [cb.MAIN, cb.CB]
        main, engine = (z.read(p).decode() for p in (cb.MAIN, cb.CB))
    assert "wp03_engine" not in main and "mod.arm115" not in main
    assert main.count(cb.FX.read_text("utf8")) == 1 and "mod.wb14.bracer_fx.ignite" in engine
    mocks = literals(ROOT / "test_wb14.py", {"MOCK_HEADER", "TESTS", "HOSTED_ENGINE_STUB"})
    tick, marker, _ = mocks["TESTS"].partition("-- 1. Bootstrap")
    assert marker and mocks["MOCK_HEADER"].count("local wpType=10") == 1
    stub = mocks["HOSTED_ENGINE_STUB"]
    stub = stub[stub.index('package.loaded["wb14.wp09_engine"]'):]
    assert "wp03" not in stub
    setup = fixture("setup.lua")
    boot, marker, _ = setup.partition("local function observer()")
    assert marker
    driver = fixture("driver.lua")
    model = fixture("model.lua").replace("-- MODEL CASES", """
        keyState[71]=true;tick(5,.016);keyState[71]=false;tick(1,.016)
        assert(b.is_active() and s.serial==1 and s.reserve==400)
    """)
    total = 0
    for lib in (lua51, lua54):
        for first in (9, 10, 3):
            header = mocks["MOCK_HEADER"].replace("local wpType=10", f"local wpType={first}")
            cases = ["hud", "missing", "foreign", "catalog", "no_selector"]
            if first == 9:
                cases.append("boot")
            if lib == lua54:
                cases.extend(["sword", "axe", "stowed", "invalid", "reject", "switch", "replay", "ignition"])
                cases.extend([
                    "g_sword", "g_axe", "g_stowed", "g_hold", "g_twice",
                    "g_empty", "g_zero_layers", "g_no_draw", "g_tent", "g_disabled",
                    "g_expire", "g_stale", "g_swap", "g_lost", "g_reject",
                    "g_shrink", "g_late_block", "g_miss", "g_pause",
                ])
            faults = ["normal", "setter", "race", "reload", "observer", "draw", "takeover", "charge"]
            for mode in cases + faults:
                rt = runtime(lib)
                rt.globals().cb_case = mode
                rt.globals().failure_case = mode
                rt.execute("package.preload['wb14.wp09_engine']=function(...)\n" +
                           engine + "\nend" if lib == lua54 else stub)
                parts = (header, "local mod=(function()", main, "end)()", tick,
                         boot if mode == "boot" else setup, model if mode in faults else driver)
                try:
                    rt.execute("\n".join(parts), name="@cb07/integration.lua")
                except Exception:
                    print("Failed", rt.lua_implementation, first, mode)
                    raise
                total += 1
            print("PASS", rt.lua_implementation, first, len(cases), "driver/UI and", len(faults), "model")
    print("PASS", total, cb.VERSION, "integration cases", manifest["zip"])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--hud02", type=Path, help="Run full integration with a local HUD02 archive")
    args = parser.parse_args()
    standalone()
    if args.hud02:
        integration(args.hud02)
