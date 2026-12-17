"""Exercise the public observer generator and compatibility tools in a temporary checkout."""
import argparse
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

tool = Path(__file__).resolve().with_name("wb.py")
kit = tool.with_name("kit.py")
root = Path.cwd()
parser = argparse.ArgumentParser()
parser.add_argument("release", nargs="?", type=Path)
parser.add_argument("--l0", action="store_true", help="Compatibility flag. All runs exclude hosted Long Sword")
options = parser.parse_args()
if not __debug__:
    raise SystemExit("Checks require Python without -O")


def run(*args, rejected=None, script=tool):
    result = subprocess.run([sys.executable, "-X", "utf8", "-B", str(script), *args], cwd=work,
                            capture_output=True, encoding="utf8")
    if rejected is None and result.returncode == 0:
        print(result.stdout.strip())
    elif rejected and result.returncode and rejected in result.stderr:
        print("PASS rejected", rejected)
    else:
        raise RuntimeError(f"Unexpected result for {args}\n"+result.stdout+result.stderr)


def verify(*args, expected=None):
    run(*args, script=kit, rejected=expected)


def check_observer():
    directory = work/"src/native2/weapons"
    used = {p.stem for p in directory.glob("*.json")} | {"wp03","wp09","wp10"}
    key = next((f"wp{i:02}" for i in range(14) if f"wp{i:02}" not in used),None)
    if key is None:
        print("All slots registered. Validating complete package.")
        verify("audit")
        return
    run("demo")
    run("new","wp10","collision",rejected="Already registered")
    run("new","wp99","invalid",rejected="Expected wp00")
    before = {f:(work/f).read_bytes() for f in ("build.py","test_wb14.py")}
    run("new",key,"sample")
    run("new",key,"duplicate",rejected="Already registered")
    assert all((work/f).read_bytes()==data for f,data in before.items())
    run("check",key)
    verify("audit")
    # Only the generated plug-in in this temporary checkout gets the probe.
    test = work/"tests"/(key+".lua")
    template = test.read_bytes()
    test.write_bytes(template+b"\n"+(root/"tests/sdk_pose.lua").read_bytes())
    run("check",key)
    test.write_bytes(template)
    run("--l0-sdk",script=work/"build.py")
    sdk_zip = work/"dist/WB14-L0-SDK-2.0.0-rc.2.zip"
    package = sdk_zip.read_bytes()
    run("--l0",script=work/"build.py")
    assert sdk_zip.read_bytes()==package and not (work/"dist/WB14-L0-2.0.0-rc.2.zip").exists()
    run("--weapon",key,script=work/"build.py",rejected="New weapons use")
    run("existing","wp03",rejected="invalid choice")
    run(script=work/"tests/check_l0_sdk.py")

    path = directory/f"{key}.json"
    meta = json.loads(path.read_text("utf8"))
    assert meta["sdk"]=="2.0.0-rc.2" and meta["hud"]=="GUI025000"
    module = directory/meta["module"]
    original = module.read_bytes()
    old = b"\xef\xbb\xbf"+json.dumps({**meta,"sdk":"2.0.0-alpha.2"},indent=4).replace("\n","\r\n").encode()
    path.write_bytes(old)
    run("check",key,rejected="Incompatible observer SDK")
    run("migrate",key,"--dry-run")
    assert path.read_bytes()==old
    run("migrate",key)
    run("migrate",key)
    assert path.read_bytes()==old.replace(b"2.0.0-alpha.2",b"2.0.0-rc.2") and module.read_bytes()==original
    run("check",key)
    for sdk,hud,reason in [("1.0.0","GUI025000","Only 2.0.0-alpha.2"),
                           ("2.0.0-alpha.2","D2D","requires GUI025000")]:
        invalid = json.dumps({**meta,"sdk":sdk,"hud":hud}).encode()
        path.write_bytes(invalid)
        run("migrate",key,rejected=reason)
        assert path.read_bytes()==invalid
    for field,value,reason in [("sdk","1.0.0","Incompatible observer SDK"),
                               ("sdk","2.0.0-alpha.1","Incompatible observer SDK"),
                               ("sdk","2.0.0-alpha.2","Incompatible observer SDK"),
                               ("sdk","2.0.0-rc.1","Incompatible observer SDK"),
                               ("sdk","2.99.0","Incompatible observer SDK"),
                               ("hud","D2D","requires GUI025000"),
                               ("bracer_animation",1,"boolean bracer_animation"),
                               ("module","../other.lua","Bad observer module"),
                               ("id","wp10","Invalid observer manifest")]:
        path.write_text(json.dumps({**meta,field:value}),"utf8")
        verify("audit",expected=reason)
    path.write_text(json.dumps({**meta,"bracer_animation":True}),"utf8")
    run("check",key)
    path.write_text(json.dumps(meta),"utf8")

    valid = module.read_text("utf8")
    for wrong in ("m.boost.activate('manual')","m.boost.current()","m.input.consume('boost')",
                  "d2d.image()","sdk.hook()","m.boost.state.reserve=300"):
        module.write_text("if false then "+wrong+" end\n"+valid,"utf8")
        run("check",key,rejected="unsupported observer API")
    module.write_text("return {}\n","utf8")
    run("check",key,rejected="observer must return a function")
    module.write_text(valid,"utf8")
    orphan = directory/"orphan.lua"
    orphan.write_text(valid,"utf8")
    verify("audit",expected="Unregistered Lua source")
    orphan.unlink()
    legacy = work/"src/weapons"/module.name
    legacy.write_text(valid,"utf8")
    verify("audit",expected="Unexpected legacy module")
    legacy.unlink()
    py = work/"build.py"
    original = py.read_bytes()
    py.write_bytes(original.replace(b"WEAPON_REGISTRY = {",b'WEAPON_REGISTRY = {"'+key.encode()+b'": {},',1))
    verify("audit",expected="WEAPON_REGISTRY is frozen")
    py.write_bytes(original.replace(b'"sdk_min": "1.0.0"',b'"sdk_min": "2.0.0"',1))
    verify("audit",expected="Incompatible SDK")
    py.write_bytes(original)
    resource = work/"docs/registry/resources.csv"
    old = resource.read_bytes()
    for kind,ident in (("motion","9600"),("sound","405222253")):
        resource.write_bytes(old+f"{key},{kind},{ident},natives/stm/wb_boost/{key}/probe.bin\n".encode())
        verify("audit",expected="Duplicate "+kind)
    resource.write_bytes(old)
    case = work/"tests"/f"{key}.lua"
    case.write_bytes(case.read_bytes()+b'\nassert(false,"candidate assertion executed")\n')
    verify("audit",expected="candidate assertion executed")


