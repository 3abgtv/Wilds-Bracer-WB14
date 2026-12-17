"""Deterministic asset & lossless engine porter from trimmed LS 2.0.9 & CB 2.0.6 archives into WB14.

Reads (strictly read-only):
  - wb14/dist/WB14-Ref-Wp03-LongSword-2.0.9-Trimmed.zip
  - wb14/dist/WB14-Ref-Wp09-ChargeBlade-2.0.6-Trimmed.zip

Generates:
  - wb14/assets/hud/WB14_HUD/*.png                    (652 shared author HUD sprites)
  - wb14/assets/hud_cb/WB14_HUD_CB/*.png              (143 CB-only energy HUD sprites)
  - wb14/assets/wp03/...                              (LS native motbank/motlist/sound/vfx/flash/font)
  - wb14/assets/wp09/...                              (CB native motbank/motlist/sound/vfx/font)
  - wb14/src/weapons/engines/wp03_engine.lua          (LS 2.0.9 hosted engine, default scale 0.75)
  - wb14/src/weapons/engines/wp09_engine.lua          (CB 2.0.6 hosted engine, default scale 0.75)
"""
from __future__ import annotations

import json
import zipfile
from pathlib import Path

WB14_ROOT = Path(__file__).resolve().parent.parent
DIST_DIR = WB14_ROOT / "dist"
ASSETS_DIR = WB14_ROOT / "assets"
ENGINES_DIR = WB14_ROOT / "src" / "weapons" / "engines"

LS_ZIP = DIST_DIR / "WB14-Ref-Wp03-LongSword-2.0.9-Trimmed.zip"
CB_ZIP = DIST_DIR / "WB14-Ref-Wp09-ChargeBlade-2.0.6-Trimmed.zip"


def replace_once(text: str, target: str, replacement: str, label: str) -> str:
    cnt = text.count(target)
    assert cnt == 1, f"[{label}] Expected exactly 1 match for anchor, got {cnt}: {target[:100]!r}"
    return text.replace(target, replacement, 1)


def clean_dir_files(root: Path) -> None:
    if root.is_dir():
        for p in sorted(root.rglob("*"), reverse=True):
            if p.is_file():
                p.unlink()
            elif p.is_dir():
                try:
                    p.rmdir()
                except OSError:
                    pass


def write_blob(dest: Path, blob: bytes) -> None:
    dest.parent.mkdir(parents=True, exist_ok=True)
    dest.write_bytes(blob)


