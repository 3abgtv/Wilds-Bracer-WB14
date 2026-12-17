"""Build the optional two-script CB07 overlay from an explicitly supplied HUD02 archive."""
import argparse
import hashlib
import io
import json
from pathlib import Path
import zipfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "dist/l0-native-v2/cb115"
NAME = "WB14-L0-115-CB07.zip"
MAIN = "reframework/autorun/wb14_all_weapons_boost.lua"
CB = "reframework/autorun/wb14/wp09_engine.lua"
SOURCE = ROOT / "src/native2/bracer_model.lua"
DRIVER = ROOT / "src/boost/wp09_driver115.lua"
RESTART = ROOT / "src/boost/wp09_restart115.lua"
FX = ROOT / "src/boost/wp09_fx115.lua"
GUI = ROOT / "src/ui/catalog115.lua"
BASE_VERSION = "1.2.2-hud115.2"
MODEL_VERSION = "1.2.2-model115.2"
DRIVER_VERSION = "1.2.2-cb115.1"
REFERENCE = "1.2.2-cb115.6"
VERSION = "1.2.2-cb115.7"
HUD_SHA = "b892ab9698d1806af9019dd5bbce445186c8c45b5d80706d8e821f64c43cd1e6"
MODEL_SHA = "3d8a115e3685f57da5cf54f801f1bd383bb55168dc367380344a3b45ffcacabe"
ENGINE_SHA = "63d786dc5e2930306f2e4f19283a1291595c62a13cce784c5fa94043b308220f"
BEFORE = {
    MAIN: "db11f7bbf05a0e3d81f3ab44b46c6aa732c212e2c1f00c7680bfd30e00755e5e",
    CB: ENGINE_SHA,
}
DRIVER_PAIR = {
    MAIN: "cadccfdfb1ae7f4d7844991a664984fd1c3a5dc41532715792bdd0f8e8ff9413",
    CB: "5e56216fd8ff2791bf80afbcc904224b31268683831cb57c53ad8123c03d5984",
}
CB06 = {
    MAIN: "b202451ce10989337d7ba5566bccdc28b8e236f052b7ca88b8deb9b78b2466bc",
    CB: "d859bab7e6df30d8d75b331f73e18c7ef1428d898a385aee598582291ca04db7",
}
AFTER = {
    MAIN: "f2d98b37c3076d509f74ee7b15b9c1ff04299de1928c7f46395aae82bc425657",
    CB: "88402579a2bb3757dd0c0caf5b319b11a51dd3063af1bd25fa037ecb57e3a9cc",
}
if not __debug__:
    raise RuntimeError("CB07 requires verification with assertions enabled")


def sha(blob):
    return hashlib.sha256(blob).hexdigest()


def hashes(files):
    return {path: sha(data) for path, data in files.items()}


def baseline(path):
    # Check the complete archive, including the original 1.15 files, before
    # parsing any ZIP entries. Only the two WB14 scripts are ever read out.
    if path.stat().st_size != 60568158:
        raise ValueError("Expected the pinned HUD02 archive")
    data = path.read_bytes()
    if sha(data) != HUD_SHA:
        raise ValueError("HUD02 SHA-256 mismatch")
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        assert not any("wp03_engine" in name for name in archive.namelist())
        pair = {name: archive.read(name) for name in BEFORE}
    assert hashes(pair) == BEFORE
    return pair


def edit(text, changes):
    original = text
    for old, new in changes:
        assert text.count(old) == 1, old
        text = text.replace(old, new)
    restored = text
    for old, new in reversed(changes):
        assert restored.count(new) == 1, new
        restored = restored.replace(new, old)
    assert restored == original
    return text


