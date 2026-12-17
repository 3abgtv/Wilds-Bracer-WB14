-- The public suite needs only WB14 source and plain Lua mocks.
local profile={hud="catalog",arm="baseline",owner="WB14"}
local ledger={phase="active",serial=2,remaining=13}
local cb={boost={state=ledger}}
local p={id="wp09",wp_type=9,bracer=profile,engine=cb,hosted=true,
    uses_hosted_hud=true,engine_module="wb14.wp09_engine"}
mod.active_plugin=p
mod.wb14=mod
mod.bracer_profiles={wp09=profile}
mod.weapons={[9]=p}
mod.weapon_host={plugins={wp09=p},mounted={wp09=cb}}
mod.cache={hunter={},go={}}
mod.cfg={enabled=true,gauntlet_model=true,native_hud=true,boost_hud=true}
mod.alive=true
mod.valid=function(n)return type(n)=="number" and n==n and math.abs(n)<math.huge end
mod.address=function(o)return o.id end
mod.same=function(a,b)return a==b end
mod.hotkey={driver_conflict=function()return false end}
local state={category=0}
mod.boost={neutral_state=function(s)return s.category==0 end,current_state=state,
    area_blocked=function(h)assert(h==mod.cache.hunter);return false end}
local d=mod.driver115
for i=0,31 do
    local function bit(k)return math.floor(i/2^k)%2==1 end
    assert(d.stowed(bit(0),state,bit(1),bit(2),bit(3),bit(4))==(i==1))
end
for _,flag in ipairs({"paused","in_tent"}) do
    mod.boost[flag]=true
    assert(not d.stowed(true,state))
    mod.boost[flag]=false
end
local pending={driver_stowed=true,expires=10}
assert(not d.invalid(pending,10,false) and d.invalid(pending,11,false) and d.invalid(pending,1,true))
mod.cfg.enable_driver_hotkey=false
assert(d.invalid(pending,1,false))
local ticket={}
d.tag(ticket,{})
assert(not d.restart(ticket,"axe"))
d.tag(ticket,{driver_serial=0})
assert(ticket.boost_serial==0 and d.restart(ticket,"sword") and d.restart(ticket,"axe"))
assert(not d.restart(ticket,"neutral"))

-- Restart acceptance needs a live actor, an unchanged layer and the same serial.
do
    local previous=sdk
    sdk={is_managed_object=function(o)return type(o)=="table" and not o.dead end}
    p.engine=mod
    local hunter=mod.cache.hunter
    local hand={call=function(_,k)assert(k=="get_Mode");return 0 end}
    function hunter:call(k)
        if k=="get_IsMaster" or k=="get_IsUserControl" then return true end
        if k=="get_IsWeaponOn" or k=="get_IsInAllTent" then return false end
        if k=="get_WeaponType" then return 9 end
        assert(k=="get_WeaponHandling")
        return hand
    end
    local layer,reads,count={},0,18
    local m={call=function(_,method,slot)
        if method=="getLayerCount" then return count end
        assert(method=="getLayer" and slot==17 and count>slot)
        reads=reads+1
        return layer
    end}
    mod.cache.handling=hand;mod.cache.motion=m
    mod.boost.state=ledger
    mod.boost.can_start=function()return ledger.phase=="active" end
    mod.boost.available=function()return true end
    local s={g_restart=true,hunter=hunter,handling=hand,stowed=true,mode=0,
        boost_serial=2,record={upper_slot=17},upper=1113,layer=layer}
    assert(d.key_confirm(s) and reads==1)
    for _,n in ipairs({-1,0,1,17,17.5,0/0,math.huge,"18",false}) do
        count=n
        assert(not d.key_confirm(s) and reads==1)
    end
    count=18
    for _,n in ipairs({-1,0,1,12,18,13.5,0/0,math.huge,"17",false}) do
        s.record.upper_slot=n
        assert(not d.key_confirm(s) and reads==1)
    end
    s.record.upper_slot=nil
    assert(not d.key_confirm(s) and reads==1)
    s.record.upper_slot=17
    layer.dead=true
    assert(not d.key_confirm(s) and reads==1)
    layer={};s.layer.dead=false
    assert(not d.key_confirm(s) and reads==2)
    s.layer=layer
    s.boost_serial=3
    assert(not d.key_confirm(s))
    s.boost_serial=2
    state.no_draw=true
    assert(not d.key_confirm(s))
    state.no_draw=nil
    p.engine=cb
    sdk=previous
