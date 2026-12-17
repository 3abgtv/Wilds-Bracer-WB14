"""WB14 observer SDK. Run from the target checkout root."""
import argparse
import importlib.util
import json
import re
import shutil
import tempfile
from pathlib import Path
from zipfile import ZipFile

HERE = Path(__file__).resolve().parent


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def read(path):
    return path.read_text(encoding="utf-8-sig")


def load_build(root):
    require((root/"src/native2/sdk.lua").is_file() and (root/"build.py").is_file(),
            "Run from an L0 2.x checkout with the observer SDK")
    spec = importlib.util.spec_from_file_location("wb_build", root/"build.py")
    build = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(build)
    return build


def create(build, key, slug):
    root = build.WB14_ROOT
    require(re.fullmatch("[a-z][a-z0-9_]{0,39}", slug), "Use a lowercase ASCII snake_case slug")
    require(key not in build.LEGACY_KEYS and key not in build.l0_observers(), "Already registered: "+key)
    directory = root/"src/native2/weapons"
    module = f"{key}_{slug}.lua"
    meta = dict(id=key, module=module, sdk=build.L0_SDK_VERSION, hud="GUI025000", bracer_animation=False)

    def template(name):
        return (read(HERE/name).replace("@KEY@", key).replace("@N@", str(int(key[2:])))
                .replace("@SDK@", build.L0_SDK_VERSION).replace("@SLUG@", slug))

    paths = {directory/(key+".json"): json.dumps(meta, indent=2)+"\n",
             directory/module: template("plugin.lua.in"),
             root/"tests"/(key+".lua"): template("case.lua.in"),
             root/"docs"/(key+".md"): template("report.md.in")}
    require(not any(p.exists() for p in paths), "Refusing to overwrite existing files")
    for path, text in paths.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("xb") as out:
            out.write(text.encode())
        print(path.relative_to(root))


def migrate(build, key, dry_run):
    """Upgrade the exact alpha.2 schema. Never run the plug-in or rewrite its code."""
    path = build.SRC_DIR / "native2/weapons" / (key+".json")
    require(path.is_file() and path.resolve()==path, "Missing or linked observer manifest")
    old = path.read_bytes()
    text = old.decode("utf-8-sig")
    pairs = json.loads(text, object_pairs_hook=list)
    data = json.loads(text)
    require(isinstance(data, dict) and len(pairs)==len(data), "Invalid or duplicate manifest fields")
    source, target = data.get("sdk"), build.L0_SDK_VERSION
    require(source in ("2.0.0-alpha.2", target), "Only 2.0.0-alpha.2 manifests can be migrated")
    updated = {**data, "sdk":target}
    build.observer_module(path, updated)
    if source==target:
        print(key, "already uses", target)
        return
    # Keep the contributor's formatting, BOM and line endings intact.
    new, count = re.subn(rb'("sdk"\s*:\s*")2\.0\.0-alpha\.2"', rb'\g<1>'+target.encode()+b'"', old)
    require(count==1 and json.loads(new)==updated, "Cannot safely replace SDK field")
    print(key, source, "->", target, "(preview)" if dry_run else "")
    if dry_run:
        return
    with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
        pending = Path(tmp)/"manifest.tmp"
        pending.write_bytes(new)
        require(path.resolve()==path and path.read_bytes()==old, "Manifest changed during migration")
        pending.replace(path)
    print("Review the diff and run python -B bench/wb.py check", key)


def check(build, key):
    from existing import literals, runtime, lua51, lua54
    root = build.WB14_ROOT
    meta = build.l0_observers().get(key)
    require(meta, "Expected an L0 2.x observer manifest for "+key)
    require((root/"docs"/(key+".md")).is_file(), "Missing integration report")
    case = read(root/"tests"/(key+".lua"))
    require("assert(" in case, "Add regression assertions")
    mocks = literals(root/"test_wb14.py", {"MOCK_HEADER","TESTS"})
    tick, marker, _ = mocks["TESTS"].partition("-- 1. Bootstrap")
    require(marker and mocks["MOCK_HEADER"].count("local wpType=10")==1, "Mock layout changed")
    header = mocks["MOCK_HEADER"].replace("local wpType=10","local wpType="+str(int(key[2:])))
    checks = (read(HERE/"check.lua").replace("@KEY@",key).replace("@SDK@",build.L0_SDK_VERSION)
              .replace("@OWN@",str(meta["bracer_animation"]).lower()).replace("@CASE@",case))
    with tempfile.TemporaryDirectory() as tmp:
        with ZipFile(build.build_l0(Path(tmp))) as z:
            source = z.read("reframework/autorun/wb14_l0_native2.lua").decode()
    require(source.count("-- OBSERVER "+key+"\n")==1, "Observer missing or duplicated in --l0 package")
    for lua in (lua51,lua54):
        rt = runtime(lua)
        rt.execute("\n".join([header,"local mod=(function()",source,"end)()",tick,checks]),name="@"+key+".lua")
        print("PASS", key, rt.lua_implementation, "packaged observer SDK", build.L0_SDK_VERSION)


def demo(build):
    root = build.WB14_ROOT
    used = build.LEGACY_KEYS | build.l0_observers().keys()
    key = next((f"wp{i:02}" for i in range(14) if f"wp{i:02}" not in used),None)
    require(key, "No free observer slots")
    with tempfile.TemporaryDirectory() as tmp:
        work = Path(tmp)
        for name in ("build.py","test_wb14.py","tools/wp03_ascendance_115.lua"):
            (work/name).parent.mkdir(exist_ok=True)
            shutil.copyfile(root/name,work/name)
        shutil.copytree(root/"src",work/"src",ignore=shutil.ignore_patterns("engines"))
        sample = load_build(work)
        create(sample,key,"offline_example")
        check(sample,key)


def main():
    if not __debug__:
        raise SystemExit("Checks require Python without -O")
    parser = argparse.ArgumentParser(description=__doc__)
    subs = parser.add_subparsers(dest="op",required=True)
    subs.add_parser("demo")
    subs.add_parser("adapt").add_argument("key",choices=["wp09"])
    existing = subs.add_parser("existing",help="Regression for wp09/wp10. Use tests/check_l0_sdk.py for 1.15.")
    existing.add_argument("key",choices=["l0","wp09","wp10"],nargs="?",default="l0")
    engines = existing.add_mutually_exclusive_group()
    engines.add_argument("--release",type=Path,help="Use verified v1.2.2-test Charge Blade script")
    engines.add_argument("--generated",action="store_true",help="Use trusted local Charge Blade engine")
    for op in ("new","check","migrate"):
        cmd = subs.add_parser(op)
        cmd.add_argument("key")
        if op=="new":
            cmd.add_argument("slug")
        if op=="migrate":
            cmd.add_argument("--dry-run",action="store_true",help="Validate without writing the manifest")
    args = parser.parse_args()
    build = load_build(Path.cwd())
    if args.op=="adapt":
        from adapt import create as adapt
        adapt(build.WB14_ROOT,HERE,args.key)
    elif args.op=="existing":
        from existing import run
        run(build,args)
    elif args.op=="demo":
        demo(build)
    else:
        require(re.fullmatch(r"wp(?:0[0-9]|1[0-3])",args.key), "Expected wp00..wp13")
        if args.op=="new":
            create(build,args.key,args.slug)
        elif args.op=="migrate":
            migrate(build,args.key,args.dry_run)
        else:
            check(build,args.key)


if __name__=="__main__":
    main()