def add_model(lua):
    original = lua.decode("utf8")
    code = SOURCE.read_text("utf8")
    for forbidden in ("instantiate", "destroy", "create_resource", "create_userdata",
                      "create_instance", "add_ref", "release_ref", "getLayer", "get_element",
                      "getJoint", "setParent", "changeMotion", "changeAction", "requestEffect",
                      "set_field", "set_native_field", "sdk.hook", "sdk.to_", "get_native_field"):
        assert forbidden not in code, forbidden
    assert code.count('call("set_') == 1 and 'call("set_"..prop,value)' in code
    assert 'local flags={{"mesh","Enabled"},{"mesh","DrawDefault"},{"object","DrawSelf"}}' in code
    assert "sdk.is_managed_object" in code and "_GauntletSlinger" in code
    assert "mod.arm115" not in original and "wp03_engine" not in original
    assert 'wp10={owner="L0-115",hud="catalog",arm="off"}' in original
    assert 'wp09={owner="WB14",hud="hosted",arm="baseline"}' in original
    assert original.count(BASE_VERSION) == 2
    anchors = {
        # Gate only the old L0 model for wp09. external_gauntlet would mute its audio too.
        "            and not gm.disabled and mod.active_plugin~=nil\n":
            '            and not gm.disabled and mod.active_plugin~=nil\n'
            '            and mod.active_plugin.id~="wp09"\n',
        "-- MODULE lifecycle": code + "\n-- MODULE lifecycle",
        "    function mod.teardown_active(reason)\n":
            '    function mod.teardown_active(reason)\n        if mod.bracer_model then mod.bracer_model.release() end\n',
        "        if mod.bracer_report then":
            '        run("bracer.model",mod.bracer_model.sync,now,snap)\n        if mod.bracer_report then',
    }
    return edit(original.replace(BASE_VERSION, MODEL_VERSION), list(anchors.items())).encode()


def add_driver_ui(lua):
    assert sha(lua) == MODEL_SHA
    original = lua.decode()
    assert original.count(MODEL_VERSION) == 2
    # The hosted engine remains the only ledger. Feed its snapshot to the
    # existing catalog renderer and keep only the CB-specific D2D overlays.
    text = edit(original, [
        ('wp09={owner="WB14",hud="hosted",arm="baseline"}',
         'wp09={owner="WB14",hud="catalog",arm="baseline"}'),
        ('function p.cb_main(visible,editing)\n',
         'function p.cb_main(visible,editing)\n'
         '        if mod.active_plugin and mod.active_plugin.bracer and mod.active_plugin.bracer.hud=="catalog" then return false end\n'),
        ('if p.uses_hosted_hud or (p.bracer and mod.boost.in_tent)',
         'if p.uses_hosted_hud or (p.bracer and (p.bracer.hud=="catalog" or mod.boost.in_tent))'),
        ('Use Native GUI025000 Boost HUD (Auto-Fallback)', 'Show GUI025000 Boost HUD'),
        ('启用原生 GUI025000 增幅 HUD（失败自动回退）', '显示 GUI025000 增幅 HUD'),
    ])
    text = text.replace(MODEL_VERSION, DRIVER_VERSION)
    for old, new in [('d2d_only', 'catalog_unavailable'), ('d2d_selected', 'catalog_hidden')]:
        assert text.count(old) == 3
        text = text.replace(old, new)
    assert text.count((ROOT / "tools/wp03_ascendance_115.lua").read_text("utf8")) == 1
    assert text.count(SOURCE.read_text("utf8")) == 1
    return text.encode()


