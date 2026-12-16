from pathlib import Path
import sys,zipfile
sys.path.insert(0,str(Path.cwd()))
from test_wb14 import MOCK_HEADER,HOSTED_ENGINE_STUB,TESTS,_run_lua,LuaRuntime
with zipfile.ZipFile('dist/WB14-AllWeapons-Fluffy.zip') as z:
 src=z.read('reframework/autorun/wb14_all_weapons_boost.lua').decode()
for mode in ('none','native','model','arm','hud','combined','late','timeout','custom','partial','fresh'):
 chunk='\n'.join([MOCK_HEADER,HOSTED_ENGINE_STUB,'local mode="'+mode+'"',"""
if mode=="fresh" then savedFiles["wb14_all_config.json"]=nil end
if mode=="timeout" then savedFiles["wb14_all_config.json"]={ls_double_cost=50} end
if mode=="custom" then savedFiles["wb14_all_config.json"]={ls_double_cost=37} end
if mode=="arm" then savedFiles["wb14_all_config.json"]={boost_audio=true,audio_hud=false} end
if mode=="hud" then savedFiles["wb14_all_config.json"]={boost_audio=true,audio_arm=false} end
if mode=="combined" then savedFiles["wb14_all_config.json"]={enabled=true,boost_audio=false,audio_trial_once=true} end
local api=d2d
if mode=="late" then d2d=nil end
""","local mod=(function()\n"+src+"\nend)()",TESTS.split("-- 1. Bootstrap")[0],"""
tick(16,.12)
assert(mod.cfg.ls_double_cost==(mode=="custom" and 37 or 40))
if mode=="timeout" then
    assert(savedFiles[mod.CONFIG_FILE].ls_cost_v2)
    mod.cfg.ls_double_cost=50;mod.save_config();mod.load_config()
    assert(mod.cfg.ls_double_cost==50)
end
local all=mode=='combined'
local native=mode=='native' or mode=='late' or all
local model=mode=='model' or all
local arm=mode=='arm' or mode=='fresh' or all
local hud=mode=='hud' or mode=='fresh' or all
nativeMockEnabled=true
mod.cfg.boost_hud=native or mode=='timeout' or mode=='partial';mod.cfg.gauntlet_model=model
if all or mode=="fresh" then assert(mod.cfg.boost_audio) else mod.cfg.boost_audio=true end
local a=mod.boost_audio
if mode=="arm" or mode=="hud" or mode=="fresh" then
    assert(a.request.gauntlet==arm and a.request.hud==hud)
end
if all then
    assert(a.request.gauntlet and a.request.hud and not savedFiles[mod.CONFIG_FILE].audio_trial_once)
else
    a.request.gauntlet=arm;a.request.hud=hud
end
tick(10,.06)
assert(not mod.native_hud.instance and not mod.hud.visible() and d2dImages==0)
if mode=='late' then d2d=api;tick(2,.06) end
d2dInitCb();d2dPaintCb();tick(2,.06)
assert(not mod.native_hud.instance)
if mode=='timeout' or mode=='partial' then
    local timer=nativeHudPanels.timer
    if mode=='partial' then nativeHudPanels.timer=nil else nativeMockFailInstantiate=true end
    d2dPaintCb();tick(4,.06)
    if mode=="partial" then assert(not nativeHudState.visible and not mod.native_hud.is_drawing()) end
    assert(mod.native_hud.reserves_main() and not mod.hud.visible())
    for n=1,64 do d2dPaintCb() end
    assert(d2dCalls==0 and d2dImages==0)
    tick(38,.06)
    nativeMockFailInstantiate=false
    nativeMockShortOnly=mode=="timeout"
    assert(not mod.hud.visible() and not mod.native_hud.is_drawing())
    nativeHudPanels.timer=timer
    tick(135,.06)
    if mode=="timeout" then assert(mod.native_hud.stats.factory=="instantiate") end
    assert(d2dImages==0 and d2dCalls==0 and mod.native_hud.is_drawing())
    native=true
else
    d2dPaintCb();tick(38,.06)
end
assert(mod.native_hud.is_drawing()==native,mode..' native')
assert(a.is_ready('gauntlet')==arm and a.is_ready('hud')==hud,mode..' audio')
mod.boost.state.reserve=200
assert(mod.boost.activate('isolation'))
tick(8,.05)
assert((mod.gauntlet_model.visible==true)==model,mode..' model')
if hud then
    local stops=soundMock.stops
    assert(a.trigger("hud_stock") and a.trigger("hud_warn"))
    assert(soundMock.stops==stops)
end
if arm then
    local n=a.stats.move_plays or 0
    assert(mod.active_plugin.trigger_spiral());tick(3,.016)
    assert(a.stats.move_plays==n+1)
    assert(mod.active_plugin.trigger_kinsect_slash());tick(3,.016)
    assert(a.stats.move_plays==n+2)
    mod.motion_player.stop("test",false)
    assert(a.trigger_hosted("on_arm",402,10))
    local before=a.stats.plays
    assert(a.trigger_hosted("on_arm",402,11) and before==a.stats.plays)
end
assert(#soundMock.loaded==1+(arm and 1 or 0)+(hud and 1 or 0))
d2dInitCb();tick(2,.05)
assert(not mod.native_hud.instance and not mod.hud.visible())
local cam=mod.presentation
for _,dist in ipairs({3.6,4.349,4.35,4.351,5,6.5}) do
    for _,key in ipairs({"contact","snap","cuts","settle","launch","chase"}) do
        local goal=cam.distance(key,dist,cam.view("wp03",key)[3],1)
        assert(goal<=dist and goal>=dist-1.10001)
    end
    assert(cam.distance("cross",dist,10,1)<=dist+1.25)
end
assert(cam.distance("contact",3.6,6,1)==3.6)
if all then
    for _,wp in ipairs({3,9,3,9}) do
        wpType=wp;tick(5,.05)
        assert(mod.active_plugin.wp_type==wp)
        assert(not cam.cb_main(true,false)) -- D2D reset
        d2dInitCb();d2dPaintCb();d2dPaintCb();tick(4,.05)
        assert(not cam.cb_main(true,false))
        assert(mod.native_hud.reserves_main() and mod.native_hud.is_drawing())
        d2dInitCb();tick(2,.05)
    end
end
local shot={value={0,1,5,45,0},velocity={}}
local g=cam.view("wp03","snap")
assert(cam.camera(shot,g,.3,-.6,.8,2.5,50) and shot.value[4]==50)
cam.camera(shot,nil,1,0,1,5,45)
assert(shot.blend==.5 and shot.value[4]==47.5)
cam.camera(shot,nil,1,0,1,5,45)
assert(shot.blend==1 and shot.value[4]==45)
mod.shutdown();assert(#soundMock.loaded==1)
"""])
 _run_lua(chunk,mode)
 LuaRuntime().execute(chunk)
 print('PASS',mode)
