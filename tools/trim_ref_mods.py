"""Conservative dependency-closure trimmer for LongSwordBoost (5231 v2.0.9) and ChargeBladeBoost (5083 v2.0.6).

Reads raw downloads from D:\\Download (read-only) and writes cleaned Fluffy zips to wb14/dist/.
"""
from __future__ import annotations

import hashlib
import json
import re
import zipfile
from pathlib import Path

WB14_ROOT = Path(__file__).resolve().parents[1]
DIST_DIR = WB14_ROOT / "dist"
DIST_DIR.mkdir(parents=True, exist_ok=True)

LS_SRC = Path(r"D:\Download\LongSwordBoost 5231 2.0.9 2026-12-13T23-02Z 6WNeV4ZBJ.zip")
CB_SRC = Path(r"D:\Download\ChargeBladeBoost 5083 2.0.6 2026-12-13T23-01Z iBblNGuTU.zip")

LS_OUT = DIST_DIR / "WB14-Ref-Wp03-LongSword-2.0.9-Trimmed.zip"
CB_OUT = DIST_DIR / "WB14-Ref-Wp09-ChargeBlade-2.0.6-Trimmed.zip"
REPORT_OUT = DIST_DIR / "trim_report.json"

LS_DEAD_MOTIONS = re.compile(r"ls_radiance_v(2[3-9]|3[0-7])|ls_gesture_v1")
DEAD_VERSION_TAGS = ("v0619c", "v0619d", "v0619e", "v0623a", "v0623b", "v0623e", "v201b")


def sha256(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def extract_strings(blob: bytes) -> set[str]:
    out = set()
    for m in re.findall(rb"(?:[A-Za-z0-9_/.\-]\x00){4,}", blob):
        out.add(m.decode("utf-16le", "ignore").lower())
    for m in re.findall(rb"[A-Za-z0-9_/.\-]{5,}", blob):
        out.add(m.decode("ascii", "ignore").lower())
    return out


def trim_mod(src: Path, dst: Path, prefix: str, lua_rel: str) -> dict:
    assert src.is_file(), f"Missing source archive: {src}"
    with zipfile.ZipFile(src, "r") as zin:
        infos = [i for i in zin.infolist() if not i.is_dir()]
        lua_text = zin.read(lua_rel).decode("utf-8", "replace")
        lua_lo = lua_text.lower()

        # Pass 1: determine kept files before transitive .efx -> .tex/.uvs scan
        tentative_keep: list[zipfile.ZipInfo] = []
        removed: list[dict] = []
        pending_tex_uvs: list[tuple[zipfile.ZipInfo, str]] = []

        for info in infos:
            rel = info.filename[len(prefix):] if info.filename.startswith(prefix) else info.filename
            rlo = rel.lower()

            if rlo == "modinfo.ini" or rlo.startswith(("reframework/autorun/", "reframework/fonts/")):
                tentative_keep.append(info)
                continue

            if rlo.startswith("reframework/images/"):
                folder = rlo.split("/")[2]
                if folder in lua_lo:
                    tentative_keep.append(info)
                else:
                    removed.append({"path": rel, "size": info.file_size, "reason": f"image folder '{folder}' unreferenced in Lua"})
                continue

            if LS_DEAD_MOTIONS.search(rlo):
                removed.append({"path": rel, "size": info.file_size, "reason": "superseded motion bank/list version"})
                continue

            if rlo.endswith((".tex.241106027", ".uvs.8")):
                pending_tex_uvs.append((info, rel))
                continue

            if rlo.endswith(".efx.5571972"):
                fn = rlo.split("/")[-1]
                dead_tag = next((t for t in DEAD_VERSION_TAGS if t in fn and t not in lua_lo), None)
                if dead_tag:
                    removed.append({"path": rel, "size": info.file_size, "reason": f"dead VFX tag '{dead_tag}' unreferenced in Lua"})
                    continue

            tentative_keep.append(info)

        # Pass 2: transitive binary closure for .tex / .uvs referenced by kept .efx/.motbank/.user
        kept_efx_strings: set[str] = set()
        for info in tentative_keep:
            if info.filename.lower().endswith((".efx.5571972", ".motbank.4", ".user.3")):
                kept_efx_strings.update(extract_strings(zin.read(info)))

        for info, rel in pending_tex_uvs:
            stem = rel.lower().replace("natives/stm/", "")
            base = re.sub(r"\.(tex\.241106027|uvs\.8)$", "", stem)
            fname = base.split("/")[-1]
            if (stem in lua_lo or base in lua_lo or fname in lua_lo
                    or any(fname in s for s in kept_efx_strings)):
                tentative_keep.append(info)
            else:
                removed.append({"path": rel, "size": info.file_size, "reason": "texture/uvs unreferenced by Lua or any kept EFX"})

        kept_bytes = sum(i.file_size for i in tentative_keep)
        removed_bytes = sum(r["size"] for r in removed)

        payload = {i.filename: zin.read(i) for i in tentative_keep}
        with zipfile.ZipFile(dst, "w", compression=zipfile.ZIP_DEFLATED) as zout:
            for i in tentative_keep:
                zi = zipfile.ZipInfo(i.filename, (2026, 12, 14, 0, 0, 0))
                zout.writestr(zi, payload[i.filename], compress_type=zipfile.ZIP_DEFLATED)

        with zipfile.ZipFile(dst, "r") as zchk:
            assert zchk.testzip() is None, f"Zip corruption in {dst}"
            assert len(zchk.namelist()) == len(tentative_keep)

    return {
        "source": str(src),
        "output": str(dst),
        "output_sha256": sha256(dst.read_bytes()),
        "output_zip_bytes": dst.stat().st_size,
        "kept_files": len(tentative_keep),
        "kept_uncompressed_bytes": kept_bytes,
        "removed_files": len(removed),
        "removed_uncompressed_bytes": removed_bytes,
        "removed_sample": removed[:40],
    }


def main():
    rep = {
        "long_sword": trim_mod(
            LS_SRC, LS_OUT, "LongSwordBoost/", "LongSwordBoost/reframework/autorun/mhwilds_long_sword_boost.lua"
        ),
        "charge_blade": trim_mod(
            CB_SRC, CB_OUT, "ChargeBladeBoost/", "ChargeBladeBoost/reframework/autorun/mhwilds_charge_blade_boost.lua"
        ),
    }
    REPORT_OUT.write_text(json.dumps(rep, indent=2, ensure_ascii=False), encoding="utf-8")
    for k, v in rep.items():
        print(
            f"{k}: kept={v['kept_files']} ({v['kept_uncompressed_bytes']/1048576:.2f} MB), "
            f"removed={v['removed_files']} ({v['removed_uncompressed_bytes']/1048576:.2f} MB), "
            f"zip={v['output_zip_bytes']/1048576:.2f} MB"
        )


if __name__ == "__main__":
    main()