def add_driver(lua):
    assert sha(lua) == ENGINE_SHA
    driver = DRIVER.read_text("utf8")
    original = lua.decode().replace("\r\n", "\n")
    assert original.replace("\n", "\r\n").encode() == lua
    text = edit(original, [
        ('mod.wb14=_G.WB14_HOST\n', 'mod.wb14=_G.WB14_HOST\n' + driver + '\n'),
        # Let stowed Z enter the existing buffered neutral gesture path. It
        # cannot enter both that path and the drawn sword/axe dispatch.
        ('        if fresh_driver and not held and not boost.input_on(input,api.boost_dodge)and boost.current_state',
         '        local driver_edge=fresh_driver and not held and not boost.input_on(input,api.boost_dodge)\n'
         '        if driver_edge and boost.current_state'),
        ('        local key_down=modifier and not boost.key_down and not pad_conflict',
         '        local key_down=modifier and not boost.key_down and not pad_conflict\n'
         '        local stowed_driver=mod.driver115.stowed(driver_edge,s,modifier,held,neutral,pad_conflict or restricted)'),
        ('if neutral_eligible and(key_down or(neutral and not boost.pad_neutral))then',
         'if neutral_eligible and(key_down or stowed_driver or(neutral and not boost.pad_neutral))then'),
        ('if not guard_handled and key_down and not held and not neutral and neutral_eligible',
         'if not guard_handled and (key_down or stowed_driver) and not held and not neutral and neutral_eligible'),
        ('boost.key_pending={hunter=h,handling=w,mode=w:call("get_Mode"),stowed=s.category==0,',
         'boost.key_pending={driver_stowed=stowed_driver,hunter=h,handling=w,mode=w:call("get_Mode"),stowed=s.category==0,'),
        ('if pending and(not boost.neutral_state(s)or pending.stowed~=(s.category==0)',
         'if pending and((pending.driver_stowed and mod.driver115.invalid(pending,now,boost.input_on(input,api.boost_dodge)))\n'
         '            or not boost.neutral_state(s)or pending.stowed~=(s.category==0)'),
        # Mark only a directly pressed Driver key. Ordinary attacks, legacy
        # chords and follow-ups never gain permission to restart the timer.
        ('                single=fresh_driver,',
         '                single=fresh_driver,driver_serial=fresh_driver and boost.state.serial or nil,'),
        ('        local i={chord=-b.serial,guard=true,',
         '        if b.driver_serial and b.driver_serial~=boost.state.serial then boost.intent=nil;return false end\n'
         '        local i={driver_serial=b.driver_serial,chord=-b.serial,guard=true,'),
        ('        axe.pending=p;axe.candidate=nil;axe.morph=nil;axe.native_entry_only=nil',
         '        mod.driver115.tag(p,i)\n        axe.pending=p;axe.candidate=nil;axe.morph=nil;axe.native_entry_only=nil'),
        ('        quick.pending=p;quick.candidate=nil',
         '        mod.driver115.tag(p,i)\n        quick.pending=p;quick.candidate=nil'),
        ('local manual=route=="neutral" or route=="guard"',
         'local manual=mod.driver115.restart(ticket,route) or route=="neutral" or route=="guard"'),
        ('        if not mod.wb14.boost.policy.pay(s,mod.skills.rate("prolonger",mod.cache.hunter,true),"activation",manual) then return false end',
         '        local restarting=s.phase=="active"\n'
         '        if not mod.wb14.boost.policy.pay(s,mod.skills.rate("prolonger",mod.cache.hunter,true),"activation",manual) then return false end\n'
         '        if restarting then stats.boost.reactivations=stats.boost.reactivations+1 end'),
        ('    function hud.editing(component)\n',
         '    function hud.editing(component)\n        if component=="main" then return false end\n'),
        ('拔刀后单按动作键，即可按当前形态发动剑或斧增幅。', '单按动作键，收刀时原地增幅，拔刀时发动剑或斧增幅。成功重开消耗一格。'),
        ('With your weapon drawn, press the Driver key for the current mode.',
         'The Driver key activates Boost when sheathed or the current mode when drawn. Each restart costs one stock.'),
        ('拔刀后单按 %s 或输入 %s＋轻攻击＋重攻击，发动剑／斧增幅动作。',
         '单按 %s，收刀时原地增幅，拔刀时发动剑／斧增幅。拔刀时也可输入 %s＋轻攻击＋重攻击。'),
        ('With your weapon drawn, press %s or %s + Light + Heavy Attack for your Boost Driver.',
         'Press %s to activate Boost when sheathed or use the Driver when drawn. With the weapon drawn you can also use %s + Light + Heavy Attack.'),
    ])
    for token in ('sdk.', 'getLayer(', 'get_element(', 'changeMotion(', 'instantiate(', 'add_ref(',
                  'set_field(', 'changeActionRequest', 'boost.pay(', 'boost.policy.pay('):
        assert text.count(token) == original.count(token), token
    return text.replace("\n", "\r\n").encode()


