"""Run rc.2 observer gap probes and the offline-only weapon receipt proposal."""
import argparse
import csv
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
DRAFT = ROOT / "tests/sdk_draft"
sys.path[:0] = [str(ROOT), str(ROOT / "tests")]
import build
import check_player as harness
from bench import sdk_status
from bench.existing import runtime, lua51, lua54

AVAILABILITY = (
    "missing_provider no_adapter invalid_ability disabled unknown_condition zero_is_known "
    "mid_activation uncertain_restart provider_loss pause_tent withdraw"
).split()
ROUTES = (
    "activation restart ordinary draw both empty bad_fields foreign expiry interrupted rejected "
    "unknown cancel pause tent serial swap_back lost_stock late_frame "
    "blocked_edge payment_refused stale_generation"
).split()


def observe_package():
    assert build.L0_SDK_VERSION == build.L0_VERSION == sdk_status.FORMAT
    with tempfile.TemporaryDirectory() as tmp:
        package = build.build_l0(Path(tmp))
        entry = "reframework/autorun/wb14_l0_native2.lua"
        with ZipFile(package) as z:
            assert z.namelist() == ["modinfo.ini", entry]
            main = z.read(entry).decode()
        digest = build.sha256(package.read_bytes())
    assert main.count("-- OBSERVER wp02\n") == 1
    assert all(s not in main for s in ("changeActionRequest", "changeMotion(", "set_field(",
               "wp03_engine", "wp09_engine", "gate.resolve", "confirmed_entry", "DRAFT_INTENT"))
    return main, digest


def freeze(value, depth=0):
    if value is None or type(value) in (int, str, float, bool):
        return value
    assert depth < 12
    return {k: freeze(v, depth+1) for k, v in value.items()}


def check_snapshot(label, mode, stats):
    # Read the real status structure of the packaged code. No fixture addresses
    # or history records are retained in the output report.
    view = {k: freeze(stats[k]) for k in ("version", "ready", "player", "native2", "boost")}
    report = sdk_status.summarize(view)
    assert set(report) == {"weapon", "ability", "observation", "gauge", "serial", "request", "frame"}
    if label == "shutdown":
        assert report["observation"] == "not_ready"
    else:
        assert report["weapon"] == "wp02"
    if label == "unavailable" or (mode == "missing_provider" and label != "shutdown"):
        assert report["ability"] == "unavailable" and report["gauge"] is None
    if label.startswith("edge_") and mode == "no_adapter":
        assert report["ability"] == "observed" and report["gauge"] == 231.5
        assert report["request"] == {"kind": label[5:], "result": "unavailable"}
        last = view["boost"]["last_request"]
        last["weapon"] = "wp09"
        assert not sdk_status.summarize(view)["request"]
        last["weapon"] = "wp02"
        last["frame"] -= 1
        assert not sdk_status.summarize(view)["request"]
        view["player"]["active_wp"] = 9
        assert sdk_status.summarize(view)["gauge"] is None
    else:
        assert report["request"] is None
    if label == "final" and mode == "zero_is_known":
        assert report["gauge"] == 0
    if label in ("paused", "tent", "attached", "activated", "uncertain"):
        assert report["observation"] == label
    if label == "activated":
        assert report["serial"] == 1
        view["boost"]["serial"] += 1
        assert sdk_status.summarize(view)["serial"] is None
    else:
        assert report["serial"] is None
    if label in ("incomplete", "disabled", "paused", "tent", "shutdown"):
        assert report["gauge"] is None
    return report


def observer_cases(lib, main):
    header = harness.MOCK["MOCK_HEADER"].replace("local wpType=10", "local wpType=2")
    script = "\n".join((header, "local mod=load_observer()", harness.TICK,
                        (DRAFT / "availability.lua").read_text("utf8")))
    examples = {}
    for mode in AVAILABILITY:
        rt = runtime(lib)
        env = rt.globals()
        env.scenario = mode
        env.load_observer = rt.execute("return function()\n" + main + "\nend", name="@sdk/observer.lua")
        seen = {}

        def capture(label, stats):
            seen[label] = check_snapshot(label, mode, stats)

        env.capture = capture
        rt.execute(script, name="@sdk/" + mode + ".lua")
        assert "shutdown" in seen
        examples[mode] = seen["edge_driver"] if mode in ("missing_provider", "no_adapter") else seen["final"]
    return examples


