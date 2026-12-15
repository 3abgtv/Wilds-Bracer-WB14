"""L1 Universal RE Engine motbank.4 compiler and Wp10 Beta asset stager."""
from __future__ import annotations

import shutil
import struct
from pathlib import Path

WB14_ROOT = Path(__file__).resolve().parents[1]
LOCAL_ALL_WP = WB14_ROOT.parent / "phase2" / "local" / "all_weapons"
DEFAULT_UVAR = "Motion/Player/Decorate/UserVariable/Player_UserVariable.uvar"


def build_motbank_v4(entries: list[tuple[int, str, int]], uvar_path: str | None = DEFAULT_UVAR) -> bytes:
    """Build a byte-accurate RE Engine mbnk v4 (.motbank.4) binary.

    Args:
        entries: List of (bank_id, motlist_resource_path_no_ext, bank_type).
        uvar_path: Optional .uvar path string (UTF-16LE).
    """
    assert entries, "motbank requires at least 1 entry"
    buf = bytearray(0x28)
    struct.pack_into("<I4s", buf, 0, 4, b"mbnk")

    if uvar_path:
        uvar_off = len(buf) + 4  # matches 0x2c observed in ls_musou_v22.motbank.4
        buf.extend(b"\x00" * 4)
        buf.extend(uvar_path.encode("utf-16le") + b"\x00\x00")
    else:
        uvar_off = 0

    while len(buf) % 16 != 0:
        buf.append(0)

    entry_off = len(buf)
    buf.extend(b"\x00" * (24 * len(entries)))

    str_offsets = []
    for _, path_str, _ in entries:
        str_offsets.append(len(buf))
        clean = path_str.replace("\\", "/")
        if clean.endswith(".motlist.992"):
            clean = clean[:-4]
        buf.extend(clean.encode("utf-16le") + b"\x00\x00")

    struct.pack_into("<QQQ", buf, 0x10, entry_off, uvar_off, 0)
    struct.pack_into("<I", buf, 0x28, len(entries))

    for i, (bank_id, _, bank_type) in enumerate(entries):
        struct.pack_into("<QIIQ", buf, entry_off + 24 * i, str_offsets[i], bank_id, bank_type, 0)

    return bytes(buf)


def parse_motbank_v4(data: bytes) -> dict:
    ver, magic = struct.unpack_from("<I4s", data, 0)
    assert ver == 4 and magic == b"mbnk", f"Invalid mbnk v4 header: ver={ver} magic={magic}"
    entry_off, uvar_off, unk = struct.unpack_from("<QQQ", data, 0x10)
    cnt = struct.unpack_from("<I", data, 0x28)[0]
    uvar = ""
    if uvar_off:
        uvar = data[uvar_off:entry_off].decode("utf-16le", "ignore").split("\0")[0]
    parsed = []
    for i in range(cnt):
        poff, bid, btype, z = struct.unpack_from("<QIIQ", data, entry_off + 24 * i)
        assert z == 0
        s = data[poff:].decode("utf-16le", "ignore").split("\0")[0]
        parsed.append({"bank_id": bid, "bank_type": btype, "path": s})
    return {"version": ver, "uvar": uvar, "entries": parsed}


def stage_wp10() -> Path:
    import sys

    src_motlist = LOCAL_ALL_WP / "wbex10.motlist.992"
    assert src_motlist.is_file(), f"Missing Wp10 converted motlist: {src_motlist}"
    out_dir = WB14_ROOT / "assets" / "wp10" / "natives" / "stm" / "wb_boost" / "wp10"
    out_dir.mkdir(parents=True, exist_ok=True)

    analysis_dir = WB14_ROOT.parent / "分析记录"
    tools_dir = Path(__file__).resolve().parent
    for d in (str(analysis_dir), str(tools_dir)):
        if d not in sys.path:
            sys.path.insert(0, d)

    import audit  # noqa: E402
    from build_motlist_clip import graft_motlist_clips, validate_motlist_992_clips  # noqa: E402

    retail_idx = audit.index(audit.r)
    donor_key = audit.key("natives/stm/motion/player/weapon/wp10/wp10_00/wp10_00.motlist.992")
    retail_donor = audit.data(retail_idx[donor_key])

    # Graft native Retail Wp10 CLIPs (hitbox AttackCol + hitstop + VFX + SFX + Dodge):
    #   mot_id 8  (wpEX10_00_010 Boosted Offset Spiral) <- wp10_00_267 (cHoldAttackSuper, 5 CLIPs)
    #   mot_id 24 (wpEX10_00_024 Kinsect Slash Combo)   <- wp10_00_257 (cBatonSSlashSuper, 4 CLIPs)
    grafted = graft_motlist_clips(src_motlist.read_bytes(), retail_donor, {8: 267, 24: 257})
    clip_stats = validate_motlist_992_clips(grafted)
    assert clip_stats["validated_mots"] == 2 and clip_stats["total_clips"] == 9, clip_stats

    dst_motlist = out_dir / "wb10_ex.motlist.992"
    dst_motlist.write_bytes(grafted)

    mb_bytes = build_motbank_v4([(9600, "wb_boost/wp10/wb10_ex.motlist", 0)], DEFAULT_UVAR)
    dst_motbank = out_dir / "wb10_ex.motbank.4"
    dst_motbank.write_bytes(mb_bytes)

    parsed = parse_motbank_v4(dst_motbank.read_bytes())
    assert parsed["uvar"] == DEFAULT_UVAR
    assert parsed["entries"] == [{"bank_id": 9600, "bank_type": 0, "path": "wb_boost/wp10/wb10_ex.motlist"}]
    print(
        f"Wp10 bank staged OK: {dst_motbank} ({len(mb_bytes)} B), "
        f"motlist={dst_motlist.stat().st_size} B (clips={clip_stats['total_clips']})"
    )
    return dst_motbank


if __name__ == "__main__":
    stage_wp10()