def add_catalog(data):
    text = data.decode()
    assert text.count(DRIVER_VERSION) == 2
    start = text.index("-- GUI025000 parameters on the L0-created")
    stop = text.index("-- MODULE ui/native_hud", start)
    gui = GUI.read_text("utf8")
    for forbidden in ("instantiate(", "create_userdata", "to_managed_object", "set_native_field", "write_",
                      "get_element(", "getLayer(", "sdk.hook", "sdk.to_", "changeAction", "setParent(",
                      "requestEffect", "create_resource", "get_Item"):
        assert forbidden not in gui
    text = edit(text, [
        (text[start:stop], gui + "\n"),
        ("    local function init_impl()\n", "    local function init_impl()\n        hud.catalog_font=nil;hud.catalog_size=nil\n"),
        ("    local function paint_d2d()\n        if not mod.alive then return end\n",
         "    local function paint_d2d()\n        if not mod.alive then return end\n"
         "        local ok,err=pcall(mod.draw_catalog_numbers,hud)\n"
         "        if not ok then mod.native_hud.stats.number_error=tostring(err) end\n"),
    ])
    assert text.count((ROOT / "tools/wp03_ascendance_115.lua").read_text("utf8")) == 1
    return text.replace(DRIVER_VERSION, REFERENCE).encode()


def remove_duplicate_fx(data):
    original = data.decode().replace("\r\n", "\n")
    def block(start, end):
        pos = original.index(start)
        return original[pos:original.index(end, pos)]

    # CB03 showed the complete existing 1.15 effect with zero private plays.
    # Keep the common hook for independent CB techniques. Neither the old
    # burning hand nor a second gauntlet effect should be requested here.
    changes = [
        (block("    function flame.update()", "    function flame.error(err)"),
         "    function flame.update()\n        if not flame.disabled and not flame.bound and flame.wanted() then flame.install() end\n    end\n"),
        ("            local e=flame.current\n            local j=mod.jet and mod.jet.current",
         "            local j=mod.jet and mod.jet.current -- independent action effects"),
        ("not e and not j and not explosion and not charge and not residue",
         "not j and not explosion and not charge and not residue"),
        ("storage.cb_boost_flame=nil;storage.cb_boost_jet=nil;storage.cb_boost_jet_context=nil",
         "storage.cb_boost_jet=nil;storage.cb_boost_jet_context=nil"),
        ("            if e and not flame.disabled and mod.same(h,e.hunter)then storage.cb_boost_flame=e end",
         "            -- Existing 1.15 arm visuals are owned by their provider."),
        ("local storage=thread.get_hook_storage();local e=storage and storage.cb_boost_flame",
         "local storage=thread.get_hook_storage() -- no resident flame token"),
        (block("            if not flame.disabled and e and e==flame.current", "            local j=storage and storage.cb_boost_jet"),
         "            -- Dispatch only confirmed technique effects.\n"),
        (block("    function flame.native_start(hunter,go)", "    -- Resource and game-object access belongs"),
         "    -- No resident activation effect or attachment cache.\n"),
        ("        local receipt=boost.ignition;boost.ignition=nil",
         "        boost.ignition=nil -- audio already queued by the caller"),
        (block("        if receipt and now-receipt.time", "        local kind,seconds=attack(s)"),
         "        -- Attack-specific jets remain separate from activation.\n"),
    ]
    text = edit(original, changes)
    for token in ('jet.start("activation_"', "storage.cb_boost_flame", "flame.native_start",
                  "flame.native_update", "mod.wb14.bracer_fx"):
        assert token not in text
    assert text.count('mod.ignition_audio.queue(boost.ignition)') == 1
    assert text.count('jet.start(kind,seconds,kind=="saed"and u or epoch)') == 1
    assert text.count(DRIVER.read_text("utf8")) == 1
    for token in ("boost.policy.pay(", "boost.pay(", "changeActionRequest", "sdk.hook", "set_native_field("):
        assert original.count(token) == text.count(token)
    return text.replace("\n", "\r\n").encode()


