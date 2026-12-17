local mode=player_case
local p=mod.weapons[10]
local s,mp=b.state,mod.motion_player
s.reserve=600
weaponDrawn=mode~="holstered"
curActionShort="cIdle";curActionCat=weaponDrawn and 1 or 0;curActionIdx=weaponDrawn and 14 or 1
tick(3,.016)
if mode=="no_stock" then s.reserve=10 end
if mode=="reject" then layerObj.reject=true end
if mode=="stale_pose" then staleFrameOnChange=true;motionFrame=210 end
keyState[71]=true;tick(1,.016)
-- The short chord window has not expired. A key press alone must never debit.
assert(s.serial==0 and not mp.active)
keyState[71]=false;tick(1,.016)
assert(s.serial==0)
if mode=="switch" then wpType=3
elseif mode=="pause" then inTentFlag=true
elseif mode=="lost_layer" then layerObj.dead=true
elseif mode=="disabled" then mod.cfg.enabled=false end
tick(8,.016)
if mode=="holstered" or mode=="drawn" then
    assert(s.serial==1 and s.reserve==400 and s.remaining>23 and s.remaining<=24)
    assert(mp.stage()=="gesture" and curBankId==p.bank_id and curMotId==(weaponDrawn and 0 or 4))
    local plays=mp.stats.plays
    for i=1,3 do
        keyState[71]=true;tick(8,.016)
        keyState[71]=false;tick(3,.016)
    end
    assert(s.serial==1 and s.reserve==400 and mp.stats.plays==plays)
    tick(130,.016);assert(not mp.active and s.remaining<23)
    keyState[71]=true;tick(12,.016)
    assert(s.serial==2 and s.reserve==200 and s.remaining>23 and mp.stats.plays==plays+1)
    assert(p.stats.gestures==2)
    keyState[71]=false;tick(150,.016)
    s.remaining=.016;tick(2,.016)
    assert(not b.is_active() and s.reserve>=200 and s.reserve<201)
else
    assert(not mp.active and s.serial==0 and p.stats.gestures==0,mode)
    if mode=="no_stock" then assert(s.reserve>=10 and s.reserve<12 and mp.stats.plays==0) end
end
assert(mod.stats.errors==0,mod.stats.error)
local st=mod.stats.weapon_sdk
assert(st.paid==s.serial and not st.pending)
if st.paid>0 then assert(st.last.kind=="boost" and st.last.route=="gesture") end
