"""L1 RE Engine .motlist.992 / CLIP / tree inspector, tree builder & multi-rig .motbank.4 compiler."""
from __future__ import annotations

import argparse
import json
import struct
import sys
from pathlib import Path

TOOLS_DIR = Path(__file__).resolve().parent
WB14_ROOT = TOOLS_DIR.parent
if str(TOOLS_DIR) not in sys.path:
    sys.path.insert(0, str(TOOLS_DIR))

from build_motbank import DEFAULT_UVAR, build_motbank_v4, parse_motbank_v4


def _read_utf16_z(data: bytes, offset: int, max_bytes: int = 256) -> str:
    if offset <= 0 or offset >= len(data):
        return ""
    chunk = data[offset : offset + max_bytes]
    out = []
    for i in range(0, len(chunk) - 1, 2):
        ch = struct.unpack_from("<H", chunk, i)[0]
        if ch == 0:
            break
        out.append(chr(ch))
    return "".join(out)


def parse_motlist_992(data: bytes) -> dict:
    """Parse an RE Engine .motlist.992 binary header, slots, mot/tree entries, and embedded CLIP blocks."""
    assert len(data) >= 0x38, "Data too short for motlist.992"
    ver, magic = struct.unpack_from("<I4s", data, 0)
    assert ver == 992 and magic == b"mlst", f"Invalid mlst v992 header: ver={ver} magic={magic}"
    slot_tbl_off, end_tbl_off, name_off, pad_q = struct.unpack_from("<4Q", data, 0x10)
    slot_count = struct.unpack_from("<I", data, 0x30)[0]
    name = _read_utf16_z(data, name_off)

    slots = []
    unique_mots = {}
    unique_trees = {}
    clip_blocks = []

    for i in range(slot_count):
        off = struct.unpack_from("<Q", data, slot_tbl_off + 8 * i)[0]
        kind = "empty"
        sub_ver = None
        sub_magic = ""
        if off and off + 8 <= len(data):
            sub_ver, raw_mag = struct.unpack_from("<I4s", data, off)
            sub_magic = raw_mag.decode("latin1")
            if raw_mag == b"mot ":
                kind = "mot"
                unique_mots[off] = i
            elif raw_mag in (b"tree", b"mtre"):
                kind = "tree"
                unique_trees[off] = i
            else:
                kind = sub_magic
        slots.append({"index": i, "offset": off, "kind": kind, "sub_ver": sub_ver})

    # Scan for all CLIP blocks in payload
    pos = 0
    while True:
        idx = data.find(b"CLIP", pos)
        if idx < 0:
            break
        clip_blocks.append(idx)
        pos = idx + 4

    return {
        "version": ver,
        "name": name,
        "slot_table_off": slot_tbl_off,
        "end_table_off": end_tbl_off,
        "slot_count": slot_count,
        "slots": slots,
        "unique_mot_count": len(unique_mots),
        "unique_tree_count": len(unique_trees),
        "clip_count": len(clip_blocks),
        "clip_offsets": clip_blocks[:16],
        "bytes": len(data),
    }


def _align16(buf: bytearray) -> None:
    while len(buf) % 16 != 0:
        buf.append(0)


