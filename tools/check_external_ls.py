"""Read-only check of the locally supplied v1.11 archive. Never load its DLLs."""
from pathlib import Path
import hashlib, json, sys, zipfile, uuid, struct, sqlite3, csv
root=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(root))
from build import DIST_DIR

def main(path):
    digest=hashlib.sha256(path.read_bytes()).hexdigest()
    if digest!="a2ac677db812954c0426b029f6c6632cc1ea63156b1b851281755df5a6bb0e77":
        raise ValueError("Unreviewed external LS version")
    audit={"sha256":digest,"tables":{}}
    with zipfile.ZipFile(path) as z:
        assert z.testzip() is None
        paths={n.split("/",1)[-1].lower() for n in z.namelist()}
        for n in z.namelist():
            if not n.endswith(".json"):continue
            data=json.loads(z.read(n).decode("utf-8-sig"))
            assert data["format"]=="UserDataExtension/v1"
            rows=[]
            for ext in data["extensions"]:
                ops=[v for p in ext["patches"] for obj in p.values() if isinstance(obj,dict) for v in obj.values() if isinstance(v,dict)]
                rows.append(dict(target=ext["target"],operations=[v.get("op") for v in ops],
                                 items=sum(len(v.get("items",[])) for v in ops)))
            audit["tables"][Path(n).name]=rows
        material=root.parents[1]/"MHWA Material"
        sys.path.insert(0,str(material/"tools"))
        from pakidx import path_key,to_signed
        camera=(material/"extract/tier1/natives/stm/gamedesign/player/actiondata/wp03/camera/attachparam/wp03cameraattachparam.user.3").read_bytes()
        data=json.loads(z.read(next(n for n in z.namelist() if n.endswith("/70_camera_wp03.json"))))
        items=data["extensions"][0]["patches"][0]["app.user_data.CameraAttachParam"]["_DataList._DataArray"]["items"]
        guids={uuid.UUID(next(iter(i.values()))["_InstanceGuid"]) for i in items}
        audit["camera_guid_matches"]=sum(u.bytes_le in camera for u in guids)
        assert len(guids)==audit["camera_guid_matches"]==13
        matches=[]
        for item in items:
            view=next(iter(item.values()))
            guid=uuid.UUID(view["_InstanceGuid"])
            pos=camera.index(guid.bytes_le)
            args=next(iter(view["_Argument"].values()))
            xyz=next(iter(args["_Offset"].values()))
            target=(xyz["x"],xyz["y"],xyz["z"],args["_Fov"])
            raw=struct.unpack_from("<3f8xf",camera,pos-56)
            if all(abs(a-b)<1e-5 for a,b in zip(raw,target)):
                matches.append(str(guid))
        audit["camera_xyz_fov_matches"]=matches
        print("Camera XYZ and FOV",len(matches))
        with z.open(next(n for n in z.namelist() if n.endswith(".pak"))) as stream:
            magic,ver,count,_=struct.unpack("<4sIII",stream.read(16))
            assert magic==b"KPKA" and ver==4 and count==115
            index={r[0]:r for r in struct.iter_unpack("<6Q",stream.read(count*48))}
        from pakidx import zstd,zlib
        import re
        path="natives/stm/gui/ui020000/ui025000/ui025000.gui.850041"
        _,off,cs,ds,flags,_=index[path_key(path)]
        with z.open(next(n for n in z.namelist() if n.endswith(".pak"))) as stream:
            stream.seek(off)
            buf=stream.read(cs)
        if flags&15==2:buf=zstd.decompress(buf)
        elif flags&15==1:buf=zlib.decompress(buf,-15)
        assert len(buf)==ds and buf[4:8]==b"GUIR"
        panels=sorted({s.decode("utf-16-le") for s in re.findall(rb'P\0N\0L\0_\0(?:[a-zA-Z0-9_]\0)+',buf)})
        assert {"PNL_GaugeAll","PNL_GaugeMain","PNL_Timer","PNL_MiniBoostGauge"}<=set(panels)
        audit["native_hud"]={"path":path,"size":ds,"sha256":hashlib.sha256(buf).hexdigest(),"panels":panels}
        print("GUI025000",ds,len(panels))
        db=sqlite3.connect((material/"index/pak.db").as_uri()+"?mode=ro&immutable=1",uri=True)
        try:
            shared={}
            for h,row in index.items():
                found=db.execute("select path from name where hash=?",(to_signed(h),)).fetchone()
                if found: shared[found[0]]=row[3]
            audit["matching_beta_index_keys"]=shared
            audit["gui025000_pfb_18"]=path_key("natives/stm/gamedesign/gui/_system/_prefab/gui025000.pfb.18") in index
            from pakidx import read_payload, zstd, zlib
            game=Path(r"E:\SteamLibrary\steamapps\common\MonsterHunterWildsBetatest")
            if game.is_dir():
                matches=[]
                with z.open(next(n for n in z.namelist() if n.endswith(".pak"))) as stream:
                    for h,off,cs,ds,flags,_ in sorted(index.values(),key=lambda r:r[1]):
                        if h!=path_key("natives/stm/gamedesign/gui/_system/_prefab/gui025000.pfb.18"):continue
                        stream.seek(off)
                        buf=stream.read(cs)
                        if flags&15==2:buf=zstd.decompress(buf)
                        elif flags&15==1:buf=zlib.decompress(buf,-15)
                        assert len(buf)==ds
                        for pak,*row in db.execute("select pak.name,offset,csize,dsize,flags from entry join pak on entry.pak_id=pak.id where hash=?",(to_signed(h),)):
                            original=read_payload(game/pak,*row)
                            matches.append(dict(size=ds,beta_size=len(original),identical=original==buf,sha256=hashlib.sha256(buf).hexdigest()))
                audit["hud_prefab_comparison"]=matches
                print("HUD",matches)
        finally:db.close()
        with (root.parents[1]/"凌越DEMO动作改动/分武器/09_太刀.csv").open(encoding="utf-8-sig",newline="") as f:
            rows={r["招式名"]:r["DEMO动作值"] for r in csv.DictReader(f)}
        assert rows["纳刀二连斩击"]=="20+20=40" and rows["无双连斩21最大连击"]=="378+304=682"
        audit["demo_max_mv"]=21*18+2*32+240
        audit["author_max_equivalent_before_boost"]=audit["demo_max_mv"]*1.495
        print("GUID",audit["camera_guid_matches"],"pfb.18",audit["gui025000_pfb_18"],"shared paths",len(shared),list(shared)[:4])
    assert len(audit["tables"])==22
    DIST_DIR.mkdir(exist_ok=True)
    audit["scope"]="Read-only schema inventory. No runtime or binary integration."
    (DIST_DIR/"external_ls_audit.json").write_text(json.dumps(audit,ensure_ascii=False,indent=2),"utf8")
    print("PASS read-only v1.11 audit",len(audit["tables"]))
if __name__=="__main__":main(Path(sys.argv[1]))
