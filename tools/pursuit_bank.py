"""Prepare the EX026 layer from a local reference archive, with a WB14 bank ID."""
from pathlib import Path
from hashlib import sha256
import struct
import zipfile

def export_bank():
    if __package__:
        from .build_native_assets import patch_sbnk_bank_id, build_sound_bank_list_user
    else:
        from build_native_assets import patch_sbnk_bank_id, build_sound_bank_list_user
    import pakidx as pi
    stem="ls_wb14_ex026"
    with zipfile.ZipFile(Path("D:/Download/AscendanceLongSword_v1.11_FMM_CI_UDE.zip")) as z:
        pak=z.read(next(n for n in z.namelist() if n.endswith(".pak")))
    count=struct.unpack_from("<I",pak,8)[0]
    rows=struct.iter_unpack("<6Q",pak[16:16+count*48])
    _,off,size,_,flags,_=next(row for row in rows if row[3]==139066)
    bank=pak[off:off+size]
    if flags&15==1: bank=pi.zlib.decompress(bank,-15)
    if flags&15==2: bank=pi.zstd.decompress(bank)
    assert sha256(bank).hexdigest()=="8bf8e769382b605de368c3a6c971b1ae67715935ecce6df714b1544c2daf322f"
    bank,bid,events=patch_sbnk_bank_id(bank,stem)
    assert bid==0x7b9fec11 and 0x09ce264a in events
    idx=bank.index(b"DIDX")
    end=idx+8+struct.unpack_from("<I",bank,idx+4)[0]
    data=bank.index(b"DATA",end)+8
    _,pos,size=next(row for row in struct.iter_unpack("<III",bank[idx+8:end]) if row[0]==3593991154)
    # Byte-for-byte equivalent of Beta media 308620036 in c0263e57c94f8805.
    assert sha256(bank[data+pos:data+pos+size]).hexdigest()=="880936585ad7743b4720b1892542ecd473e9664aed79657227802d5cc14108bb"
    template=Path(__file__).resolve().parents[1]/"assets/native_shared/natives/stm/wb_boost/sound/wb14_gauntlet.user.3"
    user=build_sound_bank_list_user(template.read_bytes(),"@Sound/Wwise/"+stem+".sbnk")
    return {"natives/stm/sound/wwise/"+stem+".sbnk.1.x64":bank,
            "natives/stm/ls_boost/sound/"+stem+".user.3":user}