def relocate_clip_block(donor_buf: bytes, donor_mot_off: int, new_p48: int) -> tuple[bytes, int]:
    """Copy and relocate a MOT v932 CLIP block (`[old_p48 : old_p88]`) to `new_p48`."""
    assert new_p48 % 16 == 0 and new_p48 > 0, f"new_p48 must be 16B-aligned positive offset, got {new_p48}"
    mver, mmag = struct.unpack_from("<I4s", donor_buf, donor_mot_off)
    assert mmag == b"mot " and mver == 932, f"Unsupported donor MOT: ver={mver} magic={mmag}"
    old_p48 = struct.unpack_from("<Q", donor_buf, donor_mot_off + 48)[0]
    old_p88 = struct.unpack_from("<Q", donor_buf, donor_mot_off + 88)[0]
    clip_cnt = donor_buf[donor_mot_off + 116]
    assert old_p48 > 0 and old_p88 > old_p48 and 1 <= clip_cnt <= 16, (
        f"Invalid donor CLIP span: p48={old_p48} p88={old_p88} cnt={clip_cnt}"
    )

    block = bytearray(donor_buf[donor_mot_off + old_p48 : donor_mot_off + old_p88])
    delta = new_p48 - old_p48

    def in_span(val: int) -> bool:
        return old_p48 <= val <= old_p88

    # 1. Top-level CLIP entry pointer table at [0 : 8 * clip_cnt]
    old_cps = list(struct.unpack_from(f"<{clip_cnt}Q", block, 0))
    for i, old_cp in enumerate(old_cps):
        assert old_p48 <= old_cp < old_p88, f"clip_entry[{i}] offset out of span: 0x{old_cp:x}"
        struct.pack_into("<Q", block, 8 * i, old_cp + delta)

    # 2. Relocate each clip_entry + CLIP v85 header + ExtraPropertyData footer
    for ci, old_cp in enumerate(old_cps):
        rel_cp = old_cp - old_p48
        assert rel_cp + 0x40 <= len(block), f"clip_entry[{ci}] truncated"
        old_co = struct.unpack_from("<Q", block, rel_cp + 0x08)[0]
        old_end_hdr = struct.unpack_from("<Q", block, rel_cp + 0x10)[0]

        rel_co = old_co - old_p48
        assert 0 <= rel_co and rel_co + 0x98 <= len(block), f"CLIP[{ci}] out of span: 0x{old_co:x}"
        c_mag, c_ver = struct.unpack_from("<4sI", block, rel_co)
        assert c_mag == b"CLIP" and c_ver == 85, f"Expected CLIP v85, got {c_mag} v{c_ver}"

        struct.pack_into("<Q", block, rel_cp + 0x08, old_co + delta)
        if in_span(old_end_hdr):
            struct.pack_into("<Q", block, rel_cp + 0x10, old_end_hdr + delta)

        # Read original ExtraPropertyData pointer before mutating +0x90
        old_ex = struct.unpack_from("<Q", block, rel_co + 0x90)[0]

        # Relocate CLIP v85 header pointers at +0x28..+0x90
        for off in range(0x28, 0x98, 8):
            v = struct.unpack_from("<Q", block, rel_co + off)[0]
            if in_span(v):
                struct.pack_into("<Q", block, rel_co + off, v + delta)

        # Relocate ExtraPropertyData at old_ex
        if in_span(old_ex) and old_ex < old_p88:
            rel_ex = old_ex - old_p48
            if rel_ex + 0x18 <= len(block):
                cnt1, cnt2 = struct.unpack_from("<II", block, rel_ex)
                old_ptr1, old_ptr2 = struct.unpack_from("<QQ", block, rel_ex + 0x08)
                if in_span(old_ptr1):
                    struct.pack_into("<Q", block, rel_ex + 0x08, old_ptr1 + delta)
                if in_span(old_ptr2):
                    struct.pack_into("<Q", block, rel_ex + 0x10, old_ptr2 + delta)
                total = cnt1 + cnt2
                if 0 < total <= 256 and old_p48 <= old_ptr1 < old_p88:
                    rel_ptr1 = old_ptr1 - old_p48
                    for k in range(total):
                        e_val_off = rel_ptr1 + 16 * k + 8
                        if e_val_off + 8 <= len(block):
                            v = struct.unpack_from("<Q", block, e_val_off)[0]
                            if in_span(v):
                                struct.pack_into("<Q", block, e_val_off, v + delta)

    return bytes(block), clip_cnt


