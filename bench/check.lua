-- Run the exact bundled observer with a named mock hunter and native capability.
local ability={_GaugeValue=527.25,_BoostCondition=0,_IsDisabled=false}
function ability:get_address() return 904 end
function ability:get_field(k) return self[k] end
local status={_AscendanceBoostAbility=ability}
function status:get_address() return 905 end
function status:get_field(k) return self[k] end
local original=hunterObj.call
function hunterObj:call(k,...)
    if k=="get_HunterStatus" then return status end
    return original(self,k,...)
end
local paused=false
function pmObj:get_field(k) if k=="_IsCurrentFramePause" then return paused end end
inTentFlag=false
assert(mod.startup.phase=="waiting_player")
tick(20,.12)
assert(mod.alive and mod.stats.ready,mod.startup.error)
local p=assert(mod.active_plugin,"plugin missing")
local target=wpType
assert(mod.SDK_VERSION=="@SDK@" and p.observer_sdk==mod.SDK_VERSION,"wrong SDK")
assert(mod.weapons[target]==p and p.id=="@KEY@" and p.ready,"wrong owner")
assert(p.external_hud and p.hosted and p.bracer_animation==@OWN@,"bad observer capability")
assert(p.observation and mod.stats.observers[p.id]==p.observation,mod.stats.error)
assert(mod.observe_only and not mod.boost.state and not mod.boost.activate)
assert(not d2dInitCb and not mod.hud and not mod.gauntlet_model and next(hooks)==nil)
do
@CASE@
end
do
@DIAGNOSTICS@
end
local function check_clear()
    tick(4,.1)
    assert(not p.observation and not mod.stats.observers[p.id],"stale observer")
    assert(not mod.stats.diagnostics[p.id],"stale diagnostics")
end
local function check_resume()
    tick(4,.1)
    assert(p.ready and p.observation and mod.active_plugin==p,mod.stats.error)
end
local prev=p.observation
paused=true
check_clear()
paused=false
check_resume()
assert(p.observation~=prev)
mod.cfg.enabled=false
check_clear()
mod.cfg.enabled=true
check_resume()
mod.ui.open()
check_clear()
mod.ui.close()
check_resume()
inTentFlag=true
check_clear()
inTentFlag=false
check_resume()
ability._IsDisabled=true
check_clear()
ability._IsDisabled=false
check_resume()
status._AscendanceBoostAbility=nil
tick(4,.1)
assert(not p.observation and not mod.stats.observers[p.id],"stale observer")
status._AscendanceBoostAbility=ability
check_resume()
wpType=10
check_clear()
assert(mod.active_plugin==mod.weapons[10] and not p.ready)
wpType=target
check_resume()
isMasterFlag=false
check_clear()
assert(not p.ready and not mod.active_plugin)
isMasterFlag=true
check_resume()
assert(mod.input.stats.queued==0 and mod.stats.errors==0,mod.stats.error)
mod.shutdown()
assert(not mod.alive and not mod.active_plugin and not p.ready and not p.observation)
