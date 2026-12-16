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
assert(mod.cfg.boost_status==false)
local load=json.load_file
json.load_file=function() return {boost_status=true} end
mod.load_config();assert(not mod.cfg.boost_status)
json.load_file=function() return {boost_status=true,demo_defaults_v1=true} end
mod.load_config();assert(mod.cfg.boost_status)
json.load_file=load;mod.cfg.boost_status=false
local p=mod.active_plugin
if wpType==3 then
    local e=p.engine
    local a=e.double_sound
    local old,tracking=e.radiance.owns,a.pursuit_tracking
    local h={phase="followup",stage="follow_finish"}
    local calls=0
    local c={addr=110030,call=function(self,method,id)
        assert(method=="trigger(System.UInt32)" and id==0x6be7466a)
        calls=calls+1
        return 91
    end}
    h.sound_container=c
    local was_enabled,was_paused=mod.cfg.boost_audio,e.boost.paused
    mod.cfg.boost_audio=true;e.boost.paused=false
    a.pursuit_tracking=true
    e.radiance.owns=function() return h end
    a.pursuit(h);assert(calls==0)
    h.follow_hit_at=1
    a.pursuit(h);a.pursuit(h);assert(calls==1)
    assert(a.observe(c,0x6be7466a))
    h={phase="followup",stage="follow_finish",sound_container=c}
    assert(not a.observe(c,0x6be7466a))
    h.follow_hit_at=2;a.pursuit(h);assert(calls==1)
    h={phase="followup",stage="follow_second",sound_container=c,follow_hit_at=3}
    a.pursuit(h);assert(calls==1)
    h.stage="follow_finish";mod.cfg.boost_audio=false
    a.pursuit(h);assert(calls==1)
    mod.cfg.boost_audio=true
    c.call=function() error("missing container") end
    a.pursuit(h);assert(not a.pursuit_emitting and not h.pursuit_seen)
    mod.cfg.boost_audio=was_enabled;e.boost.paused=was_paused
    e.radiance.owns=old;a.pursuit_tracking=tracking
    print("PASS EX026 contact, native/late dedup, whiff, second cut, mute, failure")
end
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
assert(b.policy.refund(s)==50 and s.reserve==150)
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
assert(s.reserve==150 and s.phase=="inactive")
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
for _,w in ipairs({wpType==10 and 3 or 10,3,9,10}) do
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