def validate_motlist_992_clips(data: bytes) -> dict:
    """Validate every MOT with p48 > 0 has well-formed relocated CLIP v85 pointers."""
    parsed = parse_motlist_992(data)
    end_tbl = parsed["end_table_off"]
    validated_mots = 0
    total_clips = 0
    seen_mots = set()

    for slot in parsed["slots"]:
        mp = slot["offset"]
        if not mp or slot["kind"] != "mot" or mp in seen_mots:
            continue
        seen_mots.add(mp)
        mver, mmag = struct.unpack_from("<I4s", data, mp)
        assert mver == 932 and mmag == b"mot ", f"Bad MOT at 0x{mp:x}"
        p48 = struct.unpack_from("<Q", data, mp + 48)[0]
        p88 = struct.unpack_from("<Q", data, mp + 88)[0]
        clip_cnt = data[mp + 116]
        if p48 == 0:
            continue
        assert p48 < p88 and 1 <= clip_cnt <= 16, f"Bad MOT@0x{mp:x} p48=0x{p48:x} p88=0x{p88:x} cnt={clip_cnt}"
        cps = struct.unpack_from(f"<{clip_cnt}Q", data, mp + p48)
        for ci, cp in enumerate(cps):
            assert p48 <= cp < p88, f"MOT@0x{mp:x} clip[{ci}] cp=0x{cp:x} outside [0x{p48:x},0x{p88:x})"
            co = struct.unpack_from("<Q", data, mp + cp + 8)[0]
            assert p48 <= co < p88 and mp + co + 0x98 <= len(data), f"Bad co=0x{co:x}"
            assert data[mp + co : mp + co + 4] == b"CLIP", f"Missing CLIP magic at 0x{mp+co:x}"
            c_ver = struct.unpack_from("<I", data, mp + co + 4)[0]
            assert c_ver == 85, f"Unexpected CLIP ver {c_ver}"
            nxt = cps[ci + 1] if ci + 1 < clip_cnt else p88
            for off in range(0x28, 0x98, 8):
                v = struct.unpack_from("<Q", data, mp + co + off)[0]
                if v != 0:
                    assert co <= v <= nxt, f"MOT@0x{mp:x} clip[{ci}]+0x{off:02x}=0x{v:x} outside [0x{co:x},0x{nxt:x}]"
            ex = struct.unpack_from("<Q", data, mp + co + 0x90)[0]
            assert co <= ex < nxt, f"Bad ExtraPropertyData offset 0x{ex:x}"
            cnt1, cnt2 = struct.unpack_from("<II", data, mp + ex)
            ptr1, ptr2 = struct.unpack_from("<QQ", data, mp + ex + 8)
            for pv in (ptr1, ptr2):
                if pv:
                    assert co <= pv <= nxt, f"ExtraProp ptr 0x{pv:x} outside [0x{co:x},0x{nxt:x}]"
            for k in range(cnt1 + cnt2):
                ev = struct.unpack_from("<Q", data, mp + ptr1 + 16 * k + 8)[0]
                if p48 <= ev:
                    assert co <= ev <= nxt, f"ExtraProp entry[{k}] ptr 0x{ev:x} outside [0x{co:x},0x{nxt:x}]"
            total_clips += 1
        validated_mots += 1

    assert end_tbl <= len(data), "end_table past EOF"
    return {"validated_mots": validated_mots, "total_clips": total_clips}


def graft_motlist_clips(target_mlst: bytes, donor_mlst: bytes, mapping: dict[int, int]) -> bytes:
    """Graft native Retail v992 CLIP blocks from donor `mot_id`s onto target `mot_id`s."""
    t_info = parse_motlist_992(target_mlst)
    d_info = parse_motlist_992(donor_mlst)

    # Index donor mot_id -> mot_off using 72-byte end_table entries
    donor_by_id: dict[int, int] = {}
    for i in range(d_info["slot_count"]):
        ep = d_info["end_table_off"] + i * 72
        mot_id = struct.unpack_from("<H", donor_mlst, ep + 8)[0]
        mp = d_info["slots"][i]["offset"]
        if mp:
            donor_by_id[mot_id] = mp

    for _, d_id in mapping.items():
        assert d_id in donor_by_id, f"Donor mot_id {d_id} not found in donor motlist"

    cnt = t_info["slot_count"]
    slot_tbl = t_info["slot_table_off"]
    old_end_tbl = t_info["end_table_off"]
    end_entries = target_mlst[old_end_tbl:]

    # Map unique MOT offset -> list of slot indices & mot_ids
    slot_ptrs = [s["offset"] for s in t_info["slots"]]
    unique_offs = sorted({p for p in slot_ptrs if p > 0})
    off_to_mot_ids: dict[int, list[int]] = {p: [] for p in unique_offs}
    for i in range(cnt):
        mp = slot_ptrs[i]
        if mp:
            mid = struct.unpack_from("<H", target_mlst, old_end_tbl + i * 72 + 8)[0]
            off_to_mot_ids[mp].append(mid)

    first_mot_off = unique_offs[0]
    out = bytearray(target_mlst[:first_mot_off])
    _align16(out)

    new_off_map: dict[int, int] = {}
    for idx, mp in enumerate(unique_offs):
        stop = unique_offs[idx + 1] if idx + 1 < len(unique_offs) else old_end_tbl
        mids = off_to_mot_ids[mp]
        matched = [mapping[m] for m in mids if m in mapping]
        _align16(out)
        new_mp = len(out)
        new_off_map[mp] = new_mp

        if not matched:
            out.extend(target_mlst[mp:stop])
            continue

        assert len(set(matched)) == 1, f"Conflicting donor mappings for shared MOT@{mp}: {matched}"
        donor_mot_id = matched[0]
        donor_mp = donor_by_id[donor_mot_id]

        assert idx > 0, f"Cannot graft onto uidx==0 skeleton-bearing MOT@0x{mp:x} without skeleton relocation"
        sk_off = struct.unpack_from("<Q", target_mlst, mp + 16)[0]
        assert sk_off == stop - mp, f"Unexpected uidx={idx} MOT@0x{mp:x} p16=0x{sk_off:x} != span 0x{stop-mp:x}"
        old_p48 = struct.unpack_from("<Q", target_mlst, mp + 48)[0]
        old_p88 = struct.unpack_from("<Q", target_mlst, mp + 88)[0]
        assert old_p48 == 0, f"Expected clean CLIP-less target MOT (p48=0), got 0x{old_p48:x}"

        # Extract MOT name UTF-16LE string
        nm_start = mp + old_p88
        name_str = _read_utf16_z(target_mlst, nm_start)
        name_bytes = (name_str + "\x00").encode("utf-16le")

        mot = bytearray(target_mlst[mp : mp + old_p88])
        _align16(mot)
        new_p48 = len(mot)
        clip_blob, clip_cnt = relocate_clip_block(donor_mlst, donor_mp, new_p48)
        mot.extend(clip_blob)
        new_p88 = len(mot)
        mot.extend(name_bytes)
        unpadded_end = len(mot)
        _align16(mot)
        aligned_end = len(mot)

        struct.pack_into("<II", mot, 8, 0, unpadded_end)
        struct.pack_into("<Q", mot, 16, aligned_end)
        struct.pack_into("<Q", mot, 48, new_p48)
        struct.pack_into("<Q", mot, 88, new_p88)
        mot[116] = clip_cnt
        out.extend(mot)

    _align16(out)
    new_end_tbl = len(out)
    out.extend(end_entries)

    # Patch slot table and end_table pointer
    for i, old_p in enumerate(slot_ptrs):
        new_p = new_off_map[old_p] if old_p else 0
        struct.pack_into("<Q", out, slot_tbl + 8 * i, new_p)
    struct.pack_into("<Q", out, 24, new_end_tbl)

    res = bytes(out)
    validate_motlist_992_clips(res)
    return res