# WB14's shared policy runs inside the engines' native input windows. No
# second command dispatcher, motion player or damage path for these weapons.
def integrate_engine(src: str, wid: str) -> str:
    ls = wid == "wp03"

    def patch(old: str, new: str) -> None:
        nonlocal src
        src = replace_once(src, old, new, f"{wid} {old[:45]}")

    anchor = "local function initialize_runtime()" if ls else "-- MODULE tuning"
    bridge = """
mod.wb14=_G.WB14_HOST
function mod.wb14_sync(host)
    return host.weapon_host.apply(mod,'@ID@')
end
function mod.wb14_menu()
    local host=mod.wb14
    return (host and host.ui and host.ui.window_open) or (reframework and reframework:is_drawing_ui())
end
function mod.wb14_pad(pad,on,left,right,shoulder,dash,primary,secondary,weapon_id)
    local input=mod.wb14.input
    local lb=input.pad_indices.lb
    return input.pad_chords(on(pad,left),on(pad,right),on(pad,shoulder) or on(pad,dash),
        lb~=nil and on(pad,lb),on(pad,primary),on(pad,secondary),weapon_id or "@ID@")
end
""".replace("@ID@", wid)
    # Only gate gameplay, never suppress the original HUD or its editing tools.
    start=src.index(anchor)
    end=src.index("    function hud.pad_labels(")
    assert start < end and "reframework and reframework:is_drawing_ui()" in src[start:end]
    src=src[:start]+bridge+src[start:end].replace("reframework and reframework:is_drawing_ui()", "mod.wb14_menu()")+src[end:]
    patch("    function key.driver_down()", """    function key.driver_down()
        if mod.wb14.cfg.enable_driver_hotkey==false then key.driver_held=nil;return false end""")
    patch('            neutral={resolve("DASH_TOGGLE")or"?",resolve("CAMERA_LOCK_CHANGE")or"?"},',
          '''            neutral={resolve("DASH_TOGGLE")or"?",resolve("CAMERA_LOCK_CHANGE")or"?"},
            alt_neutral={resolve("CAMERA_RESET")or resolve("ITEM_SELECT")or"?",resolve("DASH_TOGGLE")or"?"},''')
    patch('        local id=kind..":"..tostring(style)..":"..tostring(glyph)', '''        local cfg=mod.wb14.cfg
        local preset=kind=="neutral" and cfg.pad_boost_preset or kind=="driver" and cfg.pad_driver_preset or 1
        if preset==3 then return {"-"} end
        if preset==4 then return {"Custom"} end
        local id=kind..":"..tostring(style)..":"..tostring(glyph)..":"..tostring(preset)''')
    patch('        local family=labels[style]or labels[2];local result={}', '''        if preset==2 and map then
            if kind=="neutral" then keys=map.alt_neutral
            elseif kind=="driver" then keys={map.neutral[1],map.neutral[2],map.driver[2],map.driver[3]} end
        end
        local family=labels[style]or labels[2];local result={}''')
    start=src.index("    local guard={busy=false}\n    mod.d2d_guard=guard")
    end=src.index("        return ok\n    end",start)+len("        return ok\n    end")
    assert "owner.d2d_failed=true" in src[start:end] and "stats.reentries" in src[start:end]
    patch(src[start:end], """    mod.stats.d2d={reentries=0,failures=0}
    mod.d2d_guard={run=function(owner,fn,on_error)
        return mod.wb14.d2d_guard.run(owner,fn,on_error,mod)
    end}""")
    if ls:
        patch("api.pad_dash,api.pad_left,api.pad_right})do", "api.pad_dash,api.pad_left,api.pad_right,mod.wb14.input.pad_indices.lb})do")
        a=src.index("        local neutral=on(pad,api.pad_left)")
        b=src.index("        return neutral,attacks and modifier,modifier",a)
        patch(src[a:b]+ "        return neutral,attacks and modifier,modifier",
              """        return mod.wb14_pad(pad,on,api.pad_left,api.pad_right,api.pad_shoulder,api.pad_dash,
            api.pad_primary or 0,api.pad_secondary or 1)""")
        patch("local hotkey=mod.hotkey.down(mod.cfg.boost_key)and not mod.input.key_paid",
              "local hotkey=mod.wb14.cfg.enable_driver_chord~=false and mod.hotkey.down(mod.cfg.boost_key)and not mod.input.key_paid")
        patch("local shoulder=on(pad,api.pad_shoulder)or on(pad,api.pad_dash)",
              "local shoulder=k.controller_hold and pad~=nil")
        patch("    re.on_script_reset(mod.shutdown)", "    -- WB14 owns the reset callback.")
        patch("    re.on_script_reset(stop)", "    -- The host owns bootstrap cancellation.")
    else:
        patch('or boost.input_on(pad,api.boost_rstick)then return end',
              'or boost.input_on(pad,api.boost_rstick)or boost.input_on(pad,mod.wb14.input.pad_indices.lb)then return end')
        a=src.index('        local pad_modifier=boost.input_on(pad,api.boost_shoulder)')
        b=src.index('        local fresh_driver=',a)
        patch(src[a:b],'''        local neutral,controller,pad_modifier=mod.wb14_pad(pad,boost.input_on,
            api.boost_lstick,api.boost_rstick,api.boost_shoulder,api.boost_dash,0,1)
        local chord_key=mod.wb14.cfg.enable_driver_chord~=false and modifier
        local held=(chord_key and not boost.key_consumed and light and heavy)or controller
''')
        patch("        local neutral=boost.input_on(pad,api.boost_lstick)and boost.input_on(pad,api.boost_rstick)",
              "        if controller then neutral=false end")
        patch("boost.pad_chord.poll(input,pad,held,neutral,pad_modifier,modifier)",
              "boost.pad_chord.poll(input,pad,held,neutral,pad_modifier,chord_key)")
        patch("    if re.on_script_reset then re.on_script_reset(function()",
              "    function mod.shutdown()\n        if mod.wb14_closed then return end\n        mod.wb14_closed=true")
        patch('    end) end\n    log.info("[Charge Blade Boost] "..mod.VERSION',
              '    end\n    log.info("[Charge Blade Boost] "..mod.VERSION')
    if ls:
        bank_check="matches(list:call('get_Item',i))"
        assert src.count(bank_check)==2
        src=src.replace(bank_check,"mod.wb14.vfx_sfx.matches_bank(list,i,matches)")
    else:
        patch('matches(list:call("get_Item",i),pathWanted)',"mod.wb14.vfx_sfx.matches_bank(list,i,matches,pathWanted)")
    a=src.index("        v.reserve=clamp(s.reserve/mod.DEV.boost_cost,0,3)")
    b=src.index("\n",src.index("        v.time=v.active and clamp(s.remaining/duration,0,1)or 0",a))
    assert "local duration=boost.duration()" in src[a:b] and src[a:b].count("\n")==3
    src=src[:a]+"        local duration=boost.duration()\n        mod.wb14.presentation.gauge(v,s,mod.DEV.boost_cost,duration)"+src[b:]
    if ls:
        patch("                if not held then r.release(s.controller_activation",
              """                if mod.wb14.input.flash_press(keys,r.previous) then r.release('fresh attack')
                elseif not held then r.release(s.controller_activation""")
        patch("        local ok,err=pcall(mod.jet.emit,'foresight_ready')\n        if mod.gauntlet then mod.gauntlet.cue({serial=boost.state.serial},'on_flash',f)end",
              "        local ok,err=pcall(mod.jet.emit,'foresight_ready')")
        # Direct release is not a new activation. Keep normal entry markers.
        patch("""            if s.from_charge and not s.seat_sound and f>=8 then
                s.seat_sound=true
                if mod.gauntlet then mod.gauntlet.cue({serial=boost.state.serial},'on_flash',f)end
            end""", "            -- Direct charge release has no wrist ignition cue.")
        patch("if not s or s.ignition_sound_claimed then return end",
              "if not s or s.from_charge or s.ignition_sound_claimed then return end")
        patch("w.award(s,'follow_first',false);mod.jet.emit('radiance_followup_hit')",
              "w.award(s,'follow_first',false) -- keep the dedicated contact sparks, no second ignition")
        # EX026's separate sound layer is scheduled by L0 after hit confirmation.
        patch("if f>=P.follow_hit_on and not s.burst then s.burst=true;mod.jet.emit('radiance_followup')end",
              "if s.follow_hit_at and not s.burst then s.burst=true;mod.jet.emit('radiance_followup')end")
        patch("if f>=P.second_hit_on and not s.burst then s.burst=true;mod.jet.emit('radiance_followup_second')end",
              "if s.second_hitted and not s.burst then s.burst=true;mod.jet.emit('radiance_followup_second')end")
        patch("layers[i]={params=jet.params[i],color=color,base_alpha=alpha,custom=i==2}",
              """if i==2 or (kind~='radiance_followup' and kind~='radiance_followup_second') then
                layers[#layers+1]={params=jet.params[i],color=color,base_alpha=alpha,custom=i==2}
            end""")
        patch(
            "if not cfg.boost_hud or (not v.main_visible and not boost.hud_edit)then",
            "if not cfg.boost_hud or (not v.main_visible and not boost.hud_edit) or (mod.wb14 and mod.wb14.weapon_host and mod.wb14.native_hud.reserves_main())then",
        )
        patch(
            "if (not hud.visible()or hud.shortcut_hidden)and not boost.hud_edit then motion.hide();return end",
            "if (not hud.visible()or hud.shortcut_hidden or (mod.wb14 and mod.wb14.weapon_host and mod.wb14.native_hud.reserves_main()))and not boost.hud_edit then motion.hide();return end",
        )
        # Drain a cue early only on successful L0 dispatch. Otherwise preserve the original queue.
        patch("            elseif binding and binding.ready and base.info and", """            elseif not (binding and binding.ready and base.info)
                and (not e.receipt or e.receipt.visible or now-e.row.queued>=.2)
                and mod.wb14.weapon_host.route_gauntlet_audio(e.name,e.record.serial,e.row.frame) then
                table.remove(pending,i)
                e.row.hosted=true;e.row.visible=e.receipt and e.receipt.visible;e.receipt=nil
                stats.requests=stats.requests+1;mod.status_written=false
            elseif binding and binding.ready and base.info and""")
        ls_gauntlet_play_anchor = (
            "        local data=cue[e.name]\n"
            "        local info=assert(base.info:call('MemberwiseClone()')):add_ref()\n"
            "        info:set_field('_TriggerId',data.trigger);info:set_field('_EventId',data.event)\n"
            "        info:set_field('_OffsetJointHash',data.joint or 0xFFFFFFFF)\n"
            "        assert(info:call('get_EventId')==data.event and info:call('get_TriggerId')==data.trigger,'LS wrist event mismatch')"
        )
        patch(
            ls_gauntlet_play_anchor,
            "        local data=cue[e.name]\n"
            "        if mod.wb14 and mod.wb14.weapon_host and mod.wb14.weapon_host.route_gauntlet_audio(e.name,e.record and e.record.serial,e.row and e.row.frame)then\n"
            "            e.row.hosted=true;e.row.visible=e.receipt and e.receipt.visible;e.receipt=nil\n"
            "            stats.requests=stats.requests+1;mod.status_written=false;return\n"
            "        end\n"
            + ls_gauntlet_play_anchor[len("        local data=cue[e.name]\n"):],
        )
    else:
        patch(
            '            local main=v.main_visible or(hud.editing("main"))',
            '            local main=mod.wb14.presentation.cb_main(v.main_visible,hud.editing("main"))',
        )
        patch(
            '        else\n            audio.maintain_bank()',
            '        elseif mod.wb14 and mod.wb14.weapon_host and mod.wb14.weapon_host.route_gauntlet_audio(name,s.boost_cancelled or s.boost_paid,frame)then\n            local now=os.clock();local rec=s.audio_record\n            rec.layers[#rec.layers+1]={event=spec.event,trigger=spec.trigger,name=name,hosted=true,frame=frame,time=now}\n            if #rec.layers==1 then\n                stats.last=rec;stats.by_route=stats.by_route or {};stats.by_route[rec.route]=rec\n                if s.cancelling then stats.cancellations=(stats.cancellations or 0)+1\n                else stats.starts=stats.starts+1;if rec.route=="neutral"then stats.native_neutral=stats.native_neutral+1 end;stats.routes[rec.route]=(stats.routes[rec.route]or 0)+1 end\n            end\n            return\n        else\n            audio.maintain_bank()',
        )
    patch("            fallback_draw();return","            return -- no primitive HUD during warmup")
    patch("    function hud.visible()\n","    function hud.visible()\n        if not mod.wb14.hud.surface_ready() then return false end\n")
    patch("local ok,err=pcall(d2d.register,init,render)", """local pending=true
        local ok,err=pcall(d2d.register,function() pending=true end,function()
            if not mod.wb14.hud.surface_ready() then return end
            if pending then init();pending=false end
            render()
        end)""")
    # Reward reserve only, even when migrating previously saved author options.
    a=src.index("    function boost.reward(points,extension)")
    b=src.index("    function rewards.clear()",a)
    src=src[:a]+"    function boost.reward(points) -- WB14 reserve only\n        return mod.wb14.rules.reward(boost.add,points)\n    end\n"+src[b:]
    a=src.index("        -- Match CB 1.1.4:" if ls else "        -- Wounds share one percentage",a)
    b=src.index("        local count=kind==",a)
    src=src[:a]+"        local added,extended=boost.reward(points)\n"+src[b:]
    if ls:
        # L0 controls damage even when legacy author settings are present.
        patch("boost_damage_multiplier=1.05,", "boost_damage_multiplier=mod.wb14.rules.demo.wp03.bonus,")
        patch("boost_damage={ready=false,multiplier=1.05,", "boost_damage={ready=false,multiplier=mod.DEV.boost_damage_multiplier,")
        patch("double_mv=20.0","double_mv=mod.wb14.rules.demo.wp03.double")
        patch("beta_damage=cfg.author_custom_effects==false or cfg.author_iai_instant_damage==false","beta_damage=true")
        a=src.index("    local instant_mv={blade=");b=src.index("    local function beta_iai",a)
        src=src[:a]+"    local instant_mv=mod.wb14.rules.demo.wp03.iai\n"+src[b:]
        patch("return mod.alive and cfg.enabled and cfg.author_custom_effects and not f.disabled\n            and options[kind]and cfg[options[kind]]","return false -- DEMO retains native finishers")
        patch("return mod.alive and mod.cfg.enabled and mod.cfg.author_custom_effects\n            and mod.cfg.author_release_burst and not q.disabled and not f.disabled","return false -- no additional release burst")
        patch("if mod.cfg.author_custom_effects==false or mod.cfg.author_musou_damage==false then return 1 end\n        return 1.15*1.30","return mod.wb14.rules.demo.wp03.bonus")
        patch("return ratio*1.495,1.495","return ratio,1")
        patch("finisher_mv={105,135,165,195,240}","finisher_mv=mod.wb14.rules.demo.wp03.finish")
        patch("rapid_mv=18,dash_mv=32","rapid_mv=mod.wb14.rules.demo.wp03.rapid,dash_mv=mod.wb14.rules.demo.wp03.dash")
        patch("release_mv=60,follow_mv=30,second_mv=60","release_mv=mod.wb14.rules.demo.wp03.flash,follow_mv=mod.wb14.rules.demo.wp03.follow_first,second_mv=mod.wb14.rules.demo.wp03.follow_second")
        patch("return(s.phase=='release'and P.release_mv or s.stage=='follow_second'and P.second_mv or P.follow_mv)/base*multiplier,multiplier",
              "return mod.wb14.rules.ls_contact(s.phase,s.stage,s.input_route)/base*multiplier,multiplier")
        patch("dividing_mv_normal=28,dividing_mv_strong=36","dividing_mv_normal=19,dividing_mv_strong=34")
        patch("local multiplier=s.phase=='release'and 1.5 or 2.0","local multiplier=mod.wb14.rules.demo.wp03.bonus")
        patch("local g=views[key];local omega=", "local g,demo=mod.wb14.presentation.view('wp03',key,views[key]);local omega=")
        patch("    function v.pulse(kind,session)","    function v.pulse(kind,session)\n        if mod.wb14.cfg.beta_camera~=false and kind=='musou' then return end")
        patch("        v.sheathe_handoff={hunter=s.hunter", "        if mod.wb14.cfg.beta_camera~=false then return end\n        v.sheathe_handoff={hunter=s.hunter")
        patch("        value,look=v.frame_musou(value,look,original_look)", """        value,look=v.frame_musou(value,look,original_look)
        if mod.wb14.cfg.beta_camera~=false and (v.ex or v.musou_anchor) then
            value,look=mod.wb14.presentation.keep_height(value,look,original.y)
        end""")
        patch("        value,look=v.shake(value,look)", "        if mod.wb14.cfg.beta_camera~=false and stats.musou_stage then v.pulses=nil else value,look=v.shake(value,look) end")
        patch("        settle(p,1,g and g[1]*close or 0,dt,omega)", """        local camera=mod.wb14.presentation
        local use_demo=demo or not key and (p.demo or p.exiting)
        if use_demo then
            if demo then
                local room=smooth((dist-2.7)/1.65)
                d=camera.distance(key,dist,g[3],room)
                angle=degrees+(g[4]-degrees)*room
                p.musou=true
            end
            camera.camera(p,g,dt,g and g[1] or 0,height,d,angle)
            p.value[2]=height
        else
            p.demo=nil;p.exiting=nil
            settle(p,1,g and g[1]*close or 0,dt,omega)""")
        patch("        settle(p,5,g and g[6]*close or 0,dt,omega)","        settle(p,5,g and g[6]*close or 0,dt,omega)\n        end")
        patch("local fade=key and 1 or 1-smooth((p.time-.45)/.25)","local fade=key and 1 or p.exiting and (p.blend<1 and 1 or 0) or 1-smooth((p.time-.45)/.25)")
        # A single obstruction weight on X. Preserve reference focus height on open terrain.
        patch("local y=math.max(-.50,math.min(.50,o[2]-height))*fade",
              "local y=use_demo and (o[2]-height)*fade*room*close or math.max(-.50,math.min(.50,o[2]-height))*fade")
        patch("stats.ex_distance=o[3];stats.ex_fov=zoom","stats.ex_distance=o[3];stats.ex_fov=zoom\n        if demo then camera.stats.last_key=key;camera.stats.distance=o[3];camera.stats.fov=zoom end")

        patch("转入二连疾走居合。","转入疾走居合。")
        patch("guide_musou='无双连斩'","guide_musou='无双连斩／疾走居合'")
        patch("check('author_release_burst');","")
        a=src.index("                    for _,key in ipairs({'author_iai_instant_damage'")
        b=src.index("                end)",a)
        src=src[:a]+"                    imgui.text('WB14 | DEMO x1.00')\n"+src[b:]
        for prefix,msg in [
            ("The master switch disables all author customizations","WB14 DEMO: no additional damage multipliers or release burst."),
            ("总开关统一停用作者自定义效果","WB14 使用 DEMO 动作值，关闭额外增伤和追加爆炸。")]:
            a=src.index("help_author='"+prefix);b=src.index("            help_hud=",a)
            src=src[:a]+"help_author='"+msg+"',\n"+src[b:]
        patch("Physical, elemental and fixed damage: +5%.","No additional damage multiplier.")
        patch("通用物理、属性与固定伤害增加 5%。","不额外强化物理、属性或固定伤害。")
        patch("Iai Spirit Slash: Instant deals x1.60 damage by default.","Iai Spirit Slash: Instant uses DEMO values.")
        patch("Disable the damage override under Author customizations to use beta damage.","No author damage override.")
        patch("默认伤害 ×1.60，可在作者自定义中切换为测试版伤害。","使用 DEMO 动作值。")
        patch("duration=duration,fraction=fraction,focus_rate=focus,requested_seconds=extension","duration=boost.duration(),requested_seconds=0")
        patch("        local reduced=cfg.author_custom_effects~=false and cfg.author_double_stamina~=false\n        local cost=reduced and mod.DEV.double_stamina or mod.DEV.double_stamina_beta",
              "        local cost=mod.wb14.rules.cost('wp03','double')")
        patch("v:get_field('_IsStaminaNoUse')and 0 or cost*(boost.finite(rate)and rate>=0 and rate or 1)",
              "mod.wb14.rules.required(cost,rate,v:get_field('_IsStaminaNoUse'))")
        patch("stamina:call('requestUseStaminaTrigger(System.Single)',p.cost+0.0)",
              "if not mod.wb14.rules.pay_trigger(p,stamina) then return end")
        patch("raw*ctx.multiplier*(ctx.musou or ctx.author or ctx.double or ctx.instant or ctx.radiance or ctx.dividing or 1)",
              "mod.wb14.rules.physical(raw,ctx.multiplier,ctx.musou or ctx.author or ctx.double or ctx.instant or ctx.radiance or ctx.dividing)")

        patch("stats.boost_damage.last={physical=raw,",
              "stats.boost_damage.last={move=ctx.musou_kind or ctx.author_kind or ctx.iai_kind or (ctx.double and 'double') or (ctx.radiance and 'radiance') or (ctx.dividing and 'dividing') or 'other',physical=raw,")
        patch("double_stamina=15.0,double_stamina_beta=50.0,","")
        patch("                    check('author_wound_refill')\n                    check('author_double_stamina')","                    imgui.text(string.format('WB14 | %.2f',mod.wb14.cfg.ls_double_cost))")
        for start,end,msg in [
            ("基础耐力消耗为 15 点","50 点。","基础耐力消耗由 WB14 设置，默认 40。"),
            ("Base cost is 15 stamina","with it off.","Base stamina cost is set in WB14 (default 40).")]:
            a=src.index(start);b=src.index(end,a)+len(end);src=src[:a]+msg+src[b:]
        patch("破坏伤口可回复储备与有效增幅时间，详见作者自定义说明。","破坏伤口只回复储备。")
        patch("Wound destruction restores reserves and active Boost time; see Author customizations.","Wound destruction restores reserves only.")
    else:
        patch("raw*ctx.multiplier*spec.mv/spec.base","mod.wb14.rules.physical(raw,ctx.multiplier,spec.mv,spec.base)")
        patch("raw*ctx.multiplier*r.mv/78","mod.wb14.rules.physical(raw,ctx.multiplier,r.mv,78)")
        patch('author_options={"custom_wound_refill",','author_options={')
        for start in ("伤口时间回复：","伤口时间回复为","Wound time recovery:","Wounds restore 100%"):
            a=src.index(start);b=src.index("\\n",src.index("\\n",a)+2)
            src=src[:a]+("Reserve only. No time extension." if start.startswith("W") else "只回复储备，不延长增幅。")+src[b:]
        for start in ("角力成功仍补满增幅时间。","Clash wins still refill Boost time."):
            a=src.index(start);b=src.index("\\n",a)+2
            src=src[:a]+src[b:]
        patch("集中提高储备与伤口时间回复","集中提高储备回复")
        patch("Focus increases reserve and wound time recovery","Focus increases reserve recovery")
    # L0 owns payment, reserve, expiry and refunds. Keep native action tokens,
    # cleanup, skill readers, FX receipts and checkpoint validation in each engine.
    def span(left, right, replacement, after=""):
        nonlocal src
        start=src.index(left,src.index(after) if after else 0)
        src=src[:start]+replacement+src[src.index(right,start):]
    patch('s.phase="inactive";s.remaining=0;s.tail_unit=nil;s.tail_elapsed=0;s.reason=reason',
          'mod.wb14.boost.policy.stop(s,reason)')
    span('        amount=amount*mod.skills.rate("focus")','        if kind then stats.boost',
         '        local added=mod.wb14.boost.policy.credit(s,amount,mod.skills.rate("focus"))\n')
    span('        if s.phase=="active"then','    function boost.unit_changed',
         ('        if s.phase=="active" and mod.radiance and mod.radiance.timer_frozen()then return end\n'
          '        local retain=s.phase=="ending" and mod.musou and mod.musou.boost_retained()\n' if ls else '        local retain=false\n')+
         '        mod.wb14.boost.policy.advance(boost,seconds,unit,finite,retain)\n    end\n','    function boost.advance(')
    inactive='mod.wb14.active_plugin~=mod.wb14.weapons['+str(3 if ls else 9)+']'
    patch('    function boost.add(amount,kind)', '    function boost.add(amount,kind)\n        if '+inactive+' or mod.wb14.boost.paused or mod.wb14.boost.in_tent then return 0 end')
    patch('    function boost.pay(ticket,route)', '    function boost.pay(ticket,route)\n        if '+inactive+' then return false end')
    patch('    function boost.advance(seconds,unit,finite)',
          '    function boost.advance(seconds,unit,finite)\n        if mod.wb14.active_plugin~=mod.wb14.weapons['+str(3 if ls else 9)+'] or mod.wb14.boost.paused then return end')
    span("        -- Return the unused fraction" if ls else "        -- Convert unused time",
         "        boost.stop(", "        ticket.boost_cancelled=s.serial\n", "    function boost.deactivate(ticket)")
    src="".join(line for line in src.splitlines(True) if not line.strip().startswith(("stats.boost.refunded=", "stats.boost.last_cancellation=")))
    patch("local cancelling=boost.can_start()", "local cancelling=false")
    span('        if(route=="neutral"or route=="guard"',
         '        ticket.boost_paid=s.serial;', """        local s=boost.state
        if not cfg.enabled or boost.paused or mod.wb14.boost.paused or mod.wb14.boost.in_tent then return false end
        if ticket.boost_serial and ticket.boost_serial~=s.serial then return false end
        local manual=route=="neutral" or route=="guard" or route=="clash" or route=="action" or route=="discharge"
        if s.phase~="inactive" and not manual then
            if not boost.can_start() then return false end
            ticket.boost_paid=s.serial;ticket.boost_reused=s.serial
            return true
        end
        if not boost.available()then boost.notice_empty();return false end
        if not mod.wb14.boost.policy.pay(s,mod.skills.rate("prolonger",mod.cache.hunter,true),"activation",manual) then return false end
        s.route=route
""","    function boost.pay(ticket,route)")
    src=src.replace("        if again then stats.boost.reactivations=stats.boost.reactivations+1 end\n", "")
    patch('boost.stop("entered tent");boost.state.reserve=mod.DEV.boost_capacity',
          'boost.paused=true -- preserve paid time and reserve while in camp')
    patch('boost.session=session;boost.quest=quest;boost.initialized=true',
          """if boost.wb14_reserve~=nil then
            mod.wb14.boost.policy.stop(s,"weapon_change")
            s.reserve=boost.wb14_reserve;boost.wb14_reserve=nil;boost.dirty=true
        end
        boost.session=session;boost.quest=quest;boost.initialized=true""")
    if ls:
        patch("'boost_status','boost_stun','boost_wounds','boost_parts','boost_exhaust',", "'boost_status',")
        patch("cancelling=boost.can_start(),boost_serial=", "cancelling=false,boost_serial=")
        patch("if boost.state.phase~='inactive'or not g.combat_source(s)", "if boost.state.phase=='ending'or not g.combat_source(s)")
        patch("b.state.phase=='inactive' and g.combat_source(s)", "b.state.phase~='ending' and g.combat_source(s)")
        patch("        if not g.neutral(s)then\n            -- Emit the standard ignition",
              """        if boost.can_start() then
            if intent and not mod.same(intent.from,s.object) then return false end
            return boost.pay({boost_serial=boost.state.serial,stowed=s.category==0},"neutral")
        end
        if not g.neutral(s)then
            -- Emit the standard ignition""")
        patch("增幅发动、主动解除与资源回复","增幅发动、重开与资源回复")
        patch("Boost activation, cancellation and recovery","Boost activation, restart and recovery")
        patch("再次按下会停步解除。","再次按下消耗下一格。")
        patch("主动解除必须回到自由态重新按键。","长按不会连续重开。")
        patch("Press Boost again to stop and deactivate it.","Press Boost again to spend another stock.")
        patch("if sheathe and b.state.phase~='inactive' then return 'sheathe_cancel' end","")
        patch("if b.state.phase=='inactive' and not b.available() then return 'charges' end","if not b.available() then return 'charges' end")
        patch("主动关闭按本轮剩余时间比例返还一格储备，返还不叠加技能集中。","再次发动消耗一格，舍弃剩余时间。储备不足时保留当前增幅。")
        patch("Cancelling returns the unused fraction of one charge; Focus does not scale refunds.", "Restart spends another stock and discards remaining time. Insufficient reserve leaves Boost unchanged.")
        patch('boost_stun_rate=1.2,boost_wound_rate=1.2,boost_parts_rate=1.2','boost_stun_rate=1,boost_wound_rate=1,boost_parts_rate=1')
        patch('boost_exhaust_points=4,','boost_exhaust_points=0,')
    else:
        patch("do boost.current_state=state end","state.action_object=action;boost.current_state=state")
        patch("reload.session=nil -- One opportunity", """if reload.last and mod.same(reload.last.action,s.action) then
            reload.last.turn={hunter=s.hunter,action=s.action,handling=s.handling,index=s.index}
        end
        reload.session=nil -- One opportunity""")
        patch("    function step.sample(state,input)", """    mod.focus_direction=step.direction
    function mod.focus_session(t)
        if not t or t.category~=2 then return end
        if t.index==37 then
            local s=mod.follow.session
            if s and s.phase=="holding" and (s.requests or 0)==0 then return s end
            return
        elseif t.index==11 then
            local s=mod.sword.session
            if s and not s.committed and mod.same(s.action,t.action_object) and mod.boost.can_start() then
                local phase=s.action:get_field("_Phase")
                if phase==mod.api.sword_charge_loop or phase==mod.api.sword_charge_start then return s end
            end
            return
        end
        local fr=mod.full_release
        local s=fr.session
        local prep=t.bank==20 and (t.motion==624 or t.motion==625 or t.motion==519)
        if s and s.index==t.index then
            if prep and not s.attack_started then return s end
            if t.bank==fr.bank and fr.is_attack(t.motion)
                and fr.attack_frame(t.motion,t.frame)<fr.timing.reload_end then return s end
            return
        end
        local r=mod.reload
        s=r.session or (r.last and r.last.turn)
        if not s or s.index~=t.index or (s.held and s.held<=0) then return end
        if t.bank==20 and ((t.motion==624 or t.motion==625)
            or ((t.motion==519 or t.motion==521) and t.frame<mod.DEV.saed_reload_last_frame)) then return s end
        if r.last then r.last.turn=nil end
    end
    function mod.focus_sample(state,input)
        local s=mod.focus_session(state)
        if s then return mod.wb14.weapon_host.focus_turn(mod,s,state,input) end
    end
    function step.sample(state,input)""")
        patch("        if not mod.ed2_step.disabled then", """        if shared_input and not mod.focus_error then
            local ok,err=pcall(mod.focus_sample,boost.current_state,shared_input)
            if not ok then mod.focus_error=true;mod.fail("CB focus steering",err) end
        end
        if not mod.ed2_step.disabled then""")
        patch("        if not stats.techniques.ready or not mod.full_release.neutral_ready or boost.neutral or sword.spin", """        if boost.can_start() then
            if boost.neutral or not mod.same(h,mod.cache.hunter) or not mod.same(w,h:call("get_WeaponHandling")) then return false end
            return boost.pay({boost_serial=boost.state.serial,stowed=boost.current_state.category==0},"neutral")
        end
        if not stats.techniques.ready or not mod.full_release.neutral_ready or boost.neutral or sword.spin""")
        gate='or boost.state.phase~="inactive"or boost.neutral or sword.spin'
        assert src.count(gate)==4
        src=src.replace(gate,'or boost.state.phase=="ending"or boost.neutral or sword.spin')
        patch("local cancel_attempt=boost.can_start()and neutral_eligible and not held","local cancel_attempt=false")
        patch("not fresh_driver)then boost.begin_discharge", 'not fresh_driver and boost.state.phase=="inactive")then boost.begin_discharge')
        patch("开关增幅。","开启增幅或消耗下一管。")
        patch("手动解除时停步。","")
        patch("主动关闭按剩余时间比例返还储备。","重开舍弃剩余时间，储备不足时保留当前增幅。")
        patch("手柄原地开关","手柄原地发动")
        patch("to toggle Boost","to activate or restart Boost")
        patch("Manual cancellation stops movement.","")
        patch("Manual cancellation refunds reserve in proportion to time left.","Restart spends another stock and discards remaining time.")
        patch("click both sticks to toggle","click both sticks to activate or restart")
        src=src.replace("Boost's 1.10 is already applied.", "no global attack bonus.")
        patch('"boost_status","boost_stun","boost_wounds","boost_parts",\n                    "boost_exhaust","boost_prolonger"', '"boost_status","boost_prolonger"')
        patch("增幅伤害：超解＋10%，其它攻击＋5%。","增幅与超解均无通用增伤。")
        patch("Boost damage: SAED +10%; other attacks +5%.","Boost and SAED have no global damage bonus.")
        patch("额外瓶爆至少需要消耗3瓶。","每耗一瓶追加一次瓶爆。")
        patch("Extra bursts require at least 3 phials spent.","Each spent phial grants an extra burst.")
        patch("本次至少耗3瓶才获得回能：耗瓶时长乘强化持续倍率，没有基础时长。","耗瓶 2/3/4/5 时回能持续 10/20/40/60 秒，受强化持续影响。")
        patch("不足3瓶不新增或刷新回能","不足2瓶不新增或刷新回能")
        patch("Spend at least 3 phials for Regen: phial time times Power Prolonger, with no base duration.", "Spending 2/3/4/5 phials grants 10/20/40/60s of Regen, scaled by Power Prolonger.")
        patch("Fewer than 3 cannot grant", "Fewer than 2 cannot grant")
        span('effects_help="默认全部开启', '强化持续在增幅发动', 'effects_help="')
        span('effects_help="Enabled by default', 'Power Prolonger snapshots', 'effects_help="')
        for field in ('stun','wound','parts'):
            patch('boost_'+field+'_rate = 1.20,','boost_'+field+'_rate = 1,')
        patch('boost_exhaust_points = 4.0,','boost_exhaust_points = 0,')
        patch('boost_damage_multiplier = 1.05,','boost_damage_multiplier = mod.wb14.rules.demo.wp09.bonus,')
        patch('boost_saed_damage_multiplier = 1.10,','boost_saed_damage_multiplier = mod.wb14.rules.demo.wp09.saed,')
        patch('sword_spin_overcharged_multiplier = 1.25,','sword_spin_overcharged_multiplier = 1,')
        patch('id=70,mv=135,base=78','id=70,mv=mod.wb14.rules.demo.wp09.blast,base=78')
        patch('sword_regen_min_phials = 3.0','sword_regen_min_phials = 2.0')
        patch('r.energy_base_duration_seconds=r.spent>=DEV.sword_regen_min_phials and r.bonus_seconds or 0',
              'r.energy_base_duration_seconds=mod.wb14.rules.demo.wp09.regen[mod.wb14.rules.phials(r.spent)] or 0')
        span('            local ratio=spec.mv/spec.base','            local r=ctx.sword_record',
             """            local ratio=mod.wb14.rules.cb_sword(spec,ctx.sword_record)
            copy:set_field("_Attack",raw*rate*ratio)
            copy:set_field("_FixAttack",fixed*rate)
""", '    function dev.damage(ctx,copy,raw,fixed,element,rate)')
    return src



