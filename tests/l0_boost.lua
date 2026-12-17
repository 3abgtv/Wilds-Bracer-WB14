-- Exercise L0's update scopes and receipts on the public autorun entry.
-- No adapter is present in the shipped package. Only this fixture supplies one.
do
    local ability={_GaugeValue=531.5,_BoostCondition=0,_IsDisabled=false,
        _BoostInputDecidedTimer=-1,_IsExecutedBoostOnInAction=false}
    local address=850
    function ability:get_address() return address end
    function ability:get_field(k) return self[k] end
    local param={_ConsumptionAmount=157,_BoostTime=18}
    function param:get_address() return 852 end
    function param:get_field(k) return self[k] end
    ability._Param=param
    local status={_AscendanceBoostAbility=ability}
    function status:get_address() return 851 end
    function status:get_field(k) return self[k] end
    local call=hunterObj.call
    function hunterObj:call(k,...)
        if k=="get_HunterStatus" then return status end
        return call(self,k,...)
    end
    local pause=false
    function pmObj:get_field(k) if k=="_IsCurrentFramePause" then return pause end end
    inTentFlag=false
    tick(20,.12)
    local b,f,st=mod.boost,mod.frame,mod.stats.boost
    local function step(dt) tick(1,dt or .016) end
    local function switch(id) wpType=id;step();step();assert(mod.active_plugin.wp_type==id) end
    local function expect(reason,ok,value)
        assert(not ok and value==reason,tostring(value).." instead of "..reason)
    end
    local g,z=0x47,0x5A
    assert(f.index>0 and f.continuous and st.activations==0)
    local prev=b.current()
    assert(not prev.active and prev.gauge==531.5 and prev.serial==nil and prev.remaining==nil)
    assert(prev.parameters.duration==18 and prev.parameters.cost==157)
    prev.parameters.cost=999;prev.gauge=0
    assert(b.current().parameters.cost==157 and b.current().gauge==531.5)
    ability._GaugeValue=461.25
    step()
    assert(f.index==prev.frame_index+1 and b.current().gauge==461.25 and f.continuous)
    expect("stale_frame",b.request("boost",prev.frame_index))

    switch(3)
    weaponDrawn=false
    keyState[z]=true;step()
    expect("native_owner",b.request("driver",f.index))
    assert(st.requests==0 and not mod.input.buf and not mod.weapons[3].engine)
    keyState[z]=false;step()
    assert(not pcall(mod.native2.register_boost_adapter,"wp03",{}))
    ability._BoostCondition=1;ability._GaugeValue=304.25
    step()
    assert(b.is_active() and b.serial==1 and b.current().transition=="activated")
    ability._GaugeValue=315.5;ability._AcceptedHitCount=1
    keyState[g]=true;tick(4,.016);keyState[g]=false;step()
    assert(st.requests==0 and b.serial==1 and st.activations==1)
    -- An isolated drop while active cannot prove a restart.
    local epoch=f.epoch
    ability._GaugeValue=158.5;step()
    assert(b.is_active() and not b.serial and not f.continuous and f.epoch>epoch)
    assert(b.current().transition=="uncertain" and st.uncertain==1 and st.restarts==0)
    step();assert(f.continuous and not b.serial)
    ability._BoostCondition=0;step()
    assert(not b.is_active() and b.current().transition=="ended")
    switch(9)
    keyState[g]=true;tick(4,.016)
    assert(st.requests==1 and st.submitted==0 and st.last_request.result=="unavailable")
    assert(not b.is_active() and ability._GaugeValue==158.5 and not b.serial)
    keyState[g]=false;step()
    expect("no_edge",b.request("boost",f.index))
    keyState[g]=true;keyState[z]=true;step()
    assert(st.requests==2 and st.last_request.kind=="driver" and b.current().request=="unavailable")
    expect("duplicate",b.request("driver",f.index))
    keyState[g]=false;keyState[z]=false;step()

    -- The simulation reports authoritative IDs independently of request return values.
    local calls,receipt,submitResult=0,50,true
    local adapter={
        activation_id=function(row) assert(row.weapon=="wp10");return receipt end,
        submit=function(kind,row)
            calls=calls+1
            assert(row.weapon=="wp10" and row.frame_index==f.index)
            expect("duplicate",b.request(kind,row.frame_index))
            row.gauge=0;row.parameters.cost=0
            if submitResult=="error" then error("simulated failure") end
            return submitResult
        end
    }
    mod.native2.register_boost_adapter("wp10",adapter)
    assert(not pcall(mod.native2.register_boost_adapter,"wp10",adapter))
    assert(not pcall(mod.native2.register_boost_adapter,"wp03",adapter))
    switch(10)
    keyState[g]=true;tick(4,.016)
    assert(calls==1 and st.submitted==1 and not b.is_active() and st.activations==1)
    assert(b.current().parameters.cost==157 and b.current().gauge==158.5)
    keyState[g]=false;step()
    ability._BoostCondition=1;step()
    assert(b.serial==2 and st.restarts==0 and b.current().transition=="activated")
    keyState[g]=true;step()
    assert(b.current().awaiting_receipt and st.last_request.result=="unconfirmed" and calls==1)
    keyState[g]=false;step()
    receipt=51;step()
    assert(not b.current().awaiting_receipt and b.serial==2 and st.restarts==0)
    -- Low balance, refusal and exceptions cannot restart or deduct.
    ability._GaugeValue=1
    submitResult=false
    keyState[g]=true;step()
    assert(calls==2 and st.last_request.result=="rejected" and b.serial==2)
    keyState[g]=false;step()
    submitResult="error";keyState[z]=true;step()
    assert(calls==3 and st.last_request.result=="adapter_error" and ability._GaugeValue==1)
    keyState[z]=false;step()
    submitResult=true;ability._GaugeValue=450
    padState[28]=true;padState[12]=true;tick(4,.016)
    assert(calls==4 and b.serial==2 and st.submitted==2)
    receipt=52;step()
    assert(b.serial==3 and st.restarts==1 and b.current().transition=="restarted")
    tick(3,.016)
    assert(b.serial==3 and calls==4 and st.restarts==1)
    padState[28]=false;padState[12]=false;step()
    receipt=51;step()
    assert(not b.serial and not f.continuous and not b.current().activation_id)
    receipt=52;step()
    assert(not b.serial and st.restarts==1 and b.current().transition=="uncertain")
    step()
    receipt=54;step()
    assert(not b.serial and not f.continuous and st.restarts==1)
    receipt=nil;step()
    keyState[g]=true;step()
    assert(calls==4 and st.last_request.result=="unconfirmed")
    keyState[g]=false;receipt=55;step()
    local count=st.activations
    local function resume()
        step()
        assert(b.current().transition=="attached" and not f.continuous and not b.serial)
        step()
        assert(f.continuous and st.activations==count and b.is_active())
    end
    pause=true;step()
    expect("paused",b.current());expect("paused",b.request("boost",f.index))
    keyState[g]=true;pause=false;resume()
    assert(calls==4)
    keyState[g]=false;step()
    mod.ui.open();step();expect("menu",b.current())
    assert(st.last_activation==3 and st.last_request.result=="unconfirmed" and not b.serial)
    mod.ui.close();resume()
    inTentFlag=true;step();expect("tent",b.current())
    inTentFlag=false;resume()
    ability._IsDisabled=true;step();assert(not b.current() and not b.is_active())
    ability._IsDisabled=false;resume()
    ability._BoostCondition=9;step();expect("incomplete",b.current())
    ability._BoostCondition=1;resume()
    status._AscendanceBoostAbility=nil;step();expect("unavailable",b.current())
    status._AscendanceBoostAbility=ability;resume()
    address=853;resume()
    step(.3);assert(not f.continuous and not b.serial)
    local gap=f.index
    isMasterFlag=false;tick(3,.016)
    assert(not b.current() and not mod.active_plugin and f.index==gap+3)
    isMasterFlag=true;resume()
    local last=f.index
    wpType=9
    assert(not b.current())
    step()
    expect("stale_frame",b.request("boost",last))
    assert(not st.last_request and not st.last_activation)
    assert(not f.continuous and not b.serial and st.activations==count)
    assert(mod.stats.errors==0 and mod.input.stats.queued==0 and next(hooks)==nil)
    assert(ability._GaugeValue==450 and ability._BoostCondition==1 and param._ConsumptionAmount==157)
    resetCb();assert(not mod.alive and not b.current() and not b.serial)
end
