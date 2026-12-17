"""Summarize a saved L0 observer status without exposing addresses or reading game files."""
import argparse
import json
import math
from pathlib import Path

# The file format belongs to the observed SDK release. Require a schema review
# before accepting a newer version, even if that checkout can build it.
FORMAT = "2.0.0-rc.2"
STATES = {"no_status", "unavailable", "read_failed", "incomplete", "disabled", "unbound"}
BLOCKED = {"paused", "tent", "menu", "disabled", "no_player", "unbound", "weapon_clear"}
TRANSITIONS = {"idle", "activated", "active", "ended", "attached", "uncertain", "restarted"}
RESULTS = {"unavailable", "unconfirmed", "rejected", "adapter_error", "submitted"}


def table(value):
    return value if isinstance(value, dict) else {}


def integer(value):
    return (type(value) is int or (type(value) is float and value.is_integer())) and 0 <= value < 2**53


def number(value):
    return integer(value) or (type(value) is float and math.isfinite(value) and value >= 0)


def summarize(data):
    """Only co-report a request if *this* sample and the history agree."""
    if not isinstance(data, dict) or data.get("version") != FORMAT:
        raise ValueError("Expected an L0 observer status from " + FORMAT)
    if (not all(isinstance(data.get(k), dict) for k in ("player", "native2", "boost"))
            or not integer(data["native2"].get("samples")) or not integer(data["boost"].get("requests"))
            or not integer(data["boost"].get("submitted"))):
        raise ValueError("Expected the observer status, not a player or configuration file")
    row = table(data["native2"].get("latest"))
    boost = data["boost"]
    active = data["player"].get("active_wp")
    name = f"wp{int(active):02d}" if integer(active) and active < 14 else None
    out = {"weapon": name, "ability": "unknown", "observation": "no_sample",
           "gauge": None, "serial": None, "request": None, "frame": None}
    if data.get("ready") is not True:
        out["observation"] = "not_ready"
        return out
    if not name or name != row.get("weapon"):
        return out
    status, phase = row.get("state"), boost.get("state")
    if not isinstance(status, str) or not isinstance(phase, str):
        return out
    if status in STATES:
        out["ability"] = status
    elif status == "observed":
        out["ability"] = "observed"
    if phase in BLOCKED:
        out["observation"] = "ability_disabled" if status == "disabled" else phase
        return out
    if status != "observed":
        return out
    frame, condition, transition = row.get("frame_index"), row.get("condition"), row.get("transition")
    if (not integer(frame) or not integer(condition) or condition > 1
            or phase not in TRANSITIONS or phase != transition
            or (condition == 0) != (phase in ("idle", "ended"))
            or not number(row.get("gauge"))):
        out["observation"] = "incomplete"
        return out
    out.update(frame=frame, gauge=row["gauge"], observation=transition)
    serial = row.get("serial")
    if condition == 1:
        if (phase in ("active", "activated", "restarted") and row.get("continuous") is True
                and row.get("awaiting_receipt") is not True and integer(serial)
                and serial > 0 and integer(boost.get("serial")) and serial == boost["serial"]):
            out["serial"] = serial
        elif phase not in ("attached", "uncertain"):
            out["observation"] = "unconfirmed"
    last = table(boost.get("last_request"))
    result = last.get("result")
    if (name != "wp03" and last.get("weapon") == name and integer(last.get("frame"))
            and last["frame"] == frame and last.get("kind") in ("driver", "boost")
            and isinstance(result, str) and result in RESULTS and row.get("request") == result):
        out["request"] = {"kind": last["kind"], "result": result}
    return out


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("snapshot", type=Path, help="Copy of wb14_l0_native2_status.json")
    args = parser.parse_args()
    try:
        with args.snapshot.open("rb") as source:
            raw = source.read(4 * 1024 * 1024 + 1)
        if len(raw) > 4 * 1024 * 1024:
            raise ValueError("Status is larger than 4 MiB")
        summary = summarize(json.loads(raw))
    except (OSError, ValueError, RecursionError) as exc:
        parser.error(str(exc))
    print(json.dumps(summary, ensure_ascii=False, indent=2, allow_nan=False))


if __name__ == "__main__":
    main()