def port_long_sword(z: zipfile.ZipFile) -> dict:
    prefix_root = "LongSwordBoost/"
    hud_dir = ASSETS_DIR / "hud" / "WB14_HUD"
    wp03_dir = ASSETS_DIR / "wp03"
    clean_dir_files(hud_dir)
    if __package__: from .pursuit_bank import export_bank
    else: from pursuit_bank import export_bank
    ex026 = export_bank()
    clean_dir_files(wp03_dir)

    hud_count = 0
    wp03_count = 0
    ls_lua_raw = None

    for name in sorted(z.namelist()):
        if name.endswith("/") or not name.startswith(prefix_root):
            continue
        rel = name[len(prefix_root):]
        if rel == "modinfo.ini":
            continue
        blob = z.read(name)
        if rel == "reframework/autorun/mhwilds_long_sword_boost.lua":
            ls_lua_raw = blob.decode("utf-8")
        elif rel.startswith("reframework/images/ls_boost_hud_v1/"):
            sub = rel[len("reframework/images/ls_boost_hud_v1/"):]
            write_blob(hud_dir / sub, blob)
            hud_count += 1
        elif (
            rel.startswith("natives/stm/ls_boost/")
            or rel in ('natives/stm/sound/wwise/ls_gauntlet_v1.sbnk.1.x64', 'natives/stm/sound/wwise/ls_iai_layers_v4.sbnk.1.x64')
            or rel.startswith("reframework/images/ls_radiance_slash_v2/")
            or rel.startswith("reframework/images/ls_radiance_flash_v110b/")
            or rel.startswith("reframework/fonts/")
        ):
            write_blob(wp03_dir / rel, blob)
            wp03_count += 1

    assert hud_count == 652, f"Expected 652 LS HUD sprites, got {hud_count}"
    for rel, data in ex026.items():
        target=wp03_dir / rel
        target.parent.mkdir(parents=True,exist_ok=True)
        target.write_bytes(data)
        wp03_count+=1
    assert ls_lua_raw is not None, "Missing mhwilds_long_sword_boost.lua in LS zip"

    # Normalize CRLF to LF for deterministic matching and output
    ls = ls_lua_raw.replace("\r\n", "\n")

    ls = replace_once(
        ls,
        'boost_x=.5,boost_y=.84,boost_scale=1,boost_status=true,boost_stun=true,boost_wounds=true,',
        'boost_x=.5,boost_y=.875,boost_scale=0.85,boost_status=true,boost_stun=true,boost_wounds=true,',
        "LS default boost_scale=0.85 boost_y=0.875",
    )
    ls = replace_once(
        ls,
        'local PREFIX="ls_boost_hud_v1/"',
        'local PREFIX="WB14_HUD/"',
        "LS shared HUD prefix",
    )
    ls = replace_once(
        ls,
        "    re.on_draw_ui(function()\n        if cancelled or _G.LongSwordBoost~=mod or not mod.alive then return end\n        if mod.draw_menu then mod.draw_menu()end\n    end)",
        "    if not _G.WB14_HOST then\n        re.on_draw_ui(function()\n            if cancelled or _G.LongSwordBoost~=mod or not mod.alive then return end\n            if mod.draw_menu then mod.draw_menu()end\n        end)\n    end",
        "LS host re.on_draw_ui guard",
    )
    ls = replace_once(
        ls,
        "    log.info('[Long Sword Boost] '..mod.VERSION..' waiting for stable local player')\n    status()\nend",
        """    if _G.WB14_HOST then
        boot.phase='initializing';boot.attempts=boot.attempts+1;boot.started_at=os.clock()
        local started,err=pcall(initialize_runtime)
        if not started then
            local cleanup=mod.shutdown
            if cleanup~=stop then pcall(cleanup)end
            mod.alive=false;boot.phase='failed';boot.error=tostring(err)
            mod.stats=mod.stats or{};mod.stats.startup=boot;mod.stats.ready=false
            mod.stats.errors=(mod.stats.errors or 0)+1
            log.error('[Long Sword Boost] hosted initialization failed: '..tostring(err))
        else
            boot.phase=mod.stats.ready and'ready'or'failed'
            boot.finished_at=os.clock();boot.last_wait_error=nil
        end
        status()
        return
    end
    log.info('[Long Sword Boost] '..mod.VERSION..' waiting for stable local player')
    status()
end""",
        "LS hosted immediate init inside WB14 bootstrap",
    )
    ls = replace_once(
        ls,
        """            if s.rate_deadline and e.clock<=s.rate_deadline and s.entry_speed==1
                and boost.finite(current)and current>1.0001 and current<=1.401 then
                entry_rate(s,current);s.rate_deadline=nil
            end""",
        """            if boost.finite(current)and current>1.05 and current<=1.45 then
                e.observed_qs_rate={hunter=s.hunter,rate=current}
            end
            if s.rate_deadline and e.clock<=s.rate_deadline and s.entry_speed==1
                and boost.finite(current)and current>1.0001 and current<=1.401 then
                entry_rate(s,current);s.rate_deadline=nil
            end""",
        "LS sheathe_motion cache observed native Quick Sheathe rate",
    )
    ls = replace_once(
        ls,
        """        if profile then s.entry_bank=profile.bank;s.entry_id=profile.motion;s.entry_end=profile.end_frame;s.timing_model=profile.timing;s.flash_frame=profile.flash_frame end
        s.entry_offset=start;s.rate_deadline=e.clock+.15
        entry_rate(s,s.entry_speed)""",
        """        if profile then s.entry_bank=profile.bank;s.entry_id=profile.motion;s.entry_end=profile.end_frame;s.timing_model=profile.timing;s.flash_frame=profile.flash_frame end
        s.entry_offset=start;s.rate_deadline=e.clock+.15
        if not boost.finite(s.entry_speed)or s.entry_speed<=1.0001 then
            local qr=c.qs_rate
            if not (boost.finite(qr)and qr>1.0001 and qr<=2.5)and mod.double_slash and mod.double_slash.quick_sheathe_rate then
                local okQ,val=pcall(mod.double_slash.quick_sheathe_rate,c.hunter)
                if okQ then qr=val end
            end
            if boost.finite(qr)and qr>1.0001 and qr<=2.5 then
                s.entry_speed=qr;s.rate_deadline=nil
            end
        end
        entry_rate(s,s.entry_speed)""",
        "LS sheathe_motion use Quick Sheathe fallback when entry_speed is 1.0",
    )
    ls = replace_once(
        ls,
        "                if (late or math.abs(speed-s.entry_speed)<.00001)and math.abs(speed-1)>.00001 then\n                    if late then stats.late_hold_resets=(stats.late_hold_resets or 0)+1 end",
        "                if (late or math.abs(speed-s.entry_speed)<.00001)and math.abs(speed-1)>.00001 then\n                    if late then e.observed_qs_rate={hunter=s.hunter,rate=speed};stats.late_hold_resets=(stats.late_hold_resets or 0)+1 end",
        "LS sheathe_motion cache late native Quick Sheathe tier",
    )
    ls = replace_once(
        ls,
        """    -- Snapshot the native multipliers at the relevant action boundaries only.
    local function read_skill(h,method)return h:call('get_HunterSkill'):call(method)end
    local function skill_rate(h,method)
        local ok,x=pcall(read_skill,h,method)
        if ok and type(x)=='number'and x>=1 and x<=4 then return x end
        return 1.0
    end""",
        """    -- Snapshot the native multipliers at the relevant action boundaries only.
    local function read_skill(h,method)return h:call('get_HunterSkill'):call(method)end
    local function skill_rate(h,method)
        local ok,x=pcall(read_skill,h,method)
        if ok and type(x)=='number'and x>=1 and x<=4 then return x end
        return 1.0
    end
    local qs_scan_done,qs_methods,qs_skill_enum_id=false,{},nil
    local QS_TIER_RATES={[0]=1.0,[1]=1.1,[2]=1.2,[3]=1.4}
    local function discover_qs_api()
        if qs_scan_done then return end;qs_scan_done=true
        if sdk and sdk.find_type_definition then
            local okT,td=pcall(sdk.find_type_definition,'app.cHunterSkill')
            if okT and td and td.get_methods then
                local okM,ms=pcall(function()return td:get_methods()end)
                if okM and ms then
                    for _,m in ipairs(ms)do
                        local mn=m.get_name and m:get_name()or nil
                        if type(mn)=='string'and(mn:match('WpOff')or mn:match('Iai')or mn:match('QuickSheath')or mn:match('Sheath.*Speed'))and mn:match('Rate')then
                            local np=m.get_num_params and m:get_num_params()or 0
                            if np==0 or np==1 then qs_methods[#qs_methods+1]={name=mn,np=np}end
                        end
                    end
                end
            end
            for _,en in ipairs({'app.HunterDef.Skill','app.HunterDef.SKILL_ID','app.SkillDef.ID'})do
                if qs_skill_enum_id~=nil then break end
                local okE,etd=pcall(sdk.find_type_definition,en)
                if okE and etd and etd.get_fields then
                    local okF,fs=pcall(function()return etd:get_fields()end)
                    if okF and fs then
                        for _,f in ipairs(fs)do
                            local fn=f.get_name and f:get_name()or ''
                            local up=type(fn)=='string'and fn:upper()or ''
                            if up:find('WP_OFF')or up:find('QUICK_SHEATH')or up:find('NOUTO')then
                                local okV,val=pcall(function()return f:get_data(nil)end)
                                if okV and type(val)=='number'then qs_skill_enum_id=val;break end
                            end
                        end
                    end
                end
            end
        end
    end
    function d.quick_sheathe_rate(h)
        discover_qs_api()
        local dbg={source='default',rate=1.0,enum_id=qs_skill_enum_id}
        local okS,sk=pcall(function()return h and h:call('get_HunterSkill')end)
        local skill=(okS and sk)or nil
        if skill then
            local candidates={
                {name='getSkillWpOffIaiMotionSpeedRate',np=0},
                {name='getSkillWpOffMotionSpeedRate',np=0},
            }
            local seen_c={getSkillWpOffIaiMotionSpeedRate=true,getSkillWpOffMotionSpeedRate=true}
            for _,cm in ipairs(qs_methods)do
                if not seen_c[cm.name]then seen_c[cm.name]=true;candidates[#candidates+1]=cm end
            end
            for _,cm in ipairs(candidates)do
                local okV,val=pcall(function()
                    return cm.np==1 and skill:call(cm.name,3)or skill:call(cm.name)
                end)
                if cm.name=='getSkillWpOffIaiMotionSpeedRate'then dbg.raw_iai=okV and val or tostring(val)end
                if cm.name=='getSkillWpOffMotionSpeedRate'then dbg.raw_wpoff=okV and val or tostring(val)end
                if okV and type(val)=='number'and boost.finite(val)and val>1.0001 and val<=2.5 then
                    dbg.rate=val;dbg.source=cm.name..'('..cm.np..')'
                    stats.qs_debug=dbg;return val
                end
            end
            if qs_skill_enum_id~=nil then
                for _,gm in ipairs({'getSkillLv','getSkillLevel'})do
                    local okL,lv=pcall(function()return skill:call(gm,qs_skill_enum_id)end)
                    if okL and type(lv)=='number'and lv>=1 and lv<=3 then
                        local tr=QS_TIER_RATES[lv]or 1.0
                        dbg.rate=tr;dbg.skill_lv=lv;dbg.source=gm
                        stats.qs_debug=dbg;return tr
                    end
                end
            end
        end
        if e.observed_qs_rate and mod.same(e.observed_qs_rate.hunter,h)and boost.finite(e.observed_qs_rate.rate)and e.observed_qs_rate.rate>1.0001 then
            dbg.rate=e.observed_qs_rate.rate;dbg.source='observed_native_sheathe'
            stats.qs_debug=dbg;return e.observed_qs_rate.rate
        end
        stats.qs_debug=dbg
        return 1.0
    end""",
        "LS double_slash add quick_sheathe_rate waterfall",
    )
    ls = replace_once(
        ls,
        """        s.swing_rate=skill_rate(s.hunter,'getSkillWpOffIaiMotionSpeedRate')
        stats.swing_rate=s.swing_rate""",
        """        s.swing_rate=d.quick_sheathe_rate(s.hunter)
        stats.swing_rate=s.swing_rate""",
        "LS double_slash.replace use d.quick_sheathe_rate",
    )
    ls = replace_once(
        ls,
        "        e.commit={hunter=s.hunter,object=s.action,expires=e.clock+.5,source='double',profile=s.forward and d.step_profile or d.profile}",
        "        e.commit={hunter=s.hunter,object=s.action,expires=e.clock+.5,source='double',profile=s.forward and d.step_profile or d.profile,qs_rate=s.swing_rate}",
        "LS double_slash.resheathe propagate qs_rate to sheathe_motion",
    )
    ls = replace_once(
        ls,
        "entry_buffer=.45,entry_chord_seconds=.10,sustain_grace=.36,sheath_input_buffer=.25,",
        "entry_buffer=.65,entry_chord_seconds=.14,sustain_grace=.40,sheath_input_buffer=.35,",
        "LS musou widen sustain_grace (0.40s) and entry pre-input",
    )
    ls = replace_once(
        ls,
        "initialize_bootstrap(mod,initialize_runtime)",
        "initialize_bootstrap(mod,initialize_runtime)\n" + "\nreturn mod",
        "LS wb14_sync + return mod",
    )

    ENGINES_DIR.mkdir(parents=True, exist_ok=True)
    out_lua = ENGINES_DIR / "wp03_engine.lua"
    out_lua.write_text(integrate_engine(ls,"wp03"), encoding="utf-8")
    return {
        "hud_shared": hud_count,
        "wp03_assets": wp03_count,
        "engine_bytes": out_lua.stat().st_size,
    }


