"""Deterministic offline builder for WB14 L0 native HUD, Gauntlet 3D/EFX, and Wwise audio assets.

Strictly read-only inputs:
  - Local Beta PAK index + archives (MHWA Material/index/pak.db + MonsterHunterWildsBetatest)
  - Local Retail PAK archives (MonsterHunterWilds) for clean Retail RSZ/GUIR templates & zero-collision check
  - Local WB14 template (assets/wp03/natives/stm/ls_boost/sound/ls_gauntlet_v1.user.3)

Zero third-party DLLs, zero third-party code, zero Retail PAK hash overwrites.
"""
from __future__ import annotations

import argparse
import re
import sqlite3
import struct
import sys
from pathlib import Path

WB14_ROOT = Path(__file__).resolve().parent.parent
TOOLS_DIR = WB14_ROOT / "tools"
MHWA_TOOLS = Path(r"D:\工程\Wild Mods\MHWA Material\tools")
RETAIL_ROOT = Path(r"E:\SteamLibrary\steamapps\common\MonsterHunterWilds")
OUT_ROOT = WB14_ROOT / "assets" / "native_shared"

for p in (str(TOOLS_DIR), str(MHWA_TOOLS)):
    if p not in sys.path:
        sys.path.insert(0, p)

from build_motlist_clip import parse_motlist_992  # noqa: E402
from pakidx import (  # noqa: E402
    DEFAULT_DB,
    DEFAULT_GAME,
    load_modulus,
    path_key,
    read_pak_index,
    read_payload,
    to_signed,
)


def fnv1_32(name: str) -> int:
    h = 2166136261
    for b in name.lower().encode("ascii"):
        h = (h * 16777619) & 0xFFFFFFFF
        h ^= b
    return h


def pad4(buf: bytearray) -> None:
    while len(buf) % 4 != 0:
        buf.append(0)


def pad16(buf: bytearray) -> None:
    while len(buf) % 16 != 0:
        buf.append(0)


def encode_rsz_wstr(s: str) -> bytes:
    """Encode RSZ length-prefixed NUL-terminated UTF-16LE string padded to 4 bytes."""
    raw = (s + "\x00").encode("utf-16le")
    out = bytearray(struct.pack("<I", len(s) + 1) + raw)
    pad4(out)
    return bytes(out)


def load_retail_index() -> dict[int, tuple[Path, int, int, int, int]]:
    mod = load_modulus()
    idx: dict[int, tuple[Path, int, int, int, int]] = {}
    for rp in sorted(RETAIL_ROOT.glob("re_chunk_*.pak")):
        try:
            _, entries = read_pak_index(rp, mod)
            for h, off, cs, ds, fl, _ in entries:
                idx[h] = (rp, off, cs, ds, fl)
        except OSError:
            continue
    return idx


class PakReader:
    def __init__(self) -> None:
        self.con = sqlite3.connect(DEFAULT_DB)
        self.paks = {pid: name for pid, name in self.con.execute("SELECT id, name FROM pak")}
        self.retail_idx = load_retail_index()

    def beta(self, token: int | str) -> bytes:
        h = token if isinstance(token, int) else path_key(token)
        row = self.con.execute(
            "SELECT pak_id, offset, csize, dsize, flags FROM entry WHERE hash=?",
            (to_signed(h),),
        ).fetchone()
        assert row is not None, f"Missing Beta entry: {token!r}"
        return read_payload(DEFAULT_GAME / self.paks[row[0]], row[1], row[2], row[3], row[4])

    def retail(self, path: str) -> bytes:
        h = path_key(path)
        assert h in self.retail_idx, f"Missing Retail entry: {path}"
        rp, off, cs, ds, fl = self.retail_idx[h]
        return read_payload(rp, off, cs, ds, fl, verify=False)


# ---------------------------------------------------------------------------
# 1. Wwise SBNK + SoundBankListData.user.3
# ---------------------------------------------------------------------------

