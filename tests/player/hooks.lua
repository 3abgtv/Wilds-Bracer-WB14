-- Exercise the registered native callbacks directly, between player ticks.
local mode=player_case
local ig=mod.weapons[10]
local hitHook=assert(hooks["app.HunterCharacter::evHit_AttackPostProcess"])
local condHook=assert(hooks["app.cHunterAttackPower::checkCondAttackHit"])
local makeHook=assert(hooks["app.HunterCharacter::makeActualAttackParam"])
local primary,secondary="<AttackData>k__BackingField","<DamageAttackData>k__BackingField"
local reads,writes=0,0
local atk={_Attack=32,addr=2660}
function atk:get_address()return self.addr end
function atk:get_field(k)return self[k] end
function atk:set_field(k,v)self[k]=v end
function atk:call(k)
    assert(k=="MemberwiseClone()")
    local a={addr=2661,add_ref=function(t)return t end}
    for key,value in pairs(self) do if key~="addr" then a[key]=value end end
    if mode=="mid_clone" then wpType=3 end
    return a
end
local hit={[primary]=atk,[secondary]=atk}
function hit:get_field(k)reads=reads+1;return self[k] end
function hit:set_field(k,v)writes=writes+1;self[k]=v end
local args={[2]=hunterObj,[3]=hit}
assert(b.activate("test") and mod.owns_glaive())
local before=s.reserve
if mode=="stale_hit" or mode=="dead_hit" or mode=="dead_handling" or mode=="mid_clone" or mode=="invalid_check" then
    ig.get_damage_mod=function() return {mv_scale=.5} end
    if mode=="stale_hit" then wpType=3
    elseif mode=="dead_hit" then hit.dead=true
    elseif mode=="dead_handling" then mod.cache.handling.dead=true
    elseif mode=="invalid_check" then sdk.is_managed_object=function() error("no managed API") end end
    makeHook.pre(args);makeHook.post(0)
    hitHook.pre(args);hitHook.post(0)
    assert(writes==0 and hit[primary]==atk and hit[secondary]==atk and atk._Attack==32)
    assert((mode=="mid_clone" and reads>0) or reads==0)
    assert(mod.damage.hits==0 and mod.damage.modified==0 and s.reserve==before)
elseif mode=="live_hit" then
    ig.get_damage_mod=function() return {mv_scale=.5} end
    makeHook.pre(args);makeHook.post(0);hitHook.pre(args);hitHook.post(0)
    assert(mod.damage.hits==1 and mod.damage.modified==1 and not mod.stats.damage.copies)
    assert(hit[primary]==hit[secondary] and hit[primary]._Attack==16 and atk._Attack==32)
    local copy=hit[primary]
    mod.damage.release()
    assert(mod.damage.restore_if_cloned(hit,copy)==copy and writes==2)
elseif mode=="stale_cond" or mode=="swap_back" then
    mod.cfg.boost_status=true
    condHook.pre({});assert(condHook.post(0)==1)
    condHook.pre({});wpType=3
    if mode=="swap_back" then
        mod.sync_player();wpType=10;mod.sync_player()
        assert(b.activate("test") and mod.owns_glaive())
    end
    assert(condHook.post(0)==0 and not threadStorage.wb14_cond)
elseif mode=="stale_command" or mode=="mid_command" then
    local cmd=assert(hooks["app.PlayerUtil::checkCommandResult"])
    local calls=0
    mod.command_result.add_handler("probe",function()return true end,function()
        calls=calls+1
        if mode=="mid_command" then wpType=3 end
        return true
    end)
    local work={call=function()return hunterObj end}
    cmd.pre({[2]=work,[3]=0,[4]=990})
    assert(threadStorage.wb14_cmd)
    if mode=="stale_command" then wpType=3 end
    assert(cmd.post(0)==0 and not threadStorage.wb14_cmd)
    assert(calls==(mode=="stale_command" and 0 or 1))
elseif mode=="stale_visual" or mode=="stale_extract" or mode=="stale_offset" then
    local visual=assert(hooks["app.Weapon::doWeaponVisualTrack"])
    local pen=assert(hooks["app.Wp10Action.cInsectAttackPenetrate::doEnter"])
    local clash=assert(hooks["app.HitController::notifyHitProc"])
    local count=ig.stats.multi_extracts
    ig.is_offset_window=function()return true end
    mod.motion_player.active={lock_weapon_constraint=true}
    assert(visual.pre({[2]=weaponObj})==sdk.PreHookResult.SKIP_ORIGINAL)
    if mode=="stale_visual" then wpType=9
    elseif mode=="stale_extract" then mod.cache.handling.dead=true
    else isMasterFlag=false end
    assert(visual.pre({[2]=weaponObj})==nil)
    pen.pre({});clash.pre({})
    assert(ig.stats.multi_extracts==count and mod.offset.triggers==0)
else error(mode) end
assert(mod.stats.errors==0,mod.stats.error)
