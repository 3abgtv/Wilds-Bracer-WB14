"""Exercise generation on a temporary source-only copy, including rejection paths."""
import argparse
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

tool = Path(__file__).resolve().with_name("wb.py")
root = Path.cwd()
parser = argparse.ArgumentParser()
parser.add_argument("release", nargs="?", type=Path)
parser.add_argument("--l0", action="store_true", help="Exclude the hosted Long Sword from regression")
options = parser.parse_args()


def run(*args, rejected=None):
    if options.l0 and args[0]=="existing":
        args = ("existing","l0",*args[1:])
    result = subprocess.run([sys.executable, "-X", "utf8", "-B", str(tool), *args], cwd=work,
                            capture_output=True, encoding="utf8")
    if rejected is None and result.returncode == 0:
        print(result.stdout.strip())
    elif rejected and result.returncode and rejected in result.stderr:
        print("PASS rejected", *args)
    else:
        raise RuntimeError(result.stdout+result.stderr)


with tempfile.TemporaryDirectory() as tmp:
    work = Path(tmp)
    for f in ("build.py", "test_wb14.py"):
        shutil.copyfile(root/f, work/f)
    shutil.copytree(root/"src",work/"src",ignore=shutil.ignore_patterns("engines"))
    (work/"tools").mkdir()
    for name in ("port_ref_weapons.py","test_p0.py"):
        shutil.copyfile(root/"tools"/name,work/"tools"/name)
    run("demo")
    run("existing")
    if options.release:
        release = str(options.release.resolve())
        for hosted in (("wp09",) if options.l0 else ("wp03","wp09")):
            if ("def refine_"+hosted+"(") in (work/"tools/port_ref_weapons.py").read_text("utf8"):
                continue  # real refinements are covered by the checkout-level hosted run
            run("adapt",hosted)
            run("adapt",hosted,rejected="Existing refinement")
            run("existing","--release",release,rejected="refinement has no effect")
            porter = work/"tools/port_ref_weapons.py"
            src = porter.read_text("utf8")
            marker = f'    # source = replace_once(source, verified_old, replacement, "{hosted} issue identifier")'
            assert marker in src
            change = """    source = replace_once(source, "mod.wb14=_G.WB14_HOST",
                          "mod.wb14=_G.WB14_HOST;mod.bench_probe=true", "probe")"""
            porter.write_bytes(src.replace(marker,change).encode())
            with (work/"tests"/(hosted+"_host.lua")).open("ab") as out:
                out.write(b"assert(engine.bench_probe==true)\n")
        run("existing","--release",release)
    run("new","wp10","collision",rejected="Already registered")
    run("new","wp99","invalid",rejected="Expected wp00")
    import ast
    table = next(n.value for n in ast.parse((work/"build.py").read_bytes()).body
                 if isinstance(n,ast.Assign) and getattr(n.targets[0],"id","")=="WEAPON_REGISTRY")
    used = {ast.literal_eval(k) for k in table.keys}
    key = next((f"wp{i:02}" for i in range(14) if f"wp{i:02}" not in used),None)
    if key is None:
        print("No open slots. Generator smoke test skipped.")
        sys.exit(0)
    run("new",key,"sample")
    run("new",key,"duplicate",rejected="Already registered")
    run("check",key)
    if options.release:
        kit=tool.with_name("kit.py")
        shutil.copyfile(root/"tools/build_motbank.py",work/"tools/build_motbank.py")
        shutil.copytree(root/"docs/registry",work/"docs/registry")
        def verify(*args,expected=None):
            child=subprocess.run([sys.executable,"-B",str(kit),*args],cwd=work,capture_output=True)
            if expected:
                if not child.returncode or expected.encode() not in child.stderr:
                    raise RuntimeError(child.stderr)
            elif child.returncode:
                raise RuntimeError(child.stderr)
            print("PASS",args[0],expected or "candidate")
        verify("pack",key,release)
        resource=work/"docs/registry/resources.csv"
        old=resource.read_bytes()
        for kind,ident in (("motion","9600"),("sound","405222253")):
            resource.write_bytes(old+f"{key},{kind},{ident},natives/stm/wb_boost/{key}/probe.bin\n".encode())
            verify("audit",expected="Duplicate "+kind)
        resource.write_bytes(old)
        py=work/"build.py"
        original=py.read_bytes()
        py.write_bytes(original.replace(b'"sdk_min": "1.0.0"',b'"sdk_min": "2.0.0"',1))
        verify("audit",expected="Incompatible SDK")
        py.write_bytes(original)
    path=work/f"src/weapons/{key}_sample.lua"
    path.write_bytes(path.read_bytes().replace(f"wp_type={int(key[2:])}".encode(),b"wp_type=10"))
    run("check",key,rejected="plugin missing")