def add_gesture(data):
    original = data.decode().replace("\r\n", "\n")
    helpers = RESTART.read_text("utf8")
    driver = DRIVER.read_text("utf8")
    text = edit(original, [
        (driver, driver + "\n" + helpers),
        ("    function boost.begin_neutral(h,w)\n",
         "    function boost.begin_neutral(h,w,keyboard)\n"),
        ('        if boost.can_start() then\n            if boost.neutral or not mod.same(h,mod.cache.hunter)',
         '        local restart=keyboard and boost.can_start()\n'
         '        if restart and not mod.driver115.key_ready(h,w) then return false end\n'
         '        if not keyboard and boost.can_start() then\n            if boost.neutral or not mod.same(h,mod.cache.hunter)'),
        ('            boost.begin_neutral(h,w)\n        end\n        boost.key_down=modifier;boost.pad_neutral=neutral',
         '            boost.begin_neutral(h,w,not pending.driver_stowed)\n'
         '        end\n        boost.key_down=modifier;boost.pad_neutral=neutral'),
        ('        s.frames=s.gesture and s.gesture.frames or DEV.boost_neutral_finish_frame',
         '        if restart and not s.gesture then return false end\n'
         '        s.g_restart=restart or false\n'
         '        s.frames=s.gesture and s.gesture.frames or DEV.boost_neutral_finish_frame'),
        ('        stats.techniques.neutral_last=s.record;',
         '        s.record.keyboard_restart=s.g_restart\n        stats.techniques.neutral_last=s.record;'),
        ("        for slot=17,13,-1 do\n            local l=m:call('getLayer',slot)\n",
         "        for slot=17,13,-1 do\n"
         "            if not mod.driver115.key_slot(s,m,slot) then return false end\n"
         "            local l=m:call('getLayer',slot)\n"
         "            if s.g_restart and l and not sdk.is_managed_object(l) then return false end\n"),
        ('        s.action=action;s.layer=mod.cache.motion and mod.cache.motion:call("getLayer",0)\n',
         '        if not mod.driver115.key_slot(s,mod.cache.motion,0) then boost.finish_neutral("lost motion");return end\n'
         '        s.action=action;s.layer=mod.cache.motion and mod.cache.motion:call("getLayer",0)\n'
         '        if s.g_restart and not mod.driver115.key_owner(s) then s.layer=nil end\n'),
        ('    local function same_owner(s)\n        return mod.same(s.hunter,mod.cache.hunter)\n',
         '    local function same_owner(s)\n        return mod.driver115.key_owner(s) and mod.same(s.hunter,mod.cache.hunter)\n'),
        ('            if not mod.same(s.hunter,mod.cache.hunter)then return end\n            restore_guard(s)',
         '            if not mod.driver115.key_owner(s) or not mod.same(s.hunter,mod.cache.hunter)then return end\n'
         '            restore_guard(s)'),
        ('            else committed=boost.pay(s,"neutral")end',
         '            else committed=mod.driver115.key_confirm(s) and boost.pay(s,"neutral")end'),
    ])
    for token in ("boost.policy.pay(", "boost.pay(", "changeActionRequest", "sdk.hook", "changeMotion("):
        assert text.count(token) == original.count(token)
    return text.replace("\n", "\r\n").encode()


def reference(path):
    base = baseline(path)
    main = add_driver_ui(add_model(base[MAIN]))
    engine = add_driver(base[CB])
    assert hashes({MAIN: main, CB: engine}) == DRIVER_PAIR
    files = {MAIN: add_catalog(main), CB: remove_duplicate_fx(engine)}
    assert hashes(files) == CB06
    return files


def add_effects(data):
    original = data.decode()
    effect = FX.read_text("utf8")
    assert original.count(REFERENCE) == 2
    for token in ("instantiate(", "getLayer(", "setParent(", "changeMotion(", "get_element(",
                  "set_native_field(", "sdk.to_", "sdk.hook", "create_userdata", "wp03_engine"):
        assert token not in effect
    assert effect.count('call("get_Item",0)') == effect.count('call("getResources",0)') == 1
    assert effect.count('provider:call(method,') == 1
    text = edit(original, [
        ("    function api.sync(now,s)\n",
         "    function api.has_provider(p)\n        return blocked or owner(p)~=nil\n    end\n"
         "    function api.sync(now,s)\n"),
        ("-- MODULE lifecycle", effect + "\n-- MODULE lifecycle"),
        ("        if mod.bracer_model then mod.bracer_model.release() end",
         "        if mod.bracer_fx then mod.bracer_fx.stop() end\n"
         "        if mod.bracer_model then mod.bracer_model.release() end"),
    ])
    assert text.count((ROOT / "tools/wp03_ascendance_115.lua").read_text("utf8")) == 1
    return text.replace(REFERENCE, VERSION).encode()