def extract_tree_payloads(data: bytes) -> list[bytes]:
    """Extract raw tree entry blobs from an existing *_tree.motlist.992 wrapper."""
    parsed = parse_motlist_992(data)
    offsets = sorted({s["offset"] for s in parsed["slots"] if s["kind"] == "tree" and s["offset"] > 0})
    if not offsets:
        return []
    out = []
    for idx, off in enumerate(offsets):
        nxt = offsets[idx + 1] if idx + 1 < len(offsets) else parsed["end_table_off"]
        assert nxt > off, f"Invalid tree entry bounds: {off}..{nxt}"
        out.append(data[off:nxt])
    return out


def build_multi_rig_banks(
    output_dir: Path,
    rig_specs: list[tuple[str, list[tuple[int, str, int]], str | None]],
) -> list[dict]:
    """Compile a coordinated set of multi-rig .motbank.4 files (e.g. hunter + weapon + shield).

    Each item in rig_specs is (filename, [(bank_id, motlist_res_path, bank_type), ...], uvar_path_or_none).
    """
    output_dir.mkdir(parents=True, exist_ok=True)
    built = []
    for fname, entries, uvar in rig_specs:
        blob = build_motbank_v4(entries, uvar if uvar is not None else DEFAULT_UVAR)
        dest = output_dir / fname
        dest.write_bytes(blob)
        parsed = parse_motbank_v4(blob)
        built.append({"file": str(dest), "bytes": len(blob), "entries": parsed["entries"]})
    return built


