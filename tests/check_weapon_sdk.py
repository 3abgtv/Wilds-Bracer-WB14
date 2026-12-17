"""Verify registered player capabilities, the production payment gate and real weapon routes."""
import argparse
from copy import deepcopy
import json
from pathlib import Path
import shutil
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT/"tests")]
import check_player as h
from bench.existing import lua51, lua54, runtime
from bench import wb
import build
from tools import build_player as player, player_registry as registry

GATE = ("blocked invalid_route wrong_route unused past_window activation restart reentrant payment_error "
        "payment_rejected fake_success permission_only after_payment foreign_ledger nested_pause nested_generation nested_switch generation "
        "expired clock_back serial lost_stock pause tent menu disabled owner control orphan cancel tamper "
        "other_weapon swap_back shutdown").split()


def manifests():
    slots = wb.inspect_slots(build)["slots"]
    assert len(slots) == 14 and all(not s["observer_writes"] for s in slots.values())
    assert slots["wp03"]["player"] == "external_1.15" and slots["wp03"]["routes"] == {}
    assert slots["wp02"]["player"] == "none" and slots["wp02"]["diagnostics"] == "wp02_diagnostics.lua"
    assert {k: v["routes"] for k,v in slots.items() if v["routes"]} == registry.APPROVED
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        folder = root/"docs/registry"
        shutil.copytree(ROOT/"docs/registry", folder)
        path = folder/"player_adapters.json"
        original = json.loads(path.read_bytes())
        assert set(registry.load(player.VERSION, root)) == {"wp09", "wp10"}
        cases = [
            (("sdk",), "1.0.0"), (("adapters",), []),
            (("adapters", 0, "id"), "wp03"), (("adapters", 0, "id"), "wp02"),
            (("adapters", 0, "hud"), "D2D"), (("adapters", 0, "bracer_animation"), "force_common"),
            (("adapters", 1, "permissions"), ["write"]), (("adapters", 0, "module"), "../engine.lua"),
            (("adapters", 1, "routes", "spiral"), "boost"), (("adapters", 1, "resources", "motion"), [9320]),
            (("adapters", 0, "resources", "effect"), [registry.GAUNTLET+"009"]),
            (("adapters", 1, "resources", "sound"), [1]), (("adapters", 0, "resources", "sound"), [True]),
            (("adapters", 1, "resources", "motion"), [9600, 9600]), (("adapters", 0, "resources", "sound"), []),
            (("adapters", 1, "evidence", 0, "motion"), 999), (("adapters", 0, "evidence"), []),
            (("adapters",), original["adapters"] * 2),
        ]

        def reject(raw):
            path.write_bytes(raw)
            try:
                registry.load(player.VERSION, root)
            except ValueError:
                return
            raise AssertionError("unsafe player manifest accepted")

        reject(path.read_bytes().replace(b'"sdk":', b'"sdk":"bad","sdk":'))
        for keys, value in cases:
            data = deepcopy(original)
            obj = data
            for key in keys[:-1]:
                obj = obj[key]
            obj[keys[-1]] = value
            reject(json.dumps(data).encode())
        print("PASS", len(cases)+1, "player registry refusals")


def run(lib, host, engine):
    code = (ROOT/"tests/weapon_sdk.lua").read_text(encoding="utf8")
    assert "DRAFT_INTENT" not in host and "-- OBSERVER wp02" not in host and "entry_mode" not in host
    for weapon in ("wp09", "wp10"):
        for mode in GATE:
            h.case(lib, host, engine, 10, mode, code, h.BOOT, weapon=weapon)
    print("PASS", runtime(lib).lua_implementation, 2*len(GATE), "production SDK scenarios",
          "packaged engine" if engine else "host bridge")


def cb_cases(host, engine):
    expected = {"sword": 2, "axe": 2, "g_twice": 3, "g_hold": 1, "g_stowed": 1,
                "g_sword": 1, "g_axe": 1, "g_shrink": 0, "g_lost": 0, "g_miss": 0,
                "g_reject": 0, "reject": 0, "switch": 0}
    source = h.fixture("driver.lua")
    for mode, total in expected.items():
        script = "local function replay()\n" + source + "\nend\nreplay()\n" + """
            mod.weapon_sdk.sync()
            local st=mod.stats.weapon_sdk
            assert(st.paid==expected and not st.pending,cb_case.." / "..st.paid)
        """
        h.case(lua54, host, engine, 9, mode, script, expected=total)
    print("PASS", len(expected), "packaged G and Z receipt counts")


if __name__ == "__main__":
    if not __debug__:
        raise SystemExit("Run without -O")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release", type=Path)
    args = parser.parse_args()
    manifests()
    host = player.host().decode()
    for lib in (lua51, lua54):
        run(lib, host, None)
    if args.release:
        _, scripts, _ = player.inputs(args.release)
        assert host == scripts[player.MAIN].decode()
        engine = scripts[player.ENGINE].decode()
        run(lua54, host, engine)
        cb_cases(host, engine)
