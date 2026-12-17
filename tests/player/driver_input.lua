-- Exercise both the merged sampler and the real command-result pre/post pair.
-- Do not emulate the filter in a fixture. In particular native false stays false.
local mode=player_case
local trace=assert(mod.stats.driver_input)
assert(trace.command_count==3)
local input=mod.input
local function cmd(name) return assert(enumVals["app.PlayerCommand.TYPE."..name]) end
local primary,secondary,pair=cmd("ATTACK_00"),cmd("ATTACK_01"),cmd("ATTACK_00_01")
local function passthrough()
    assert(evalCmd(primary,true) and evalCmd(secondary,true) and evalCmd(pair,true))
    assert(not evalCmd(primary,false) and not evalCmd(pair,false))
end
keyState[90]=true;set_driver_echo(true)
if mode=="same" or mode=="late" then
    if mode=="late" then
        set_driver_echo(false);input.update()
        assert(input.edge.driver and not input.edge.primary and not input.edge.secondary)
        passthrough();set_driver_echo(true)
    end
    -- The hook can also run before the regular frame sampler.
    assert(not evalCmd(primary,true) and not evalCmd(secondary,true) and not evalCmd(pair,true))
    assert(not evalCmd(pair,false) and trace.commands==3)
    assert(evalCmd(cmd("ATTACK_SP"),true) and evalCmd(cmd("ATTACK_SP_02"),true))
    nativeCmdState[primary]=true;nativeCmdState[secondary]=true
    for i=1,6 do
        input.update()
        assert((not not input.edge.driver)==(i==1 and mode=="same"))
        assert(not input.edge.primary and not input.edge.secondary and input.down.driver)
        assert(not input.native_buffered("primary") and not input.native_buffered("secondary"))
    end
    keyState[90]=false;input.update()
    assert(not evalCmd(pair,true) and trace.samples==7 and not input.edge.primary)
    -- Release grace is exactly one update. It cannot renew itself.
    input.update()
    assert(input.edge.primary and input.edge.secondary and trace.samples==7)
    assert(input.native_buffered("primary") and input.native_buffered("secondary"))
    passthrough()
elseif mode=="mid_switch" or mode=="mid_mouse" or mode=="mid_generation" then
    local hook=hooks["app.PlayerUtil::checkCommandResult"]
    local work={call=function()return hunterObj end}
    hook.pre({[2]=work,[3]=0,[4]=pair})
    if mode=="mid_switch" then wpType=3
    elseif mode=="mid_mouse" then keyState[1]=true
    else mod.stats.player.generation=mod.stats.player.generation+1 end
    assert(hook.post(1)==1 and trace.commands==0)
else
    if mode=="long_sword" then assert(wpType==3)
    elseif mode=="no_z" then keyState[90]=false
    elseif mode=="partial" then mergedState[3]=false
    elseif mode=="one" then mergedState[1]=false
    elseif mode=="lmb" then keyState[1]=true
    elseif mode=="rmb" then keyState[2]=true
    elseif mode=="mouse5" then keyState[6]=true
    elseif mode=="shift" then keyState[16]=true
    elseif mode=="remapped" then mod.hotkey.game_map={[89]="ATTACK_00"};keyState[89]=true
    elseif mode=="pad" then padState[0]=true
    elseif mode=="pad_b" then padState[3]=true
    elseif mode=="other" then isMasterFlag=false
    elseif mode=="disabled" then mod.cfg.enable_driver_hotkey=false
    elseif mode=="pause" then mod.boost.paused=true
    elseif mode=="tent" then mod.boost.in_tent=true
    elseif mode=="menu" then menuOpen=true
    elseif mode=="capture" then mod.hotkey.capture={}
    elseif mode=="release" then mod.hotkey.release_required=true
    elseif mode=="rebind" then mod.cfg.weapon_keys={wp10={driver_key=88}}
    elseif mode=="conflict" then mod.hotkey.game_map={[90]="ATTACK_00"}
    elseif mode=="layout" then assert(not trace.layout)
    elseif mode=="sealed" then padVInput.get_field=function()return true end
    elseif mode=="unknown" then mergedVInput.get_field=function()return nil end
    elseif mode=="dead" then padVInput.dead=true;padVInput.call=function()error("dead pad")end
    elseif mode=="dead_key" then
        local old=mergedVInput.call
        function mergedVInput:call(k,i)
            if i~=3 then return old(self,k,i) end
            return {call=function(self)self.dead=true;return true end}
        end
    elseif mode=="replaced" or mode=="mid_input" then
        local old=padVInput.call
        function padVInput:call(k,i)
            if i~=3 then return old(self,k,i) end
            return {call=function()
                if mode=="replaced" then padVInput=makeVirtualInput({[0]=true}) else keyState[1]=true end
                return false
            end}
        end
    elseif mode=="alias" then
        local other=makeVirtualInput({[0]=true,[1]=true,[3]=true})
        assert(not mod.driver_input.matches(other,padVInput))
        assert(not mod.driver_input.matches(mergedVInput,makeVirtualInput({})))
        assert(trace.commands==0 and not trace.read_errors)
        return
    elseif mode=="missing" then padVInput=nil
    elseif mode=="same_stream" then padVInput=mergedVInput
    elseif mode=="lost_key" then
        local old=mergedVInput.call
        function mergedVInput:call(k,i) if i~=3 then return old(self,k,i) end end
    elseif mode=="reset" or mode=="new_owner" then
        input.update();assert(trace.samples==1)
        keyState[90]=false
        if mode=="reset" then input.clear()
        else mod.stats.player.generation=mod.stats.player.generation+1 end
    else error(mode) end
    passthrough()
    assert(not mod.driver_input.matches() and trace.commands==0)
    if mode=="long_sword" or mode=="lmb" or mode=="pad" or mode=="partial" then
        input.update();assert(input.edge.primary and input.edge.secondary and trace.samples==0)
    end
end
assert(not trace.read_errors and mod.stats.errors==0,mod.stats.error)
