"""Offline WB14 contributor tools. Run from the target checkout root."""
import argparse
import ast
import importlib.util
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = Path.cwd()


def require(ok, message):
    if not ok:
        raise SystemExit(message)


def read(path):
    return path.read_text(encoding="utf-8-sig")


def scaffold(key, slug):
    n = int(key[2:])
    require(re.fullmatch("[a-z][a-z0-9_]{0,39}", slug), "Use a lowercase ASCII snake_case slug")
    module = f"weapons/{key}_{slug}.lua"
    def template(name):
        return (read(HERE / name).replace("@KEY@", key).replace("@N@", str(n))
                .replace("@SLUG@", slug))
    paths = {ROOT / "src" / module: template("plugin.lua.in"),
             ROOT / "tests" / (key+".lua"): template("case.lua.in"),
             ROOT / "docs" / (key+".md"): template("report.md.in")}
    return module, paths


def create(build, key, slug):
    require(not (ROOT/"BENCH_ONLY.md").exists(), "Use a main-based checkout")
    require(key not in build.WEAPON_REGISTRY, "Already registered: "+key)
    module, paths = scaffold(key, slug)
    require(not list((ROOT/"src/weapons").glob(key+"_*.lua")), "Existing weapon module")
    require(not any(p.exists() for p in paths), "Refusing to overwrite existing files")
    f = ROOT / "build.py"
    raw = f.read_bytes()
    nl = b"\r\n" if b"\r\n" in raw else b"\n"
    tree = ast.parse(raw)
    reg = next(node.value for node in tree.body if isinstance(node, ast.Assign)
               and isinstance(node.targets[0], ast.Name) and node.targets[0].id=="WEAPON_REGISTRY")
    lines = raw.splitlines(keepends=True)
    require(isinstance(reg, ast.Dict) and lines[reg.end_lineno-1].strip()==b"}", "Registry layout changed")
    code = "Wp"+key[2:]
    entry = f'''    "{key}": {{
        "sdk_min": "{build.SDK_VERSION}",
        "code": "{code}",
        "module": "{module}",
        "asset_dir": ASSETS_DIR / "{key}",
        "standalone_zip": "WB14-{code}-Fluffy.zip",
        "standalone_script": "reframework/autorun/wb14_{key}_{slug}.lua",
        "mod_name": "WB14 {code} {slug}",
        "description": "WB14 {code} Boost module",
    }},
'''
    lines.insert(reg.end_lineno-1, entry.encode().replace(b"\n", nl))
    updated = b"".join(lines)
    ast.parse(updated)
    suite = ROOT/"test_wb14.py"
    suite_raw = suite.read_bytes()
    sep = b"\r\n" if b"\r\n" in suite_raw else b"\n"
    anchor = sep.join([b"        else:", b'            chunk = "\\n".join([', b"                MOCK_HEADER,"])
    hook = read(HERE/"suite.py.in").encode().replace(b"\n",sep)
    if hook not in suite_raw:
        require(suite_raw.count(anchor)==1 and b"Native plugins supply" not in suite_raw,
                "Review standalone test dispatch before generating")
        suite_raw = suite_raw.replace(anchor,hook+anchor)
        ast.parse(suite_raw)
        suite.write_bytes(suite_raw)
        print("test_wb14.py")
    for path, text in paths.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        with path.open("xb") as out:
            out.write(text.encode())
        print(path.relative_to(ROOT))
    f.write_bytes(updated)
    print("build.py")