def port_charge_blade(z: zipfile.ZipFile) -> dict:
    prefix_root = "ChargeBladeBoost/"
    hud_dir = ASSETS_DIR / "hud" / "WB14_HUD"
    hud_cb_dir = ASSETS_DIR / "hud_cb" / "WB14_HUD_CB"
    wp09_dir = ASSETS_DIR / "wp09"
    clean_dir_files(hud_cb_dir)
    clean_dir_files(wp09_dir)

    cb_shared_verified = 0
    cb_unique_count = 0
    wp09_count = 0
    cb_lua_raw = None

    for name in sorted(z.namelist()):
        if name.endswith("/") or not name.startswith(prefix_root):
            continue
        rel = name[len(prefix_root):]
        if rel == "modinfo.ini":
            continue
        blob = z.read(name)
        if rel == "reframework/autorun/mhwilds_charge_blade_boost.lua":
            cb_lua_raw = blob.decode("utf-8")
        elif rel.startswith("reframework/images/cb_boost_hud_v02815/"):
            sub = rel[len("reframework/images/cb_boost_hud_v02815/"):]
            shared_match = hud_dir / sub
            if shared_match.is_file():
                assert shared_match.read_bytes() == blob, f"CB HUD sprite diverges from LS shared sprite: {sub}"
                cb_shared_verified += 1
            else:
                write_blob(hud_cb_dir / sub, blob)
                cb_unique_count += 1
        elif (
            rel.startswith("natives/stm/cb_boost/")
            or rel in ('natives/stm/sound/wwise/cb_gauntlet_dev02.sbnk.1.x64', 'natives/stm/sound/wwise/cb_sword_dev01.sbnk.1.x64', 'natives/stm/sound/wwise/cb_fr_dev06.sbnk.1.x64')
            or rel.startswith("reframework/fonts/")
        ):
            write_blob(wp09_dir / rel, blob)
            wp09_count += 1

    assert cb_shared_verified == 652, f"Expected 652 matching shared HUD sprites in CB, got {cb_shared_verified}"
    assert cb_unique_count == 143, f"Expected 143 CB-only HUD sprites, got {cb_unique_count}"
    assert cb_lua_raw is not None, "Missing mhwilds_charge_blade_boost.lua in CB zip"

    cb = cb_lua_raw.replace("\r\n", "\n")

    cb = replace_once(
        cb,
        "        boost_x=0.5, boost_y=0.84, boost_scale=1.0,",
        "        boost_x=0.5, boost_y=0.875, boost_scale=0.85,",
        "CB default boost_scale=0.85 boost_y=0.875",
    )
    cb = replace_once(
        cb,
        '    local PREFIX="cb_boost_hud_v02815/"',
        '    local PREFIX="WB14_HUD/"\n    local CB_PREFIX="WB14_HUD_CB/"',
        "CB shared + CB HUD prefix",
    )
    cb = replace_once(
        cb,
        '                st.last_resource=PREFIX..name..".png"',
        '                local dir=(name:sub(1,7)=="energy_" or name:sub(1,14)=="fx_energy_exit") and CB_PREFIX or PREFIX\n                st.last_resource=dir..name..".png"',
        "CB split HUD sprite lookup",
    )
    cb = replace_once(
        cb,
        "    re.on_draw_ui(function()\n        if not mod.alive then return end",
        "    function mod.draw_menu()\n        if not mod.alive then return end",
        "CB expose mod.draw_menu step 1",
    )
    cb = replace_once(
        cb,
        "        if not key_visible then mod.hotkey.cancel()end\n        if font then imgui.pop_font() end\n    end)\nend",
        "        if not key_visible then mod.hotkey.cancel()end\n        if font then imgui.pop_font() end\n    end\n    if not _G.WB14_HOST then re.on_draw_ui(mod.draw_menu) end\nend",
        "CB expose mod.draw_menu step 2",
    )
    cb = replace_once(
        cb,
        '    log.info("[Charge Blade Boost] "..mod.VERSION..(stats.ready and " ready" or " disabled: incompatible API"))\n\nend\n\n    end)()\n    initialize(mod)\nend\n',
        '    log.info("[Charge Blade Boost] "..mod.VERSION..(stats.ready and " ready" or " disabled: incompatible API"))\n\nend\n\n    end)()\n    initialize(mod)\nend\n' + "\nreturn mod\n",
        "CB wb14_sync + return mod",
    )

    ENGINES_DIR.mkdir(parents=True, exist_ok=True)
    out_lua = ENGINES_DIR / "wp09_engine.lua"
    out_lua.write_text(integrate_engine(cb,"wp09"), encoding="utf-8")
    return {
        "cb_shared_verified": cb_shared_verified,
        "cb_unique_hud": cb_unique_count,
        "wp09_assets": wp09_count,
        "engine_bytes": out_lua.stat().st_size,
    }


def main() -> None:
    assert LS_ZIP.is_file(), f"Missing trimmed LS zip: {LS_ZIP}"
    assert CB_ZIP.is_file(), f"Missing trimmed CB zip: {CB_ZIP}"
    with zipfile.ZipFile(LS_ZIP, "r") as zls:
        ls_info = port_long_sword(zls)
    with zipfile.ZipFile(CB_ZIP, "r") as zcb:
        cb_info = port_charge_blade(zcb)
    report = {"ls": ls_info, "cb": cb_info}
    print(json.dumps(report, indent=2))


if __name__ == "__main__":
    main()
