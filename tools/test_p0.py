"""Exercise shipped engines, without loading any game files."""
from pathlib import Path
import sys
from zipfile import ZipFile
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from test_wb14 import MOCK_HEADER,TESTS,LuaRuntime

CHECKS = r"""
local paused=false
function pmObj:get_field(k) return k=="_IsCurrentFramePause" and paused end
tick(30,.1)
if excludeHostedLS then assert(not mod.weapons[3]) end
assert(mod.cfg.boost_status==false and mod.cfg.dodge_delay_ms==35)
local load=json.load_file
json.load_file=function() return {boost_status=true,dodge_delay_ms=60} end
mod.load_config();assert(not mod.cfg.boost_status and mod.cfg.dodge_delay_ms==35)
json.load_file=function() return {boost_status=true,demo_defaults_v1=true,dodge_delay_ms=43} end
mod.load_config();assert(mod.cfg.boost_status and mod.cfg.dodge_delay_ms==43)
json.load_file=load;mod.cfg.boost_status=false
local p=mod.active_plugin
local b=mod.boost
local o=p.hosted and p.engine.boost or b
local s=o.state
local function step(dt)
    if p.hosted then o.advance(dt,nil,false);mod.weapon_host.sync_all()
    else tick(1,dt) end
end
assert(p.wp_type==wpType)
if p.hosted then
    o.ready=true;o.initialized=true;o.paused=false;o.area_blocked=function() return false end
end
s.reserve=167
if p.hosted then assert(o.pay({},"neutral")) else assert(b.activate("test")) end
assert(s.reserve==67 and s.remaining==25)
step(.1)
assert(math.abs(s.remaining-24.9)<1e-5,s.remaining)
local rem=s.remaining
assert(not b.policy.pay(s,1,"again"))
o.add(5,"natural")
assert(s.remaining==rem and s.reserve==72)
paused=true;b.observe_pause();step(.1);assert(s.remaining==rem)
paused=false;inTentFlag=true;b.observe_pause();step(.1);assert(s.remaining==rem)
inTentFlag=false;b.observe_pause()
s.remaining=.02;step(.05)
assert(s.phase=="inactive" and not b.is_active() and not mod.presentation.active_state().active)
step(.1);assert(math.abs(s.reserve-72.1)<1e-5,s.reserve)
s.reserve=200
assert(b.policy.pay(s,1.2,"test") and s.duration==30)
s.remaining=15
local serial=s.serial
if p.hosted then
    local ticket={boost_serial=serial}
    assert(o.pay({},"sword") and s.serial==serial and s.remaining==15 and s.reserve==100)
    assert(o.pay(ticket,"neutral") and o.pay(ticket,"neutral"))
    assert(not o.pay({boost_serial=serial},"neutral"))
else
    assert(b.activate("gesture"))
end
assert(s.reserve==0 and s.serial==serial+1 and s.remaining==25)
s.remaining=10
assert(not b.activate("menu") and s.remaining==10 and s.reserve==0 and s.serial==serial+1)
if wpType==3 then
    s.reserve=200
    local t={category=0,index=1,action="app.PlayerCommonAction.cIdle",drawn=false}
    assert(p.engine.gesture.begin(nil,t) and s.reserve==100 and s.remaining==25 and not p.engine.gesture.session)
end
if wpType==9 then
    local e=p.engine
    local prev=e.cache.hunter
    local h,w,a={},{},{}
    local aim,locked,calls,axis=true,false,0,1
    local oldVec=Vector3f
    Vector3f={new=function(x,y,z) return {x=x,y=y,z=z} end}
    function h:call(name,v)
        if name=="get_WeaponHandling" then return w end
        if name=="get_HunterContext" then return self end
        if name=="get_IsAim" then return aim end
        if name=="checkHunterContinueFlag(app.HunterDef.CONTINUE_FLAG)" then return locked end
        assert(name=="turnDirection_MotionSequence(via.vec3, System.Single)" and v.x==.6 and v.z==.8)
        calls=calls+1
    end
    e.cache.hunter=h
    local oldState=o.current_state
    o.current_state={category=2,index=59,hunter=h}
    s.reserve=200
    assert(o.begin_neutral(h,w) and s.reserve==100 and s.remaining==25 and not o.neutral)
    o.current_state=oldState
    local input={get_field=function()return false end,call=function()return {x=axis,y=0}end}
    o.input_command={get_field=function()return {x=3,z=4}end}
    local t={category=2,index=37,hunter=h,action_object=a,frame=1,bank=20,motion=527}
    local session={action=a,hunter=h,handling=w,phase="holding"}
    e.follow.session=session
    assert(e.focus_sample(t,input))
    axis=.01;assert(not e.focus_sample(t,input));axis=1
    aim=false;assert(not e.focus_sample(t,input));aim=true
    locked=true;assert(not e.focus_sample(t,input));locked=false
    session.phase="released";assert(not e.focus_sample(t,input));e.follow.session=nil
    t.index=11;e.sword.session=session
    e.api.sword_charge_loop=2;a.get_field=function()return 2 end
    assert(e.focus_sample(t,input));e.sword.session=nil
    t.index=40;t.motion=519;session.index=40;session.held=.15;e.reload.session=session
    assert(e.focus_sample(t,input))
    t.frame=e.DEV.saed_reload_last_frame;assert(not e.focus_sample(t,input));e.reload.session=nil
    t.bank=e.full_release.bank;t.frame=1;e.full_release.session=session
    assert(e.focus_sample(t,input));t.frame=150;assert(not e.focus_sample(t,input))
    assert(calls==4);e.full_release.session=nil
    e.cache.hunter=prev;Vector3f=oldVec;o.input_command=nil
end
s.remaining=.01
b.policy.advance(o,.1,15,true,false)
assert(s.phase=="ending" and s.remaining==0 and not b.policy.pay(s,1))
b.policy.advance(o,.1,16,true,false)
assert(s.phase=="inactive")
s.reserve=200
assert(b.policy.pay(s,1,"manual"))
s.remaining=12.5
if p.hosted then
    local ticket={boost_serial=s.serial}
    assert(o.deactivate(ticket) and o.deactivate(ticket))
else
    assert(b.deactivate(true) and not b.deactivate(true))
end
assert(s.reserve==100 and s.phase=="inactive")
s.reserve=267
assert(b.policy.pay(s,1,"swap"))
if wpType==10 then
    curActionShort="cHoldAttackSuper"
    for _,scale in ipairs({1,.6}) do
        local sum=0
        for _,mv in ipairs({32,12,18,18,18,46}) do
            local params=p.get_damage_mod(mod,nil,{get_field=function() return mv*scale end},true)
            sum=sum+params.mv_scale*mv*scale
        end
        assert(math.abs(sum-162*scale)<.0001,sum)
    end
    curActionShort="cIdle"
end
local swaps=excludeHostedLS and {wpType==10 and 9 or 10,9,10} or {wpType==10 and 3 or 10,3,9,10}
for _,w in ipairs(swaps) do
    wpType=w;tick(3,.05)
    local q=mod.active_plugin
    local a=q.hosted and q.engine.boost.state or b.state
    assert(q.wp_type==w and a.phase=="inactive")
    assert(a.reserve>=167 and a.reserve<169, w.." reserve "..a.reserve)
end
assert(s.phase=="inactive")
if p.hosted then assert(o.add(10,"natural")==0 and not o.pay({},"neutral")) end
local r=mod.rules
assert(r.cb_sword({id=906,mv=32,base=32},{spent=5})==1.25)
assert(r.cb_sword({id=912,mv=28,base=28},{spent=5})==1)
assert(r.demo.wp09.blast==162 and r.demo.wp09.regen[2]==10 and r.demo.wp09.regen[5]==60)
assert(r.demo.wp10.combo*36==117 and r.demo.wp10.spiral*144==97)
assert(mod.stats.errors==0 and mod.weapon_host.stats.errors==0)
print("PASS",p.id)
"""
with ZipFile(sys.argv[1] if len(sys.argv)>1 else 'dist/WB14-AllWeapons-Fluffy.zip') as z:
    main=z.read('reframework/autorun/wb14_all_weapons_boost.lua').decode()
    for wp in [3,9,10]:
        rt=LuaRuntime()
        for k in ['wp03_engine','wp09_engine']:
            rt.execute("package.preload['wb14."+k+"']=function(...)\n"+z.read("reframework/autorun/wb14/"+k+".lua").decode()+"\nend")
        rt.execute("package.path='';package.cpath=''")
        chunk=MOCK_HEADER.replace('local wpType=10',f'local wpType={wp}')+'\nmod=(function()\n'+main+'\nend)()\n'+TESTS.split('-- 1. Bootstrap')[0]+CHECKS
        rt.execute(chunk)