def patch_sbnk_bank_id(sbnk: bytes, stem: str) -> tuple[bytes, int, list[int]]:
    assert sbnk[:4] == b"BKHD", "Invalid Wwise sbnk header"
    bkhd_sz, wwise_ver = struct.unpack_from("<II", sbnk, 4)
    assert wwise_ver == 145, f"Expected Wwise v145, got {wwise_ver}"
    out = bytearray(sbnk)
    old_id = struct.unpack_from("<I", sbnk, 12)[0]
    plays = 0
    new_id = fnv1_32(stem)
    struct.pack_into("<I", out, 0x0C, new_id)

    events: list[int] = []
    pos = 8 + bkhd_sz
    while pos + 8 <= len(out):
        tag, sz = struct.unpack_from("<4sI", out, pos)
        if tag == b"HIRC" and sz >= 4:
            cnt = struct.unpack_from("<I", out, pos + 8)[0]
            q = pos + 12
            end = pos + 8 + sz
            for _ in range(cnt):
                if q + 9 > end:
                    raise ValueError("Truncated HIRC header")
                otype = out[q]
                osz, oid = struct.unpack_from("<II", out, q + 1)
                obj_end = q + 5 + osz
                if osz < 4 or obj_end > end or obj_end > len(out):
                    raise ValueError("Invalid HIRC object size")
                # v145 local Play action. Only edit the verified bank field.
                if otype == 3 and out[q+9:q+11] == b"\x03\x04":
                    if osz not in (22, 32) or struct.unpack_from("<I", out, obj_end-8)[0] != old_id:
                        raise ValueError(f"Unexpected play action layout or foreign bank in {stem}: {oid:#x}")
                    struct.pack_into("<I", out, obj_end-8, new_id)
                    plays += 1
                if otype == 4:
                    events.append(oid)
                q += 5 + osz
        pos += 8 + sz
    expected = {"wb14_gauntlet": 28, "wb14_hud_gui025000": 32}.get(stem)
    if expected is not None and plays != expected:
        raise ValueError(f"Expected {expected} local Play actions, found {plays}")
    return bytes(out), new_id, events


def build_sound_bank_list_user(template_user: bytes, bank_uri: str) -> bytes:
    """Clone Retail-CRC SoundBankListData.user.3 with an updated `@Sound/Wwise/...sbnk` URI."""
    assert template_user[:4] == b"USR\x00"
    res_off, res_ptr_off, rsz_off = struct.unpack_from("<QQQ", template_user, 0x10)
    assert res_off == 0x30 and res_ptr_off == 0x38
    rsz_raw = bytearray(template_user[rsz_off:])
    assert rsz_raw[:4] == b"RSZ\x00"
    # Align the absolute data block, not an offset copied from the template.
    # One root object and two instance records. Both offsets follow the padding.
    info,old_data,old_userdata=struct.unpack_from("<QQQ",rsz_raw,24)
    assert info==52 and old_data==old_userdata and (rsz_off+old_data)%16==0
    assert struct.unpack_from("<I",rsz_raw,12)[0]==2
    info_end=info+2*8
    assert old_data>=info_end and not any(rsz_raw[info_end:old_data])
    assert struct.unpack_from("<I",rsz_raw,old_data)[0]==1
    uri_bytes = (bank_uri + "\x00").encode("utf-16le")
    new_res_tbl_start = 0x38
    new_rsz_start = new_res_tbl_start + len(uri_bytes)
    pad=(-(new_rsz_start+info_end))%16
    new_rsz=rsz_raw[:info_end]+bytearray(pad)
    struct.pack_into("<QQ",new_rsz,32,len(new_rsz),len(new_rsz))
    new_rsz += struct.pack("<II", 1, len(bank_uri) + 1)
    new_rsz += uri_bytes

    hdr = bytearray(template_user[:0x38])
    struct.pack_into("<Q", hdr, 0x20, new_rsz_start)  # rsz_off
    struct.pack_into("<Q", hdr, 0x30, new_res_tbl_start)  # res[0] offset
    return bytes(hdr) + uri_bytes + bytes(new_rsz)


# ---------------------------------------------------------------------------
# 2. Gauntlet motion (.motlist.1296 -> .992) + PFB.18 builders
# ---------------------------------------------------------------------------