def wire_effects(data):
    original = data.decode().replace("\r\n", "\n")
    # Reuse the existing CB effect callback and the confirmed payment receipt.
    # The hook storage only carries an opaque sequence number across callbacks.
    text = edit(original, [
        ("        boost.ignition=nil -- audio already queued by the caller",
         "        local receipt=boost.ignition;boost.ignition=nil\n"
         "        if receipt then mod.wb14.bracer_fx.ignite(mod,receipt) end"),
        ("        mod.wb14.boost.policy.stop(s,reason)\n",
         "        mod.wb14.boost.policy.stop(s,reason)\n"
         "        if mod.wb14.bracer_fx then mod.wb14.bracer_fx.stop() end\n"),
        ("    function flame.reset()\n",
         "    function flame.reset()\n        if mod.wb14.bracer_fx then mod.wb14.bracer_fx.stop() end\n"),
        ("        -- Sample the gesture before dispatching this frame's arm effect and sound.",
         "        mod.wb14.bracer_fx.maintain(mod)\n"
         "        -- Sample the gesture before dispatching this frame's arm effect and sound."),
        ("            if not mod.alive or(not j and not explosion and not charge and not residue)then return end",
         "            if not mod.alive then return end\n"
         "            local fx=mod.wb14.bracer_fx\n"
         "            if not j and not explosion and not charge and not residue and not fx.pending() then return end"),
        ("            -- Existing 1.15 arm visuals are owned by their provider.",
         "            storage.cb07_token=fx.capture(h)"),
        ("            -- Dispatch only confirmed technique effects.",
         "            if storage and storage.cb07_token then\n"
         "                local token=storage.cb07_token;storage.cb07_token=nil\n"
         "                mod.wb14.bracer_fx.post(mod,token)\n"
         "            end\n"
         "            -- Dispatch only confirmed technique effects."),
    ])
    for token in ("boost.policy.pay(", "boost.pay(", "changeActionRequest", "sdk.hook",
                  "set_native_field(", 'jet.start(kind,seconds', "mod.ignition_audio.queue("):
        assert text.count(token) == original.count(token)
    return text.replace("\n", "\r\n").encode()


def candidate(path):
    previous = reference(path)
    return {MAIN: add_effects(previous[MAIN]), CB: wire_effects(add_gesture(previous[CB]))}


def assemble(path):
    files = candidate(path)
    assert hashes(files) == AFTER, "Unreviewed CB07 output"
    return files


def make(path):
    files = assemble(path)
    buffer = io.BytesIO()
    with zipfile.ZipFile(buffer, "w") as archive:
        for name, blob in files.items():
            info = zipfile.ZipInfo(name, (2026, 12, 17, 0, 0, 0))
            info.create_system = 0
            archive.writestr(info, blob, compress_type=zipfile.ZIP_DEFLATED)
    package = buffer.getvalue()
    digest = sha(package)
    record = dict(version=VERSION, baseline=HUD_SHA, zip=digest, before=BEFORE, after=AFTER)
    folder = OUT / digest[:12]
    folder.mkdir(exist_ok=True, parents=True)
    for name, blob in [(NAME, package), ("manifest.json", json.dumps(record, indent=2).encode())]:
        target = folder / name
        if not target.exists():
            with target.open("xb") as stream:
                stream.write(blob)
        if target.read_bytes() != blob:
            raise FileExistsError(f"Conflicting output at {target}")
    with zipfile.ZipFile(folder / NAME) as check:
        assert check.namelist() == list(files)
        assert all(check.read(k) == blob for k, blob in files.items())
    return folder / NAME


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("hud02", type=Path, help="Local, unmodified WB14-L0-115-HUD02.zip")
    print(make(parser.parse_args().hud02))
