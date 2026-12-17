-- Exercise the native reader and the F9 preference in the compiled host.
do
    local api=mod.native2
    local anim=api.animation
    local stat=mod.stats.native2
    local st=stat.animation
    local original=hunterObj.call
    local function mock(addr,values)
        return {get_address=function()return addr end,get_field=function(_,k)return values[k] end}
    end
    local ability={_GaugeValue=431.75,_BoostCondition=0,_IsDisabled=false,_BoostTimer={},
        _GauntletObject=mock(92,{}),_Param=mock(91,{_BoostTime=19,_ConsumptionAmount=123})}
    local status={_AscendanceBoostAbility=mock(90,ability)}
    function hunterObj:call(k,...)
        if k=="get_HunterStatus" then return mock(89,status) end
        return original(self,k,...)
    end
    local identity
    for _,id in ipairs({3,10,9,3,9,10,3}) do
        switch(id);tick(4,.1)
        local r=stat.latest
        assert(r.state=="observed" and r.weapon==mod.active_plugin.id and r.gauge==431.75)
        assert(r.parameters.duration==19 and r.parameters.cost==123 and r.timer_present)
        assert(r.ability and (not identity or r.ability==identity))
        assert(st.effective==(id==10 and "none" or "weapon"),st.state)
        identity=r.ability
    end
    local cfg="wb14_native2_animation.json"
    local check=imgui.checkbox
    imgui.checkbox=function(label,v)
        if label:find("WB14_ArmSource_wp03") then return true,true end
        return check(label,v)
    end
    mod.ui.tab=3;mod.ui.open();tick(2,.016);mod.ui.close();imgui.checkbox=check
    tick(3,.1)
    assert(savedFiles[cfg].wp03=="common" and not savedFiles[cfg].wp09)
    assert(st.state=="no_native_switch" and st.effective=="weapon")
    assert(anim.prefer("wp03","auto"))
    assert(not anim.prefer("wp03","bogus") and not anim.prefer("wp12","common"))
    local save=json.dump_file
    json.dump_file=function()return false end
    assert(not anim.prefer("wp09","common") and anim.preference("wp09")=="auto")
    json.dump_file=save
    assert(not mod.weapons[3].engine and not (mod.gauntlet_model and mod.gauntlet_model.instance))
    ability._IsDisabled=true
    tick(4,.1);assert(stat.latest.state=="disabled" and st.effective=="none")
    ability._IsDisabled=false
    status._AscendanceBoostAbility=nil
    tick(4,.1);assert(stat.latest.state=="unavailable" and not stat.latest.gauge)
    ability._GaugeValue=0;ability._BoostCondition=1
    status._AscendanceBoostAbility=mock(95,ability)
    tick(4,.1);assert(stat.latest.ability~=identity and stat.latest.gauge==0 and stat.latest.condition==1)
    assert(stat.errors==0 and mod.stats.errors==0)
    local getNative,callNative=sdk.get_native_singleton,sdk.call_native_func
    local find=sdk.find_type_definition
    local gui=mock(104,{_DisplayedMode=3})
    sdk.get_native_singleton=function()return {} end
    sdk.find_type_definition=function(name)
        if name=="via.SceneManager" then return {get_method=function()return true end} end
        return find(name)
    end
    sdk.call_native_func=function()
        local obj={call=function(_,op,typ)
            assert(op=="getComponent" and typ=="app.GUI025000")
            return gui
        end}
        local findObject={call=function(_,scene,name)assert(name=="GUI025000");return obj end}
        return {get_type_definition=function()return {get_method=function()return findObject end} end}
    end
    mod.input.edge.driver=true
    for i=1,55 do api.observe(now+i) end
    assert(#stat.events==48 and stat.events[48].input=="driver" and stat.events[48].hud_mode==3)
    assert(stat.events[48].gauge==0 and stat.events[48].ability==stat.latest.ability)
    mod.input.edge.driver=nil
    sdk.get_native_singleton=getNative;sdk.call_native_func=callNative;sdk.find_type_definition=find
    hunterObj.call=original
    anim.release()
    local own,shared=true,false
    local failStart,refuse,failStop=false,false,false
    local log={}
    anim.provide_common({ready=function()return true end,set_enabled=function(id,on,res)
        assert(not own or id=="wp10")
        assert(res.retract=="it5104_0000_0_002" and res.bank:find("it5104") and res.loop:find("Loop"))
        if on and failStart or not on and failStop then return false end
        shared=on;log[#log+1]="common:"..tostring(on);return true
    end})
    anim.register("wp01",{ready=function()return true end,set_enabled=function(id,on,res)
        assert(id=="wp01" and not shared and res==nil)
        if refuse then return false end
        own=on;log[#log+1]="private:"..tostring(on);return true
    end})
    anim.select("wp10");assert(shared and st.effective=="common")
    anim.select("wp01");assert(not shared and own and #log==2)
    assert(anim.prefer("wp01","common"))
    anim.select("wp01");anim.select("wp01")
    assert(shared and not own and #log==4)
    assert(anim.prefer("wp01","auto"));anim.select("wp01")
    assert(own and not shared and #log==6)
    anim.prefer("wp01","common");refuse=true;anim.select("wp01")
    assert(st.state=="disable_refused" and own and not shared)
    refuse=false;failStart=true;anim.release();anim.select("wp01")
    assert(st.state=="common_failed" and own and not shared)
    failStart=false;anim.release();anim.select("wp01")
    failStop=true;anim.select("wp03")
    assert(st.state=="stop_failed" and shared and not own)
    failStop=false;assert(anim.release() and own and not shared)
    assert(ability._GaugeValue==0 and ability._BoostCondition==1)
end
