-- Generic contract check shared by every opted-in observer, including new templates.
local oldManaged,go,motion=sdk.is_managed_object,goObj.call,motionObj.call
local mid,lid=motionObj.get_address,layerObj.get_address
local drawn=weaponDrawn
local calls=actionCtrlRequests
sdk.is_managed_object=function(o) return type(o)=="table" end
function motionObj:get_address() return self.addr end
function layerObj:get_address() return self.addr end
function goObj:call(k,...)
    if k=="get_Valid" then return true end
    return go(self,k,...)
end
function motionObj:call(k,...)
    if k=="getLayerCount" then return 1 end
    if k=="get_GameObject" then return goObj end
    return motion(self,k,...)
end
local function step(n) tick(n or 1,.016) end
local function view() return assert(mod.stats.diagnostics[p.id],mod.stats.error or "diagnostics missing") end
status._AscendanceBoostAbility=nil
weaponDrawn=true
curActionShort,curActionCat,curActionIdx="cIdle",1,14
curBankId,curMotId,motionFrame=20,0,4
step(2)
local first=view()
assert(first.ability_state=="unavailable" and first.motion_continuous and not p.observation)
keyState[0x47]=true;step(3)
keyState[0x47]=false;step()
local e=assert(first.events[1])
assert(first.edge_count==1 and e.boost and e.before.at==4 and e.pressed.motion==0)
assert(not p.observation and not mod.boost.current() and not mod.boost.state)
paused=true;step()
assert(not mod.stats.diagnostics[p.id])
paused=false;step(2)
assert(view()~=first and view().edge_count==0)
status._AscendanceBoostAbility=ability;step(2)
assert(view().ability_state=="observed" and p.observation and view().edge_count==0)
assert(mod.stats.errors==0 and actionCtrlRequests==calls and next(hooks)==nil,mod.stats.error)
weaponDrawn=drawn
sdk.is_managed_object,goObj.call,motionObj.call=oldManaged,go,motion
motionObj.get_address,layerObj.get_address=mid,lid
step()
assert(not mod.stats.diagnostics[p.id])