end

local model,stats=mod.bracer_model,mod.stats.bracer_model
local s={weapon_id=p.id,hunter=mod.cache.hunter,go=mod.cache.go,visible=true,active=true,serial=2}
sdk={}
model.sync(1,s)
assert(stats.state=="no_validity_check")
sdk.is_managed_object=function(o)return o==s.hunter or o==s.go end
sdk.get_managed_singleton=function()return {} end
model.sync(2,s)
assert(stats.state=="no_player")
assert(not model.claim("wp9","owner",true) and not model.claim("wp09","",true))
for _,name in ipairs({"one","two"}) do assert(model.claim("wp09",name,true)) end
model.claim("wp09","one",false)
model.sync(3,s)
assert(stats.state=="external")
model.claim("wp09","two",false)
s.serial=1
model.sync(4,s)
assert(stats.state=="inactive")
s.serial=2
p.engine.bracer_model=true
model.sync(5,s)
assert(stats.state=="external")
mod.active_plugin={id="wp03"}
model.sync(6,s)
assert(stats.state=="weapon" and stats.writes==0 and stats.lost==0 and not stats.error)
model.release()
mod.active_plugin=p

local values={Gauge_Max=600,Gauge_Current=555,Gauge_Threshold=200,Gauge_Timer=75}
local gui={id=17}
local foreign=false
function gui:call(method,name)
    assert(method=="findParameterVariable(System.String)")
    if name=="State_GaugeMode" then return end
    assert(values[name])
    return {call=function(_,k,v)
        if k=="IsValid" then return true end
        if k=="get_Name" then return name end
        if k=="get_ParameterType" then return 4 end
        if k=="get_Component" then return foreign and {} or gui end
        if k=="get_ValueFloat" then return values[name] end
        assert(k=="set_ValueFloat")
        values[name]=v
    end}
end
local function panel()
    return {call=function(self,k,v)
        if k=="set_Visible" then self.visible=v
        elseif k=="get_Visible" then return self.visible
        elseif k=="set_PlayState" then self.play=v
        elseif k=="get_PlayState" then return self.play
        else error(k) end
    end}
end
local panels={gauge_main=panel(),timer=panel(),time_few=panel()}
local nh={instance=true,gui_comp=gui,panels=panels,stats={syncs=0}}
mod.native_hud=nh
local function check(n,sec,serial,mode)
    local sample={weapon_id=p.id,reserve=n,remaining=sec,time=sec/25,serial=serial,active=sec>0}
    mod.drive_hud115(nh,sample,panel)
    local info=nh.stats.parameters
    assert(info.stocks==math.floor(n) and info.seconds==math.ceil(sec*10)/10)
    assert(values.Gauge_Max==600 and values.Gauge_Threshold==200 and values.Gauge_Current==n*200)
    assert(math.abs(values.Gauge_Timer-sec*4)<1e-5 and not nh.stats.selector_ok)
    assert(panels.gauge_main.play==mode and panels.timer.play==mode)
    assert(panels.timer.visible==(sec>0) and panels.time_few.visible==(sec>0 and sec<=7.5))
    assert(ledger.remaining==13 and ledger.serial==2)
end
check(3,0,0,"ACTIVE")
check(2,25,1,"BOOST")
check(2.35,7.5,1,"BOOST")
check(1.35,25,2,"BOOST")
check(.35,.051,3,"BOOST")
check(.35,0,3,"CHARGE")
check(1,0,3,"ACTIVE")
gui.id=18
assert(not pcall(check,2,25,4,"BOOST") and values.Gauge_Current==200)
gui.id=17
foreign=true
assert(not pcall(check,2,25,4,"BOOST") and values.Gauge_Current==200)
