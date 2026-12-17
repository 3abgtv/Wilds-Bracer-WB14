local mode=player_case
local p=assert(mod.weapons[10])
assert(mod.active_plugin==p and p.ready and mod.stats.errors==0,mod.stats.error)
local s=b.state
local draw,spiral=0,0
local prior=hunterObj.call
function hunterObj:call(k,...)
    if k:find("^changeActionRequest") then
        assert(wpType==10 and k==mod.motion_player.req_sig)
        local _,aid=...
        if aid._Category==1 and aid._Index==0 then
            draw=draw+1
            if mode=="rejected" then return false end
            if mode~="timeout" then curActionCat=1;curActionIdx=0;curActionShort="cWpOn" end
        elseif aid._Category==2 and aid._Index==22 then
            spiral=spiral+1
            if mode=="carrier_rejected" then return false end
            if mode~="carrier_timeout" then curActionCat=2;curActionIdx=22;curActionShort="cHoldAttackSuper" end
        else error("unexpected driver carrier") end
        return true
    end
    return prior(self,k,...)
end
local function draw_start()
    weaponDrawn=false;curActionShort="cIdle";curActionCat=0;curActionIdx=1
    keyState[90]=false;tick(2,.016)
    if echo_case=="same" then set_driver_echo(true) end
    if mode=="first_mouse" then keyState[1]=true
    elseif mode=="first_dodge" then keyState[32]=true
    elseif mode=="first_pad" then padState[0]=true end
    keyState[90]=true;tick(1,.016)
    if echo_case then set_driver_echo(true) end
end
local function idle()
    mod.motion_player.stop("test",false)
    keyState[90]=false;keyState[71]=false
    weaponDrawn=true;curActionShort="cIdle";curActionCat=1;curActionIdx=14
    tick(3,.016)
end
s.reserve=mode=="empty" and 100 or 600
if mode=="drawn" then
    idle();keyState[90]=true;tick(1,.016)
    assert(draw==0 and spiral==1 and s.serial==0)
else
    draw_start()
    local no_draw=mode=="empty" or mode:find("^first_")
    assert(draw==(no_draw and 0 or 1) and spiral==0 and s.serial==0 and s.remaining==0)
    if mode=="swap" then wpType=3
    elseif mode=="tent" then inTentFlag=true
    elseif mode=="interrupt" then curActionShort="cDamaged"
    elseif mode=="dodge" then keyState[32]=true
    elseif mode=="mouse" then keyState[2]=true
    elseif mode=="pad" then padState[0]=true
    elseif mode=="guard" then mergedState[2]=true
    elseif mode=="key_off" then mod.cfg.enable_driver_hotkey=false
    elseif mode=="key_changed" then mod.hotkey.set("driver_key",88,p.id)
    elseif mode=="key_conflict" then mod.hotkey.game_map={[90]="ATTACK_00"}
    elseif mode=="menu" then menuOpen=true
    elseif mode=="disabled" then mod.cfg.enabled=false
    elseif mode=="no_layer" then layerCount=0
    elseif mode=="stale" then staleFrameOnChange=true;motionFrame=240
    elseif mode=="no_pose" then layerObj.reject=true end
    if mode~="timeout" and mode~="rejected" and not no_draw then weaponDrawn=true end
    tick(1,.016)
    assert(s.serial==0,"draw alone was charged")
    if echo_case and (mode=="stowed" or mode=="empty") then
        assert(mod.stats.driver_input.samples>0 and not evalCmd(112,true))
        if echo_case=="tap" then
            keyState[90]=false;tick(1,.016)
            assert(not mod.input.edge.primary and not mod.input.edge.secondary)
            set_driver_echo(false)
        end
    end
end
tick(36,.016)
if mode=="drawn" or mode=="stowed" or mode=="restart" or mode=="ordinary" then
    assert(s.serial==1 and s.reserve==400 and s.remaining>23 and s.remaining<=24,
        "wrong spiral payment "..s.serial.." / "..s.reserve.." / "..mod.stats.wp10_driver.state)
    assert(spiral==1 and p.stats.spirals==1)
    if mode=="restart" then
        idle();s.remaining=5
        keyState[90]=true;tick(5,.016)
        assert(s.serial==2 and s.reserve==200 and s.remaining>23)
        tick(10,.016);assert(s.serial==2 and spiral==2)
        idle();s.reserve=95;keyState[90]=true;tick(5,.016)
        assert(s.serial==2 and s.reserve==95 and spiral==2)
    elseif mode=="ordinary" then
        idle();s.remaining=10
        assert(p.trigger_spiral())
        tick(5,.016);assert(s.serial==1 and s.reserve==400 and s.remaining<10 and p.stats.spirals==2)
    end
else
    assert(s.serial==0 and s.phase=="inactive" and not mod.motion_player.pending and not mod.motion_player.active,mode)
    assert(p.stats.spirals==0)
    if mode=="no_pose" or mode=="carrier_timeout" or mode=="carrier_rejected" or mode=="stale" then
        assert(spiral==1)
    else assert(spiral==0) end
    if mode=="empty" then assert(s.reserve>=100 and s.reserve<110) end
end
assert(mod.stats.errors==0,mod.stats.error)
local st=mod.stats.weapon_sdk
assert(st.paid==s.serial and not st.pending)
if st.paid>0 then assert(st.last.kind=="driver" and st.last.route=="spiral") end