def convert_it5104_motlist_1296_to_992(beta_mlst: bytes) -> bytes:
    ver, magic = struct.unpack_from("<I4s", beta_mlst, 0)
    assert ver == 1296 and magic == b"mlst"
    out = bytearray(beta_mlst)
    struct.pack_into("<I", out, 0, 992)
    slot_tbl_off = struct.unpack_from("<Q", out, 0x10)[0]
    slot_count = struct.unpack_from("<I", out, 0x30)[0]
    seen: set[int] = set()
    for i in range(slot_count):
        off = struct.unpack_from("<Q", out, slot_tbl_off + 8 * i)[0]
        if not off or off in seen:
            continue
        seen.add(off)
        mver, mmag = struct.unpack_from("<I4s", out, off)
        assert mmag == b"mot " and mver == 1134, f"Unexpected sub-mot {mver} {mmag}"
        struct.pack_into("<I", out, off, 932)
        # Retail mot v932 pads header data size at mot+0x10/0x14 to 16 bytes
        f1 = struct.unpack_from("<I", out, off + 0x14)[0]
        if f1 % 16 != 0:
            struct.pack_into("<I", out, off + 0x14, ((f1 + 15) // 16) * 16)
    parsed = parse_motlist_992(bytes(out))
    assert parsed["unique_mot_count"] == 3, f"Expected 3 clips, got {parsed}"
    return bytes(out)


def convert_epvr_gauntlet_pfb(beta_epvr: bytes) -> bytes:
    """Port Beta epvr_hm_gauntlet.pfb.18 RSZ type CRCs to Retail CRCs."""
    assert beta_epvr[:4] == b"PFB\x00"
    rsz_off = struct.unpack_from("<Q", beta_epvr, 48)[0]
    assert beta_epvr[rsz_off : rsz_off + 4] == b"RSZ\x00"
    icnt = struct.unpack_from("<I", beta_epvr, rsz_off + 12)[0]
    inst_off = struct.unpack_from("<Q", beta_epvr, rsz_off + 24)[0]
    crc_map = {
        0xDFAC3046: 0x4FEDEDA7,  # via.Transform
        0x53023EB5: 0xB2A89788,  # app.EPVDataBase / element (verified from Retail epvr_it03 & epvr_gm557)
    }
    out = bytearray(beta_epvr)
    for i in range(icnt):
        pos = rsz_off + inst_off + i * 8
        thash, crc = struct.unpack_from("<II", out, pos)
        if thash in crc_map:
            struct.pack_into("<I", out, pos + 4, crc_map[thash])
    return bytes(out)


def build_pfb18(
    go_entries: list[tuple[int, int, int]],
    res_paths: list[str],
    ud_bytes: bytes,
    obj_tbl: list[int],
    inst_types: list[tuple[int, int]],
    rsz_data: bytes,
) -> bytes:
    """Assemble a clean RE Engine PFB.18 container with valid resource and RSZ offsets."""
    go_cnt = len(go_entries)
    res_cnt = len(res_paths)
    go_off = 0x38
    go_bytes = b"".join(struct.pack("<iii", a, b, c) for a, b, c in go_entries)
    res_tbl_off = go_off + len(go_bytes)
    res_str_base = res_tbl_off + res_cnt * 8
    res_ptrs: list[int] = []
    res_strs = bytearray()
    for rp in res_paths:
        res_ptrs.append(res_str_base + len(res_strs))
        res_strs += (rp + "\x00").encode("utf-16le")
    res_ptr_bytes = b"".join(struct.pack("<Q", p) for p in res_ptrs)

    ud_off = res_str_base + len(res_strs)
    rsz_off = ud_off + len(ud_bytes)

    ocnt = len(obj_tbl)
    icnt = len(inst_types)
    rsz_inst_off = 0x30 + ocnt * 4
    rsz_data_off = rsz_inst_off + icnt * 8
    rsz_ud_off = rsz_data_off

    pfb_hdr = struct.pack(
        "<4s5I4Q",
        b"PFB\x00",
        go_cnt,
        res_cnt,
        0,
        0,
        0,
        go_off,
        res_tbl_off,
        ud_off,
        rsz_off,
    )
    rsz_hdr = struct.pack(
        "<4s5I3Q",
        b"RSZ\x00",
        16,
        ocnt,
        icnt,
        0,
        0,
        rsz_inst_off,
        rsz_data_off,
        rsz_ud_off,
    )
    obj_bytes = struct.pack(f"<{ocnt}I", *obj_tbl)
    inst_bytes = b"".join(struct.pack("<II", t, c) for t, c in inst_types)
    return pfb_hdr + go_bytes + res_ptr_bytes + bytes(res_strs) + ud_bytes + rsz_hdr + obj_bytes + inst_bytes + rsz_data


def build_wb14_gauntlet_pfb(retail_emprop: bytes) -> bytes:
    """Build clean pure-via.* Gauntlet PFB.18 from Retail emprop5070_00_entity.pfb.18."""
    assert retail_emprop[:4] == b"PFB\x00"
    go_cnt, res_cnt, _, _, _ = struct.unpack_from("<5I", retail_emprop, 4)
    rsz_off = struct.unpack_from("<Q", retail_emprop, 48)[0]
    _, _, ocnt, icnt, _, _ = struct.unpack_from("<4s5I", retail_emprop, rsz_off)
    inst_off, data_off, _ = struct.unpack_from("<3Q", retail_emprop, rsz_off + 24)
    assert go_cnt == 1 and res_cnt == 1 and ocnt == 6 and icnt == 8

    obj_tbl = list(struct.unpack_from(f"<{ocnt}I", retail_emprop, rsz_off + 0x30))
    inst_types = [struct.unpack_from("<II", retail_emprop, rsz_off + inst_off + i * 8) for i in range(icnt)]
    raw_d = retail_emprop[rsz_off + data_off :]

    # Verify exact expected offsets inside Retail emprop5070 rsz_data:
    # +0x000..+0x020: GameObject name "EmProp5070_00" (u32 14 + 28B = 32B)
    # +0x020..+0x078: GameObject tail + Transform + Mesh head up to mesh_path len u32(0)
    # +0x078..+0x080: empty mesh_path (4B) + empty mdf2_path (4B)
    # +0x080..+0x2d0: rest of Mesh + Motion + TreeLayer + Prefab header up to EPV path u32 len
    # +0x2d0..+0x348: EPV path (u32 0x3a + 116B = 120B) -> +0x348..end: Prefab tail + ObjectEffectManager2
    assert struct.unpack_from("<I", raw_d, 0x000)[0] == 14
    assert struct.unpack_from("<II", raw_d, 0x078) == (0, 0)
    assert struct.unpack_from("<I", raw_d, 0x2D0)[0] == 0x3A

    mesh_p = "Art/Model/Item/it51/04/0000/it5104_0000_0.mesh"
    mdf2_p = "Art/Model/Item/it51/04/0000/it5104_0000_0.mdf2"
    epvr_p = "wb_boost/gauntlet/wb14_epvr_gauntlet.pfb"

    new_rsz_data = (
        encode_rsz_wstr("WB14Gauntlet")
        + raw_d[0x020:0x078]
        + encode_rsz_wstr(mesh_p)
        + encode_rsz_wstr(mdf2_p)
        + raw_d[0x080:0x2D0]
        + encode_rsz_wstr(epvr_p)
        + raw_d[0x348:]
    )
    return build_pfb18(
        [(0, 0, 0)],
        [mesh_p, mdf2_p, epvr_p],
        b"",
        obj_tbl,
        inst_types,
        new_rsz_data,
    )


# ---------------------------------------------------------------------------
# 3. GUIR 950041 -> 850041 converter & GUI025000.pfb.18 builder
# ---------------------------------------------------------------------------

LEAF_U20_DTYPES = {0x0D, 0x22}
LEAF_NKEY_DTYPES = {0x03, 0x0A}
LEAF_BOOL_DTYPES = {0x01}
CONTAINER_DTYPES = {0x16, 0x18, 0x1A, 0x1C, 0x1E, 0x1F}


def _expand_compact_key(raw8: bytes) -> bytes:
    fr, kflags = struct.unpack_from("<HH", raw8, 0)
    raw_val = raw8[4:8]
    t_f32 = float(fr)
    if kflags in (0x0401, 0x0402):
        fval = struct.unpack("<f", raw_val)[0]
        return struct.pack("<fId", t_f32, (kflags & 0xFF) | 0x0200, float(fval))
    if kflags in (0x0201, 0x0202):
        ival = struct.unpack("<i", raw_val)[0]
        return struct.pack("<fIq", t_f32, kflags, ival)
    raise ValueError(f"Unknown CLIP v95 compact key flags: {kflags:#x}")


def convert_clip_95_to_85(blk: bytes) -> bytes:
    magic, ver, dur, nNode, nProp, u14, nBool, u1c, u20, nKey = struct.unpack_from("<4sIf7I", blk, 0)
    assert magic == b"CLIP" and ver == 95 and u1c == 0
    ptrs = list(struct.unpack_from("<14Q", blk, 0x28))
    assert len(blk) == ptrs[13]

    tracks = blk[ptrs[0] : ptrs[1]]
    props = bytearray(blk[ptrs[1] : ptrs[2]])
    mid_before = blk[ptrs[2] : ptrs[5]]
    raw_u20 = blk[ptrs[5] : ptrs[6]]
    raw_nkey = blk[ptrs[6] : ptrs[7]]
    assert len(raw_u20) == u20 * 16 and len(raw_nkey) == nKey * 8

    u20_list = [raw_u20[i * 16 : (i + 1) * 16] for i in range(u20)]
    exp_nkey = [_expand_compact_key(raw_nkey[i * 8 : (i + 1) * 8]) for i in range(nKey)]

    merged_keys = bytearray()
    merged_cnt = 0
    for i in range(nProp):
        po = i * 56
        cc = struct.unpack_from("<H", props, po + 0x28)[0]
        dtype = props[po + 0x2D]
        sf = props[po + 0x2F]
        if sf == 0x20:
            props[po + 0x2F] = 0x10
        elif sf in (0x60, 0x80):
            props[po + 0x2F] = 0x30
        elif sf != 0x00:
            raise ValueError(f"Unknown property sub_flag: {sf:#x}")

        kidx = struct.unpack_from("<Q", props, po + 0x20)[0]
        if sf == 0x00:
            continue
        if dtype in LEAF_U20_DTYPES:
            struct.pack_into("<Q", props, po + 0x20, merged_cnt)
            for k in range(cc):
                merged_keys += u20_list[kidx + k]
            merged_cnt += cc
        elif dtype in LEAF_NKEY_DTYPES:
            struct.pack_into("<Q", props, po + 0x20, merged_cnt)
            for k in range(cc):
                merged_keys += exp_nkey[kidx + k]
            merged_cnt += cc
        elif dtype in LEAF_BOOL_DTYPES or dtype in CONTAINER_DTYPES:
            pass
        else:
            raise ValueError(f"Unhandled CLIP property dtype={dtype:#x} sf={sf:#x}")

    assert merged_cnt == u20 + nKey
    post = blk[ptrs[7] : ptrs[13]]
    delta_before = -8
    delta_after = -8 + (len(merged_keys) - (len(raw_u20) + len(raw_nkey)))
    v85_ptrs = (
        [p + delta_before for p in ptrs[:5]]
        + [ptrs[5] + delta_before]
        + [p + delta_after for p in ptrs[7:14]]
    )
    hdr = struct.pack("<4sIf7I", b"CLIP", 85, dur, nNode, nProp, u14, nBool, u1c, merged_cnt, 0)
    ptr_bytes = struct.pack("<13Q", *v85_ptrs) + b"\x00" * 8
    out = hdr + ptr_bytes + tracks + bytes(props) + mid_before + bytes(merged_keys) + post
    assert len(out) == v85_ptrs[-1]
    return out


def convert_guir_95_to_85(bd: bytes) -> bytes:
    ver, magic = struct.unpack_from("<I4s", bd, 0)
    assert ver == 950041 and magic == b"GUIR"
    spans: list[tuple[int, int]] = []
    pos = 0
    while True:
        idx = bd.find(b"CLIP", pos)
        if idx < 0:
            break
        if idx + 0xA0 <= len(bd) and struct.unpack_from("<I", bd, idx + 4)[0] == 95:
            ptrs = struct.unpack_from("<14Q", bd, idx + 0x28)
            end = idx + ptrs[13]
            spans.append((idx, end))
            pos = end
        else:
            pos = idx + 4

    new_chunks = []
    shift_pts = []
    prev = 0
    for s, e in spans:
        if s > prev:
            new_chunks.append(("raw", prev, bd[prev:s]))
        c85 = convert_clip_95_to_85(bd[s:e])
        new_chunks.append(("clip", s, c85))
        shift_pts.append((e, len(c85) - (e - s)))
        prev = e
    if prev < len(bd):
        new_chunks.append(("raw", prev, bd[prev:]))

    def remap(val: int) -> int:
        acc = 0
        for e, d in shift_pts:
            if val >= e:
                acc += d
            else:
                break
        return val + acc

    hdr_q8 = struct.unpack_from("<Q", bd, 0x48)[0]
    first_clip = spans[0][0] if spans else len(bd)
    out = bytearray()
    for kind, old_start, chunk in new_chunks:
        if kind == "clip":
            out += chunk
        else:
            buf = bytearray(chunk)
            limit = min(len(buf), max(0, hdr_q8 - old_start))
            for rel in range(0, limit - 7, 8):
                abs_pos = old_start + rel
                if abs_pos == 0 or abs_pos == 0x40:
                    continue
                v = struct.unpack_from("<Q", buf, rel)[0]
                if first_clip <= v < len(bd):
                    nv = remap(v)
                    if nv != v:
                        struct.pack_into("<Q", buf, rel, nv)
            out += buf

    struct.pack_into("<I", out, 0, 850041)
    return bytes(out)


def build_wb14_hud_pfb(retail_gui020000: bytes) -> bytes:
    """Build pure-via.* GUI025000 prefab from Retail GUI020000.pfb.18 (no app.GUI* class)."""
    assert retail_gui020000[:4] == b"PFB\x00"
    rsz_off = struct.unpack_from("<Q", retail_gui020000, 48)[0]
    _, _, ocnt, icnt, _, _ = struct.unpack_from("<4s5I", retail_gui020000, rsz_off)
    inst_off, data_off, _ = struct.unpack_from("<3Q", retail_gui020000, rsz_off + 24)
    assert ocnt == 4 and icnt == 5
    insts = [struct.unpack_from("<II", retail_gui020000, rsz_off + inst_off + i * 8) for i in range(icnt)]
    raw_d = retail_gui020000[rsz_off + data_off :]
    # Keep only inst[0..3] (null, GameObject, Transform, via.gui.GUI); drop inst[4] (5 bytes of app.GUI020000)
    assert struct.unpack_from("<I", raw_d, 0x00)[0] == 10
    assert struct.unpack_from("<I", raw_d, 0x74)[0] == 0x23
    gui_p = "GUI/ui020000/ui025000/ui025000.gui"
    new_rsz_data = (
        encode_rsz_wstr("GUI025000")   # 必须与零售模板 GUI020000 等长（9 字符），否则 RSZ 数据偏移后移 8B -> Transform 不再 16 字节对齐
        + raw_d[0x18:0x74]
        + encode_rsz_wstr(gui_p)
        + raw_d[0xC0:-5]
    )
    # Preserve the retail reference table, string offsets and absolute RSZ alignment.
    assert struct.unpack_from("<iii", retail_gui020000, 56) == (0, -1, 3)
    assert struct.unpack_from("<4I", retail_gui020000, rsz_off + 48) == (1, 2, 3, 4)
    out = bytearray(retail_gui020000[:rsz_off + data_off])
    resource = struct.unpack_from("<Q", out, struct.unpack_from("<Q", out, 32)[0])[0]
    path = (gui_p + "\0").encode("utf-16le")
    assert resource + len(path) == rsz_off and len(out) % 16 == 0
    out[resource:rsz_off] = path
    struct.pack_into("<i", out, 64, 2)  # Transform and GUI only
    struct.pack_into("<II", out, rsz_off + 8, 3, 4)
    struct.pack_into("<I", out, rsz_off + 60, 0)
    struct.pack_into("<Q", out, rsz_off + inst_off + 32, 0)
    return bytes(out) + new_rsz_data


def convert_beta_mesh_to_retail(bb: bytes) -> bytes:
    """Convert Beta .mesh.241111606 (extra 8-byte -1 slot at +0x28) to Retail .mesh.241111606 layout."""
    assert bb[:4] == b"MESH", f"Unexpected mesh magic: {bb[:4]!r}"
    q20, q28 = struct.unpack_from("<QQ", bb, 0x20)
    assert q20 == 0xFFFFFFFFFFFFFFFF and q28 == 0xFFFFFFFFFFFFFFFF, f"Unexpected Beta mesh +0x20/+0x28: {q20:#x} {q28:#x}"
    mesh_off = struct.unpack_from("<Q", bb, 0x38)[0]
    assert mesh_off == 0xB8, f"Unexpected Beta mesh_off: {mesh_off:#x}"
    lod_tbl_off = struct.unpack_from("<Q", bb, 0xF0)[0]
    assert lod_tbl_off == 0xF8, f"Unexpected Beta lod_tbl_off: {lod_tbl_off:#x}"
    lod_cnt = bb[0xB8]
    first_lod = struct.unpack_from("<Q", bb, 0xF8)[0]
    end_tbl = 0xF8 + lod_cnt * 8
    assert end_tbl <= first_lod, f"LOD table overflow: end={end_tbl:#x} > first_lod={first_lod:#x}"

    out = bytearray(bb)
    struct.pack_into("<Q", out, 0x20, 0)
    out[0x28:0xB0] = bb[0x30:0xB8]
    assert struct.unpack_from("<Q", out, 0x30)[0] == 0xB8
    struct.pack_into("<Q", out, 0x30, 0xB0)
    out[0xB0 : end_tbl - 8] = bb[0xB8:end_tbl]
    out[end_tbl - 8 : end_tbl] = b"\x00" * 8
    assert struct.unpack_from("<Q", out, 0xE8)[0] == 0xF8
    struct.pack_into("<Q", out, 0xE8, 0xF0)
    return bytes(out)


def write_asset(rel: str, data: bytes, retail_idx: dict) -> None:
    norm = rel.replace("\\", "/").lower()
    h = path_key(norm)
    assert h not in retail_idx, f"REFUSING OVERWRITE OF RETAIL PAK ENTRY: {norm} ({h:016x})"
    dest = OUT_ROOT / norm
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(data)


def build_all(self_test: bool = False) -> dict:
    pr = PakReader()

    if self_test:
        assert fnv1_32("ls_gauntlet_v1") == 0x1827336D
        for golden in (
            "natives/stm/systems/gui/imageplane_1920x1080.gui",
            "natives/stm/ace/data/fade/fade.gui",
            "natives/stm/gui/ui020000/ui020000/ui020000.gui",
        ):
            conv = convert_guir_95_to_85(pr.beta(golden + ".950041"))
            ret = pr.retail(golden + ".850041")
            assert conv == ret, f"Golden GUIR mismatch on {golden}"
        mesh_tested = 0
        for (mpath, mh) in pr.con.execute(
            "SELECT path, hash FROM name WHERE lower(path) LIKE 'natives/stm/art/model/item/%.mesh.241111606' LIMIT 300"
        ):
            if pr.con.execute("SELECT 1 FROM entry WHERE hash=?", (mh,)).fetchone() is None:
                continue
            if path_key(mpath) in pr.retail_idx:
                rb = pr.retail(mpath)
                bb = pr.beta(mpath)
                if len(rb) == len(bb):
                    assert convert_beta_mesh_to_retail(bb) == rb, f"Golden MESH mismatch on {mpath}"
                    mesh_tested += 1
        assert mesh_tested >= 20, f"Too few golden meshes verified: {mesh_tested}"

    # Clean output directory
    if OUT_ROOT.is_dir():
        for p in sorted(OUT_ROOT.rglob("*"), reverse=True):
            if p.is_file():
                p.unlink()
            elif p.is_dir():
                try:
                    p.rmdir()
                except OSError:
                    pass

    built: dict[str, int] = {}

    # 1. Audio banks & SoundBankListData wrappers
    tmpl_user = (WB14_ROOT / "assets/wp03/natives/stm/ls_boost/sound/ls_gauntlet_v1.user.3").read_bytes()
    gaunt_sbnk, g_id, g_ev = patch_sbnk_bank_id(
        pr.beta("natives/stm/sound/wwise/human_common_gauntlet.sbnk.1.x64"), "wb14_gauntlet"
    )
    assert len(g_ev) == 23 and 0x9BEB3EBB in g_ev and 0x19A77CD8 in g_ev
    write_asset("natives/stm/sound/wwise/wb14_gauntlet.sbnk.1.x64", gaunt_sbnk, pr.retail_idx)
    write_asset(
        "natives/stm/wb_boost/sound/wb14_gauntlet.user.3",
        build_sound_bank_list_user(tmpl_user, "@Sound/Wwise/wb14_gauntlet.sbnk"),
        pr.retail_idx,
    )

    hud_sbnk, h_id, h_ev = patch_sbnk_bank_id(
        pr.beta("natives/stm/sound/wwise/gui_cmn_2_00_00.sbnk.1.x64"), "wb14_hud_gui025000"
    )
    for req_ev in (0x7AAD86C6, 0xE4C37977, 0xFC380403, 0xF053B95A, 0xAA36CBFC):
        assert req_ev in h_ev, f"Missing UI025000 event {req_ev:#x}"
    write_asset("natives/stm/sound/wwise/wb14_hud_gui025000.sbnk.1.x64", hud_sbnk, pr.retail_idx)
    write_asset(
        "natives/stm/wb_boost/sound/wb14_hud_gui025000.user.3",
        build_sound_bank_list_user(tmpl_user, "@Sound/Wwise/wb14_hud_gui025000.sbnk"),
        pr.retail_idx,
    )
    built["audio_banks"] = 2

    # 2. Gauntlet 3D model + converted Retail mesh + streaming mesh/textures + motion + EFX + prefabs
    it5104_mesh = convert_beta_mesh_to_retail(pr.beta(0x2C02F17A695C9918))
    assert struct.unpack_from("<QQQ", it5104_mesh, 0x20) == (0, 0x1D40, 0xB0)
    assert struct.unpack_from("<Q", it5104_mesh, 0xE8)[0] == 0xF0
    write_asset("natives/stm/art/model/item/it51/04/0000/it5104_0000_0.mesh.241111606", it5104_mesh, pr.retail_idx)

    beta_direct = [
        ("natives/stm/art/model/item/it51/04/0000/it5104_0000_0.mdf2.45", 0x2CE92E7F484BFAC2),
        ("natives/stm/motion/gimmick/itemmodel/it5104_0000/it5104_0000.motbank.4", 0x70CE79F35167C729),
        ("natives/stm/art/model/item/it51/04/0000/textures/it5104_0000_0_albd.tex.241106027", None),
        ("natives/stm/art/model/item/it51/04/0000/textures/it5104_0000_0_atos.tex.241106027", None),
        ("natives/stm/art/model/item/it51/04/0000/textures/it5104_0000_0_fl_msk3.tex.241106027", None),
        ("natives/stm/art/model/item/it51/04/0000/textures/it5104_0000_0_nrro.tex.241106027", None),
        ("natives/stm/art/model/item/it51/04/0000/textures/it5104_0000_0_ve_msk3.tex.241106027", None),
        ("natives/stm/art/model/item/it51/04/0000/textures/it5104_0000_0_detail_msk4.tex.241106027", None),
        ("natives/stm/streaming/art/model/item/it51/04/0000/it5104_0000_0.mesh.241111606", None),
        ("natives/stm/streaming/art/model/item/it51/04/0000/textures/it5104_0000_0_albd.tex.241106027", None),
        ("natives/stm/streaming/art/model/item/it51/04/0000/textures/it5104_0000_0_nrro.tex.241106027", None),
        ("natives/stm/streaming/art/model/item/it51/04/0000/textures/it5104_0000_0_atos.tex.241106027", None),
        ("natives/stm/streaming/art/model/item/it51/04/0000/textures/it5104_0000_0_detail_msk4.tex.241106027", None),
        ("natives/stm/streaming/art/model/item/it51/04/0000/textures/it5104_0000_0_fl_msk3.tex.241106027", None),
        ("natives/stm/streaming/art/model/item/it51/04/0000/textures/it5104_0000_0_ve_msk3.tex.241106027", None),
    ]
    for dest_p, tok in beta_direct:
        write_asset(dest_p, pr.beta(tok if tok is not None else dest_p), pr.retail_idx)

    ml_992 = convert_it5104_motlist_1296_to_992(pr.beta(0x54653CD188978AFC))
    write_asset(
        "natives/stm/motion/gimmick/itemmodel/it5104_0000/it5104_0000_0/it5104_0000_0.motlist.992",
        ml_992,
        pr.retail_idx,
    )
    for num in ("000", "001", "002", "010", "020"):
        efx_data = pr.beta(f"natives/stm/art/vfx/effecteditor/player/pl_cm/pl_gauntlet/11_pl_gauntlet_{num}.efx.6227468")
        write_asset(
            f"natives/stm/art/vfx/effecteditor/player/pl_cm/pl_gauntlet/11_pl_gauntlet_{num}.efx.5571972",
            efx_data,
            pr.retail_idx,
        )

    write_asset(
        "natives/stm/wb_boost/gauntlet/wb14_epvr_gauntlet.pfb.18",
        convert_epvr_gauntlet_pfb(pr.beta(0x679FEA93EB22A023)),
        pr.retail_idx,
    )
    write_asset(
        "natives/stm/wb_boost/gauntlet/wb14_gauntlet.pfb.18",
        build_wb14_gauntlet_pfb(pr.retail("natives/stm/gamedesign/enemy/prop/_prefab/entity/emprop5070_00_entity.pfb.18")),
        pr.retail_idx,
    )
    built["gauntlet_files"] = len(beta_direct) + 9

    # 3. Native Boost HUD (ui025000.gui.850041 + Beta-only deps + pure-via wb14_hud_gui025000.pfb.18)
    ui025000_850041 = convert_guir_95_to_85(pr.beta("natives/stm/gui/ui020000/ui025000/ui025000.gui.950041"))
    assert struct.unpack_from("<I4s", ui025000_850041, 0) == (850041, b"GUIR")
    clip_cnt = len(re.findall(b"CLIP\x55\x00\x00\x00", ui025000_850041))
    assert clip_cnt == 256, f"Expected 256 CLIP v85 blocks in ui025000, got {clip_cnt}"
    for panel in ("PNL_GaugeAll", "PNL_GaugeMain", "PNL_Timer", "PNL_MiniBoostGauge", "PNL_TimeFew", "PNL_StateAll"):
        assert panel.encode("utf-16le") in ui025000_850041, f"Missing panel {panel}"
    write_asset("natives/stm/gui/ui020000/ui025000/ui025000.gui.850041", ui025000_850041, pr.retail_idx)

    hud_deps = [
        "natives/stm/gui/ui_material/ui020000/mat025000_0.mdf2.45",
        "natives/stm/gui/ui_texture/tex020000/tex025000_0_imlm4.tex.241106027",
        "natives/stm/gui/ui_texture/tex020000/tex025000_mm0_imlm4.tex.241106027",
        "natives/stm/gui/ui_texture/tex020000/tex025000_mm2_imlm4.tex.241106027",
        "natives/stm/gui/ui_texture/tex020000/tex025000_mm3_imlm4.tex.241106027",
        "natives/stm/gui/ui_texture/tex020000/uvs025000.uvs.8",
        "natives/stm/gamedesign/text/gui/msggui025000_mr.msg.23",
    ]
    for dep in hud_deps:
        write_asset(dep, pr.beta(dep), pr.retail_idx)

    write_asset(
        "natives/stm/wb_boost/hud/wb14_hud_gui025000.pfb.18",
        build_wb14_hud_pfb(pr.retail("natives/stm/gamedesign/gui/_system/_prefab/gui020000.pfb.18")),
        pr.retail_idx,
    )
    built["hud_files"] = len(hud_deps) + 2
    built["total_files"] = sum(1 for p in OUT_ROOT.rglob("*") if p.is_file())
    built["gauntlet_bank_id"] = hex(g_id)
    built["hud_bank_id"] = hex(h_id)
    built["ui025000_bytes"] = len(ui025000_850041)
    return built


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--self-test", action="store_true", help="Run golden-pair GUIR, FNV1, motlist, and collision tests")
    args = ap.parse_args()
    res = build_all(self_test=args.self_test)
    print(f"NATIVE ASSETS BUILT OK: {res}")


if __name__ == "__main__":
    main()