def self_test() -> dict:
    samples = {}
    candidates = [
        ("wbex10", WB14_ROOT.parent / "phase2" / "local" / "all_weapons" / "wbex10.motlist.992"),
        ("ls_radiance", WB14_ROOT / "assets" / "wp03" / "natives" / "stm" / "ls_boost" / "motion" / "ls_radiance_v45.motlist.992"),
        ("ls_radiance_tree", WB14_ROOT / "assets" / "wp03" / "natives" / "stm" / "ls_boost" / "motion" / "ls_radiance_v45_tree.motlist.992"),
    ]
    for label, p in candidates:
        assert p.is_file(), f"Missing motlist sample: {p}"
        info = parse_motlist_992(p.read_bytes())
        if label == "wbex10":
            assert info["slot_count"] == 43 and info["unique_mot_count"] == 40
        elif label == "ls_radiance":
            assert info["slot_count"] == 22 and info["clip_count"] == 38
        elif label == "ls_radiance_tree":
            assert info["slot_count"] == 10 and info["unique_tree_count"] == 10
            trees = extract_tree_payloads(p.read_bytes())
            assert len(trees) == 10 and all(t[4:8] in (b"tree", b"mtre") for t in trees)
        samples[label] = {
            "name": info["name"],
            "slot_count": info["slot_count"],
            "unique_mot_count": info["unique_mot_count"],
            "unique_tree_count": info["unique_tree_count"],
            "clip_count": info["clip_count"],
        }

    # Mathematical pointer-relocation proof: ls_double_v12 slot 0 -> slot 2 p48
    ls_dbl = (WB14_ROOT / "assets" / "wp03" / "natives" / "stm" / "ls_boost" / "motion" / "ls_double_v12.motlist.992").read_bytes()
    ls_info = parse_motlist_992(ls_dbl)
    p0 = ls_info["slots"][0]["offset"]
    p2 = ls_info["slots"][2]["offset"]
    p48_0 = struct.unpack_from("<Q", ls_dbl, p0 + 48)[0]
    p88_0 = struct.unpack_from("<Q", ls_dbl, p0 + 88)[0]
    p48_2 = struct.unpack_from("<Q", ls_dbl, p2 + 48)[0]
    p88_2 = struct.unpack_from("<Q", ls_dbl, p2 + 88)[0]
    ptrs_0 = struct.unpack_from("<5Q", ls_dbl, p0 + p48_0)
    ptrs_2 = struct.unpack_from("<5Q", ls_dbl, p2 + p48_2)

    # Relocate slot 0's clip[0], clip[3], clip[4] to slot 2's p48 + delta and verify EVERY pointer qword matches slot 2
    relo_0, cnt_0 = relocate_clip_block(ls_dbl, p0, p48_2)
    assert cnt_0 == 5
    # clip[0] has identical byte length between slot 0 and slot 2 -> verify every EXACT_DELTA pointer
    delta02 = p48_2 - p48_0
    assert delta02 == 0x6c00
    orig_c0 = ls_dbl[p0 + ptrs_0[0] : p0 + ptrs_0[1]]
    relo_c0 = relo_0[ptrs_0[0] - p48_0 : ptrs_0[1] - p48_0]
    slot2_c0 = ls_dbl[p2 + ptrs_2[0] : p2 + ptrs_2[1]]
    for q_off in range(0, len(orig_c0) - 7, 8):
        vo = struct.unpack_from("<Q", orig_c0, q_off)[0]
        vr = struct.unpack_from("<Q", relo_c0, q_off)[0]
        v2 = struct.unpack_from("<Q", slot2_c0, q_off)[0]
        if v2 - vo == delta02:
            assert vr == v2, f"clip[0]+0x{q_off:x} expected 0x{v2:x}, got 0x{vr:x}"
        else:
            assert vr == vo, f"clip[0]+0x{q_off:x} mutated non-pointer qword"
    samples["clip_reloc_proof"] = {"delta": hex(delta02), "slot0_to_slot2_clip0_verified": True}

    wb10_staged = WB14_ROOT / "assets" / "wp10" / "natives" / "stm" / "wb_boost" / "wp10" / "wb10_ex.motlist.992"
    if wb10_staged.is_file():
        wb10_bytes = wb10_staged.read_bytes()
        wb10_info = parse_motlist_992(wb10_bytes)
        if wb10_info["clip_count"] > 0:
            samples["wb10_staged_clips"] = validate_motlist_992_clips(wb10_bytes)

    # Verify multi-rig motbank roundtrip in memory
    mb = build_motbank_v4([(9601, "wb_boost/wp08/wb08_ex.motlist", 0), (9602, "wb_boost/wp08/wb08_sub.motlist", 1)], DEFAULT_UVAR)
    parsed_mb = parse_motbank_v4(mb)
    assert len(parsed_mb["entries"]) == 2
    samples["multi_rig_roundtrip"] = parsed_mb["entries"]
    return samples


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--inspect", type=Path, help="Inspect a .motlist.992 file")
    ap.add_argument("--self-test", action="store_true", help="Run L1 parser and compiler checks")
    args = ap.parse_args()
    if args.inspect:
        print(json.dumps(parse_motlist_992(args.inspect.read_bytes()), indent=2))
    else:
        res = self_test()
        print(json.dumps(res, indent=2, ensure_ascii=False))


if __name__ == "__main__":
    main()