with tempfile.TemporaryDirectory() as tmp:
    work = Path(tmp)
    for name in ("build.py","test_wb14.py","tools/port_ref_weapons.py","tools/test_p0.py",
                 "tools/build_motbank.py","tools/wp03_ascendance_115.lua","tests/check_l0_sdk.py",
                 "tests/l0_observer.lua","tests/l0_boost.lua","tests/native2.lua","bench/existing.py"):
        (work/name).parent.mkdir(parents=True,exist_ok=True)
        shutil.copyfile(root/name,work/name)
    for folder,pattern in (("docs","wp??.md"),("tests","wp??.lua")):
        (work/folder).mkdir(exist_ok=True)
        for file in (root/folder).glob(pattern):
            shutil.copyfile(file,work/folder/file.name)
    shutil.copytree(root/"src",work/"src",ignore=shutil.ignore_patterns("engines"))
    shutil.copytree(root/"docs/registry",work/"docs/registry")
    run("existing")
    if options.release:
        release = str(options.release.resolve())
        porter = work/"tools/port_ref_weapons.py"
        src = porter.read_text("utf8")
        if "def refine_wp09(" not in src:
            run("adapt","wp09")
            run("adapt","wp09",rejected="Existing refinement")
            run("existing","--release",release,rejected="refinement has no effect")
            src = porter.read_text("utf8")
            marker = '    # source = replace_once(source, verified_old, replacement, "wp09 issue identifier")'
            assert marker in src
            change = """    source = replace_once(source, "mod.wb14=_G.WB14_HOST",
                          "mod.wb14=_G.WB14_HOST;mod.bench_probe=true", "probe")"""
            porter.write_bytes(src.replace(marker,change).encode())
            with (work/"tests/wp09_host.lua").open("ab") as out:
                out.write(b"assert(engine.bench_probe==true)\n")
        run("existing","--release",release)
        verify("pack","wp09",release)
    else:
        check_observer()