def weapon_cases(lib, host, engine=None):
    block = (DRAFT / "intent.lua").read_text("utf8")
    template = (DRAFT / "routes.lua").read_text("utf8")
    assert template.count("-- DRAFT_INTENT") == 1
    cases = template.replace("-- DRAFT_INTENT", block)
    assert block not in host and "confirmed_entry" not in host
    assert "wp03_engine" not in host and "-- OBSERVER wp02" not in host
    for name in ("wp09", "wp10"):
        for mode in ROUTES:
            harness.case(lib, host, engine, 10, mode, cases, route=name)
    return len(ROUTES) * 2


def diagnostic_cli():
    sample = {"version": sdk_status.FORMAT, "ready": True, "player": {"active_wp": 2.0},
              "native2": {"samples": 1, "latest": {"weapon": "wp02", "state": "unavailable",
                          "hunter": 987654321, "gauge": 555}},
              "boost": {"requests": 0, "submitted": 0, "state": "unavailable"}}
    with tempfile.TemporaryDirectory() as tmp:
        path = Path(tmp) / "status.json"
        for value in (sample, {**sample, "native2": {}}, {**sample, "version": "1.0.0"}, None):
            raw = json.dumps(value).encode() if value else b'{"version":'
            path.write_bytes(raw)
            run = subprocess.run([sys.executable, "-B", str(ROOT/"bench/sdk_status.py"), str(path)],
                                 capture_output=True, check=False)
            assert path.read_bytes() == raw
            if value is sample:
                assert run.returncode == 0 and b"987654321" not in run.stdout
                view = json.loads(run.stdout)
                assert view["weapon"] == "wp02" and view["gauge"] is None
            else:
                assert run.returncode == 2 and not run.stdout
    print("PASS read-only CLI, redaction, foreign status, wrong version and partial JSON")


def inventory():
    with (ROOT / "docs/registry/weapons.csv").open(encoding="utf-8-sig", newline="") as f:
        rows = list(csv.DictReader(f))
    assert [r["key"] for r in rows] == [f"wp{i:02d}" for i in range(14)]
    observers = sorted(build.l0_observers())
    assert "wp02" in observers and not set(observers) & {"wp03", "wp09", "wp10"}
    assert next(r for r in rows if r["key"] == "wp02")["owner"] == "@3abgtv"
    return {"observer_modules": observers, "external_115": ["wp03"],
            "existing_weapon_tests": ["wp09", "wp10"],
            "open_slots": [r["key"] for r in rows if r["status"] == "open"]}


def main():
    if not __debug__:
        raise SystemExit("Run without -O")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--release", type=Path, help="Also use the verified player Charge Blade script")
    parser.add_argument("--report", action="store_true", help="Save a local JSON summary under dist/sdk-prep")
    args = parser.parse_args()
    observer, digest = observe_package()
    diagnostic_cli()
    host = harness.player.host().decode()
    report = dict(sdk=sdk_status.FORMAT, observer_sha256=digest, player_host_sha256=build.sha256(host.encode()),
                  scope="offline_only", registry=inventory(), results=[])
    for lib in (lua51, lua54):
        samples = observer_cases(lib, observer)
        assert samples == report.setdefault("examples", samples)
        count = weapon_cases(lib, host)
        report["results"].append(dict(lua=runtime(lib).lua_implementation, packaged_cb=False,
                                      observer=len(samples), draft=count))
    if args.release:
        scripts = harness.player.inputs(args.release)[1]
        assert scripts[harness.cb.MAIN] == host.encode()
        engine = scripts[harness.cb.CB]
        count = weapon_cases(lua54, host, engine.decode())
        report["results"].append(dict(lua="Lua 5.4", packaged_cb=True, observer=0, draft=count))
        report["player_cb_sha256"] = build.sha256(engine)
    for result in report["results"]:
        print("PASS", result["lua"], result["observer"], "observer,", result["draft"], "draft,",
              "packaged CB" if result["packaged_cb"] else "bridge")
    print("Observer SDK", digest)
    if args.report:
        folder = ROOT / "dist/sdk-prep"
        folder.mkdir(parents=True, exist_ok=True)
        raw = json.dumps(report, ensure_ascii=False, sort_keys=True, indent=2, allow_nan=False) + "\n"
        name = folder / ("readiness-" + build.sha256(raw.encode())[:12] + ".json")
        if not name.exists():
            with name.open("xb") as out:
                out.write(raw.encode())
        assert name.read_bytes() == raw.encode()
        print("Report", name.relative_to(ROOT))


if __name__ == "__main__":
    main()
