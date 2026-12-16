"""Add one post-integration transform to the main-based checkout."""


def create(root, here, key):
    if (root/"BENCH_ONLY.md").exists():
        raise SystemExit("Use a main-based checkout")
    path = root/"tools/port_ref_weapons.py"
    raw = path.read_bytes()
    nl = b"\r\n" if b"\r\n" in raw else b"\n"
    test = root/"tests"/(key+"_host.lua")
    name = "refine_"+key
    if test.exists() or name.encode() in raw:
        raise SystemExit("Existing refinement or test. Edit it instead.")
    var = "ls" if key=="wp03" else "cb"
    expr = f'integrate_engine({var},"{key}")'.encode()
    anchor = b"def port_long_sword(" if key=="wp03" else b"def port_charge_blade("
    if raw.count(expr)!=1 or raw.count(anchor)!=1:
        raise SystemExit("Porter layout changed. Review integration manually.")
    def template(file):
        return (here/file).read_text("utf8").replace("@KEY@",key).encode().replace(b"\n",nl)
    updated = raw.replace(expr,name.encode()+b"("+expr+b")")
    updated = updated.replace(anchor,template("host.py.in")+nl+nl+anchor)
    compile(updated,str(path),"exec")
    test.parent.mkdir(exist_ok=True)
    with test.open("xb") as out:
        out.write(template("host.lua.in"))
    path.write_bytes(updated)
    print(name, path.relative_to(root),test.relative_to(root))
