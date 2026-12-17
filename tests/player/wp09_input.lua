-- Real packaged request router. Only the three recorded voluntary paths
-- (action, motion, target ID) are candidates for the secondary guard.
local source=assert(source_index)
local path=assert(({
    [5]={"cSwordDoubleSlash",366,7},
    [7]={"cSwordShieldAttack",368,35},
    [36]={"cAxeDischargeSlash",517,38},
})[source])
local test=player_case
api.base_layer=0
-- Exercise the normal dispatch path when the new guard declines the request.
api.quick_entry_indices={[7]=true};api.axe_heavy_indices={[35]=true,[38]=true}
local s={hunter=hunterObj,action_object=action,action="app.Wp09Action."..path[1],
    bank=20,motion=path[2],category=2,index=source}
local entered=action.get_type_definition
function action:get_type_definition() return {get_full_name=function()return s.action end} end
o.current_state=s
o.discharge_state=function()return nil end
input=mergedVInput;o.input_command=cmdCtrlObj
if source==36 then axe=true;mode=api.axe_mode;route="axe";control=cb.axe end
local trace=mod.stats.driver_input
local reserve=(test=="unavailable" or test=="legal" or test=="refused" or test=="closed") and 200 or 0
ledger.reserve=reserve
local serial=ledger.serial
local target={_Category=2,_Index=path[3]}
local args={[2]=hunterObj,[3]=api.base_layer,[4]=target,[5]=0}
set_driver_echo(true);keyState[90]=true
if test=="mouse" then keyState[2]=true
elseif test=="pad" then padState[1]=true
elseif test=="forced" then args[5]=1
elseif test=="redirect" then cb.quick.redirecting=true
elseif test=="foreign" then args[2]={get_address=function()return 9317 end}
elseif test=="layer" then args[3]=1
elseif test=="motion" then s.motion=999
elseif test=="pose" then s.action_object={get_address=function()return 7766 end}
elseif test=="different" then target._Index=36
elseif test=="rebind" then cb.cfg.driver_key=88
elseif test=="disabled" then mod.cfg.enable_driver_hotkey=false
elseif test=="swap" then wpType=3
elseif test=="no_z" then keyState[90]=false
elseif test=="partial" then mergedState[3]=false
elseif test=="legal" or test=="refused" then refuse=test=="refused"
elseif test=="closed" then assert(source==7 and not api.quick_entry_indices[path[3]])
elseif test=="unavailable" then cb.stats.sword_boost.ready=false;cb.stats.axe_boost.ready=false
elseif test~="empty" then error(test) end
local storage={}
local result=o.request(args,storage)
if test=="legal" then
    assert(result==sdk.PreHookResult.SKIP_ORIGINAL and storage.cb_boost_request_result==true)
    assert(trace.branches==0 and calls==1 and control.pending and not o.intent)
    assert(ledger.reserve==reserve and ledger.serial==serial)
    action.get_type_definition=entered
    confirm_driver()
    assert(ledger.reserve==reserve-100 and ledger.serial==serial+1 and mod.stats.weapon_sdk.paid==1)
    return
elseif test=="empty" or test=="unavailable" or test=="refused" or test=="closed" then
    assert(result==sdk.PreHookResult.SKIP_ORIGINAL and storage.cb_boost_request_result==false)
    assert(trace.shield>0 and trace.branches==1 and trace.last_branch==path[3])
    assert(not evalCmd(112,true) and not o.intent)
    cb.quick.sample_input(hunterObj,input);cb.sample_axe_input(hunterObj,input)
    assert(not (cb.quick.input and cb.quick.input.pair_time) and not (cb.axe.input and cb.axe.input.heavy))
    assert(not cb.quick.intent and not cb.axe.intent)
else
    assert(result==nil and storage.cb_boost_request_result==nil and trace.branches==0)
end
assert(ledger.reserve==reserve and ledger.serial==serial and calls==(test=="refused" and 1 or 0) and not o.neutral)
assert(not cb.axe.pending and not cb.quick.pending and mod.stats.weapon_sdk.paid==0)
assert(not trace.read_errors and mod.stats.errors==0,mod.stats.error)