def check(build, key, demo=False):
    from lupa import lua51, lua54
    if demo:
        module, files = scaffold(key, "offline_example")
        plugin, case, _ = files.values()
        source = build.assemble_lua(["wp10"], "all", "WildsBracer_All")
        marker = "-- MODULE lifecycle"
        require(source.count(marker)==1, "Lifecycle marker changed")
        source = source.replace(marker, plugin+marker)
    else:
        meta = build.WEAPON_REGISTRY.get(key)
        require(meta and not meta.get("engine_src") and key!="wp10", "Expected a new native plugin")
        module = meta["module"]
        require(re.fullmatch("weapons/"+key+"_[a-z][a-z0-9_]*[.]lua",module), "Bad module name")
        require(meta["asset_dir"]==ROOT/"assets"/key and meta["code"]=="Wp"+key[2:], "Bad registry metadata")
        tree = ast.parse(read(ROOT/"build.py"))
        entries = next(v.value.keys for v in tree.body if isinstance(v,ast.Assign)
                       and isinstance(v.targets[0],ast.Name) and v.targets[0].id=="WEAPON_REGISTRY")
        names = [ast.literal_eval(k) for k in entries]
        require(len(names)==len(set(names)), "Duplicate registry keys")
        for field in ("module","code","standalone_zip","standalone_script"):
            values = [row[field].lower() for row in build.WEAPON_REGISTRY.values()]
            require(len(values)==len(set(values)), "Duplicate "+field)
        require((ROOT/"docs"/(key+".md")).is_file(), "Missing integration report")
        case = read(ROOT/"tests"/(key+".lua"))
        require("assert(" in case, "Add regression assertions")
        source = build.assemble_lua(["wp10",key], "all", "WildsBracer_All")
    # Read strings only. Importing the maintainer suite needs non-public conversion tools.
    mocks = {node.targets[0].id: ast.literal_eval(node.value)
             for node in ast.parse(read(ROOT/"test_wb14.py")).body
             if isinstance(node,ast.Assign) and isinstance(node.targets[0],ast.Name)
             and node.targets[0].id in ("MOCK_HEADER","TESTS")}
    header = mocks["MOCK_HEADER"]
    require(header.count("local wpType=10")==1 and "-- 1. Bootstrap" in mocks["TESTS"], "Mock layout changed")
    header = header.replace("local wpType=10","local wpType="+str(int(key[2:])))
    tick = mocks["TESTS"].split("-- 1. Bootstrap")[0]
    checks = read(HERE/"check.lua").replace("@KEY@",key).replace("@CASE@",case)
    for lua in (lua51,lua54):
        rt = lua.LuaRuntime()
        rt.execute("package.path='';package.cpath=''")
        if not demo:
            rt.compile(build.assemble_lua(sorted(build.WEAPON_REGISTRY),"all","WildsBracer_All"))
            standalone = build.assemble_lua([key],key,"WildsBracer_"+meta["code"])
            single = lua.LuaRuntime()
            single.execute("package.path='';package.cpath=''")
            single.execute(header+"\nlocal mod=(function()\n"+standalone+"\nend)()\n"+tick
                           +"tick(16,.12); assert(mod.active_plugin,'plugin missing'); assert(mod.alive and mod.active_plugin.id=='"+key+"')\n"
                           +"local p=mod.active_plugin; local target=wpType\ndo\n"+case
                           +"\nend\nassert(mod.stats.errors==0); mod.shutdown(); assert(not mod.alive)")
        rt.execute(header+"\nmod=(function()\n"+source+"\nend)()\n"+tick+checks)
        print("PASS",key,rt.lua_implementation,"L0 + wp10 + candidate")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    subs = parser.add_subparsers(dest="op",required=True)
    subs.add_parser("demo")
    subs.add_parser("adapt").add_argument("key",choices=["wp03","wp09"])
    existing = subs.add_parser("existing")
    existing.add_argument("key",choices=["all","l0","wp03","wp09","wp10"],nargs="?",default="all",
                          help="l0 runs wp09 and wp10 only. Use tests/check_l0_alpha.py for native 1.15.")
    engines = existing.add_mutually_exclusive_group()
    engines.add_argument("--release",type=Path,help="Use verified v1.2.2-test hosted scripts")
    engines.add_argument("--generated",action="store_true",help="Use trusted local generated engines")
    for op in ("new","check"):
        cmd = subs.add_parser(op)
        cmd.add_argument("key")
        if op=="new":
            cmd.add_argument("slug")
    args = parser.parse_args()
    require((ROOT/"src/boost/state.lua").is_file() and (ROOT/"build.py").is_file(), "Run from WB14 root")
    spec = importlib.util.spec_from_file_location("wb_build",ROOT/"build.py")
    build = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(build)
    if args.op=="adapt":
        from adapt import create as adapt
        adapt(ROOT,HERE,args.key)
        return
    if args.op=="existing":
        from existing import run
        run(build,args)
        return
    if args.op=="demo":
        check(build,"wp99",True)
        return
    require(re.fullmatch(r"wp(?:0[0-9]|1[0-3])",args.key), "Expected wp00..wp13")
    if args.op=="new":
        create(build,args.key,args.slug)
    else:
        check(build,args.key)


if __name__=="__main__":
    main()
