-- rc.2 baseline. Execute the shipped observer entry with synthetic fields only.
-- In particular, the absence of an ability never implies zero stock or idle.
local pause=false
local ability={_GaugeValue=231.5,_BoostCondition=0,_IsDisabled=false}
local status={}
function ability:get_address() return 850 end
function ability:get_field(k) return self[k] end
function status:get_address() return 851 end
function status:get_field(k) return self[k] end
function pmObj:get_field(k) if k=="_IsCurrentFramePause" then return pause end end
local original=hunterObj.call
function hunterObj:call(k,...)
    if k=="get_HunterStatus" then return status end
    return original(self,k,...)
end
local function step(n) tick(n or 1,.016) end
local function is_unavailable(reason)
    local row,why=mod.boost.current()
    assert(not row and why==reason,tostring(why))
    assert(not mod.boost.is_active() and not mod.weapons[2].observation)
    capture(reason,mod.stats)
end
local function press(key,kind)
    keyState[key]=true;step()
    local events=mod.stats.native2.events
    local event=events[#events]
    assert(event.input==kind and event.weapon=="wp02")
    capture("edge_"..kind,mod.stats)
    step(2);keyState[key]=false;step()
    return event
end
inTentFlag=false
tick(20,.12)
local p,st=mod.weapons[2],mod.stats.boost
assert(mod.alive and mod.active_plugin==p and mod.observe_only)
assert(mod.stats.native2.latest.state=="unavailable")
is_unavailable("unavailable")
local G,Z=0x47,0x5A
local before=actionCtrlRequests
if scenario=="missing_provider" then
    local g=press(G,"boost")
    local z=press(Z,"driver")
    assert(not g.gauge and not z.condition and st.requests==0)
    is_unavailable("unavailable")
else
    status._AscendanceBoostAbility=ability
    step(2)
    local prev=assert(p.observation)
    assert(prev.gauge==231.5 and prev.condition==0 and not prev.serial)
    if scenario=="no_adapter" then
        press(G,"boost");press(Z,"driver")
        assert(prev.last_request=="unavailable" and st.requests==2 and st.last_request.kind=="driver")
        assert(not prev.serial and not mod.boost.current().remaining)
    elseif scenario=="invalid_ability" then
        ability._GaugeValue=0/0;step();is_unavailable("incomplete")
        ability._GaugeValue=nil;step();is_unavailable("incomplete")
    elseif scenario=="disabled" then
        ability._IsDisabled=true;step();is_unavailable("disabled")
    elseif scenario=="unknown_condition" then
        ability._BoostCondition=99;step();is_unavailable("incomplete")
    elseif scenario=="zero_is_known" then
        ability._GaugeValue=0;step()
        assert(p.observation.gauge==0 and mod.boost.current().gauge==0 and not st.last_request)
    elseif scenario=="mid_activation" then
        status._AscendanceBoostAbility=nil;step();is_unavailable("unavailable")
        ability._BoostCondition=1;status._AscendanceBoostAbility=ability;step()
        assert(mod.boost.current().transition=="attached" and not p.observation.serial)
        capture("attached",mod.stats)
        assert(p.observation.epoch>prev.epoch and p.observation~=prev)
    elseif scenario=="uncertain_restart" then
        ability._BoostCondition=1;step()
        assert(p.observation.serial and st.activations==1)
        capture("activated",mod.stats)
        ability._GaugeValue=113.5;step()
        assert(not p.observation.serial and mod.boost.current().transition=="uncertain")
        capture("uncertain",mod.stats)
        assert(st.restarts==0 and not p.observation.previous)
    elseif scenario=="provider_loss" then
        ability._BoostCondition=1;step();assert(p.observation.serial)
        status._AscendanceBoostAbility=nil;step();is_unavailable("unavailable")
        local edge=press(Z,"driver");assert(not edge.gauge and st.requests==0)
        ability._BoostCondition=0;status._AscendanceBoostAbility=ability;step()
        assert(p.observation~=prev and not p.observation.serial and not p.observation.last_request)
    elseif scenario=="pause_tent" then
        pause=true;step();is_unavailable("paused")
        pause=false;inTentFlag=true;step();is_unavailable("tent")
        inTentFlag=false;step(2)
        assert(p.observation~=prev and p.observation.epoch>prev.epoch)
    elseif scenario=="withdraw" then
        wpType=3;step(2)
        assert(not p.observation and not mod.weapons[3].engine)
        keyState[Z]=true;step(2)
        assert(st.requests==0)
        wpType=2;step(2)
        assert(st.requests==0 and p.observation~=prev and not p.observation.serial)
        keyState[Z]=false;step()
    else error(scenario) end
end
assert(st.submitted==0 and not mod.input.buf and mod.input.stats.queued==0)
assert(actionCtrlRequests==before and next(hooks)==nil and not mod.boost.state and not mod.native_hud)
assert(mod.stats.errors==0,mod.stats.error)
capture("final",mod.stats)
resetCb()
capture("shutdown",mod.stats)
assert(not mod.alive and not p.observation and not mod.stats.native2.latest)
