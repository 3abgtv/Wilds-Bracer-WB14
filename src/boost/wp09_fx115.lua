-- Shield-only fallback for a direct start without the 1.15 gauntlet.
-- All scene objects are reacquired inside the existing HunterEffect callback.
-- The only retained native handles are private resources, lists and results.
do
    local fx={}
    mod.bracer_fx=fx
    local st={state="idle",plays=0,bursts=0,stops=0,rejects=0,requests=0,callbacks=0}
    mod.stats.bracer_fx=st
    local folder="Art/VFX/EffectEditor/Player/pl_cm/pl_gauntlet/11_pl_gauntlet_"
    local method="requestEffect(System.Collections.Generic.IEnumerable`1<via.effect.script.EPVStandardData.Element>, via.vec3, via.Quaternion, via.GameObject, System.String, via.effect.script.EffectManager.WwiseTriggerInfo)"
    local arm="L_ForearmTwist_HJ_02"
    local elementType="via.effect.script.EPVStandardData.Element"
    local holderType="via.effect.EffectResourceHolder"
    local containerType="via.effect.script.CreatedEffectContainer"
    local session,blocked,last
    local resources={}
    local nonce=0
    local function valid(o,kind)
        return o and sdk.is_managed_object and sdk.is_managed_object(o)==true
            and (not kind or mod.typename(o)==kind)
    end
    local function id(o)
        if not valid(o) then return end
        local key=mod.address(o)
        if mod.valid(key) and key>0 then return key end
    end
    local function same(a,b)
        local key=id(a)
        return key~=nil and key==id(b)
    end
    local function report(state)
        if st.state~=state then st.state=state;mod.status_dirty=true end
    end
    local function sole(list,expected)
        if not valid(list) or list:call("get_Count")~=1 then return false end
        local item=list:call("get_Item",0)
        return valid(item,elementType) and id(item)==expected
    end
    local function owned(unit)
        local c=unit.container
        return valid(c,containerType) and unit.id and id(c)==unit.id
            and sole(c:call("getEPVDataElement"),unit.element_id)
    end
    local function release(unit)
        if not (unit and unit.container) then return end
        local ok,done=pcall(function()
            if owned(unit) then return unit.container:call("killAll()")~=false end
            return false
        end)
        if ok and done then st.stops=st.stops+1 else st.rejects=st.rejects+1 end
        unit.container=nil
    end
    local function stop(reason)
        local old=session
        session=nil
        if old then release(old.flash);release(old.loop) end
        st.count=nil
        report(blocked and "fault" or reason)
    end
    function fx.stop()
        if session then stop("idle") end
    end
    local function fault(err)
        st.error=tostring(err);blocked=true;stop("fault")
    end
    local function allowed(cb)
        local p=mod.active_plugin
        return mod.alive and mod.cfg.enabled and mod.cfg.gauntlet_model and p and p.id=="wp09"
            and p==mod.weapons[9] and p.engine==cb and cb.alive and cb.cfg.enabled and cb.cfg.boost_flame
            and not p.bracer_effect and not cb.bracer_effect and not mod.bracer_model.has_provider(p)
            and not mod.boost.in_tent and cb.boost.state.phase=="active" and cb.boost.state.remaining>0
    end
    local function begin(cb,r)
        local now=os.clock()
        if not r or not allowed(cb) or cb.boost.paused or mod.boost.paused
            or not mod.valid(r.serial) or r.serial<=0 or r.serial~=cb.boost.state.serial
            or not mod.valid(r.time) or now<r.time or now-r.time>=.5 then return end
        local h,body,hand=id(r.hunter),id(r.go),id(mod.cache.handling)
        if not h or not body or not hand or h~=id(mod.cache.hunter) or h~=id(cb.cache.hunter)
            or body~=id(mod.cache.go) or body~=id(cb.cache.go) then return end
        local key=table.concat({h,body,hand,r.serial},"/")
        if last==key then return end
        stop("checking")
        nonce=nonce+1;last=key
        session={nonce=nonce,hunter=h,body=body,weapon=hand,serial=r.serial,start=r.time,next=now}
        st.serial=r.serial;st.gesture=r.gesture==true;st.frame=r.frame;st.mount=nil
        st.loop_asset=nil;st.burst_asset=nil;st.copied_holder=nil;st.verified=nil
    end
    function fx.ignite(cb,receipt)
        if not blocked and receipt then
            local ok,err=pcall(begin,cb,receipt)
            if not ok then fault(err) end
        end
    end
    local function current(cb,s)
        return allowed(cb) and cb.boost.state.serial==s.serial and not cb.flame.disabled
            and id(mod.cache.hunter)==s.hunter and id(cb.cache.hunter)==s.hunter
            and id(mod.cache.go)==s.body and id(cb.cache.go)==s.body and id(mod.cache.handling)==s.weapon
    end
    function fx.maintain(cb)
        if not session then return end
        local ok,eligible=pcall(current,cb,session)
        if not ok then fault(eligible)
        elseif not eligible then stop("released")
        elseif not session.key and os.clock()-session.start>=.5 then stop("no_callback") end
    end
    function fx.pending()
        return session~=nil and os.clock()>=session.next
    end
    function fx.capture(h)
        if not fx.pending() then return end
        local ok,key=pcall(id,h)
        if ok and key==session.hunter then return session.nonce end
    end
    local function source(cb,s)
        if not allowed(cb) or cb.boost.state.serial~=s.serial then return nil,"not_owner" end
        local pm=sdk.get_managed_singleton("app.PlayerManager")
        if not valid(pm) or pm:get_field("_IsCurrentFramePause")~=false then return nil,"paused" end
        local player=pm:call("getMasterPlayer")
        local h=valid(player) and player:call("get_Character")
        if id(h)~=s.hunter or not same(h,mod.cache.hunter) or not same(h,cb.cache.hunter)
            or h:call("get_IsMaster")~=true or h:call("get_IsUserControl")~=true
            or h:call("get_WeaponType")~=9 or h:call("get_IsInAllTent")~=false then return nil,"hunter" end
        local body=player:call("get_Object")
        if not valid(body,"via.GameObject") or body:call("get_Valid")~=true
            or id(body)~=s.body or not same(body,mod.cache.go) or not same(body,cb.cache.go) then return nil,"body" end
        local action=cb.boost.current_state
        if action and (not same(action.hunter,h) or not same(action.go,body)) then return nil,"action_changed" end
        local w=h:call("get_WeaponHandling")
        if id(w)~=s.weapon or not same(w,mod.cache.handling) then return nil,"equipment" end
        local status=h:call("get_HunterStatus")
        local a=valid(status) and status:get_field("_AscendanceBoostAbility")
        if not valid(a,"app.AscendanceLongSword.cHunterBoostAbility") or not id(a)
            or a:get_field("_BoostCondition")~=0 or a:get_field("_IsDisabled")~=false
            or a:get_field("_BoostGauntletEffectContainer") then return nil,"native_owner" end
        -- Existing or ambiguous model ownership wins. Do not attach 000 to a
        -- hunter skeleton. Its four required mesh-local joints are absent.
        if a:get_field("_GauntletObject") then st.mount="model";return nil,"existing_model" end
        if a:get_field("_GauntletSlinger") then st.mount="slinger";return nil,"existing_mount" end
        st.mount="forearm"
        local tr=body:call("get_Transform")
        if not valid(tr,"via.Transform") or not id(tr) then return nil,"transform" end
        for _,name in ipairs({arm,"Spine_1","COG"}) do
            local joint=tr:call("getJointByName(System.String)",name)
            if not valid(joint,"via.Joint") then return nil,"missing_joint_"..name end
        end
        local effect=h:get_field("_HunterEffect")
        local oem=valid(effect) and effect:get_field("_OEM2")
        local provider=valid(oem) and oem:get_field("StandardProvider")
        if not valid(provider,"via.effect.script.EPVStandard") or not id(provider) then return nil,"provider" end
        return {provider=provider,body=body,key=table.concat({id(a),id(tr),id(provider)},"/")}
    end
    local function vector(x,y,z)
        local v=ValueType.new(assert(sdk.find_type_definition("via.vec3")))
        v:set_field("x",x);v:set_field("y",y);v:set_field("z",z)
        return v
    end
    local function create(kind)
        local obj=sdk.create_instance(kind)
        assert(valid(obj),"missing private instance")
        obj=obj:add_ref()
        obj:call(".ctor()")
        return obj
    end
    local function expected(holder,asset)
        if not valid(holder,holderType) then return false end
        local path=holder:call("get_ResourcePath")
        if type(path)~="string" then return false end
        local norm=path:lower():gsub("\\","/"):gsub("^natives/stm/",""):gsub("%.efx%.5571972$",".efx")
        return norm==(folder..asset..".efx"):lower()
    end
    local function prepare(cb,asset)
        assert(asset=="001" or asset=="020")
        local res=resources[asset]
        if not res then
            local uri=folder..asset..".efx"
            local native=assert(sdk.create_resource("via.effect.EffectResource",uri),"missing effect"):add_ref()
            local holder=native:create_holder(holderType)
            assert(valid(holder,holderType),"invalid source holder")
            res={native=native,holder=holder:add_ref()}
            resources[asset]=res
        end
        assert(expected(res.holder,asset),"wrong source effect")
        local el=create(elementType)
        assert(valid(el,elementType) and id(el),"invalid private element")
        el:call("setResourcesCount(System.UInt64)",1)
        assert(el:call("getResourcesCount")==1,"missing resource slot")
        el:call("setResources(System.UInt64, via.effect.EffectResourceHolder)",0,res.holder)
        assert(el:call("getResourcesCount")==1,"resource slot changed")
        local relation=cb.bind_enum("via.effect.script.EPVDataBase.EffectRelationType","FollowParent")
        assert(mod.valid(relation),"no parent relation")
        local props={RelationType=relation,ParentDegree=0,RelationChildId=-1,Scale=vector(1,1,1),
            Offset=vector(0,0,0),LifeFrame=-1.0,LoopFrame=0,UnparentFrame=-1.0,DelayFrame=0.0,
            EffectCache=false,IgnoreEffectCache=true,TriggerId=0xFFFFFFFF,StopTriggerId=0xFFFFFFFF,
            RelationMotionSpeed=false,InitlizationParentScale=false}
        for k,v in pairs(props) do el:set_field(k,v) end
        -- The two color defaults in the original EFX match the authored EPV.
        -- Do not tint the whole container or edit a shared element.
        local groups=create("System.Collections.Generic.List`1<System.String>")
        el:set_field("AssetGroupNameListLv0",groups)
        local list=create("System.Collections.Generic.List`1<via.effect.script.EPVStandardData.Element>")
        list:call("Add",el)
        assert(sole(list,id(el)),"unexpected private list")
        return {element=el,element_id=id(el),list=list,groups=groups,asset=asset}
    end
    local function verify(unit)
        local el,asset=unit.element,unit.asset
        assert(valid(el,elementType) and id(el)==unit.element_id,"lost element")
        assert(sole(unit.list,unit.element_id),"changed private list")
        local input=resources[asset].holder
        assert(expected(input,asset),"lost source holder")
        assert(el:call("getResourcesCount")==1,"invalid resource count")
        local holder=el:call("getResources",0)
        -- setResources may copy a holder. Accept only the exact authored path
        -- in both values after checking the single private slot.
        assert(expected(holder,asset),"unexpected resource readback")
        st.copied_holder=not same(holder,input)
        st.verified=asset
    end
    local function send(cb,s,unit)
        if unit.confirmed then return true end
        if not unit.container then
            assert(valid(unit.element,elementType) and id(unit.element)==unit.element_id,"lost private element")
            if unit.element:call("get_Valid")~=true then return false end
            verify(unit)
            local rotation=ValueType.new(assert(sdk.find_type_definition("via.Quaternion")))
            rotation:set_field("x",0);rotation:set_field("y",0);rotation:set_field("z",0);rotation:set_field("w",1)
            local live=source(cb,s)
            assert(live and live.key==s.key and session==s,"attachment changed")
            unit.element:set_field("Owner",live.body)
            unit.element:set_field("JointName",arm)
            assert(sole(unit.list,unit.element_id) and unit.element:call("getResourcesCount")==1)
            st.requests=st.requests+1
            local c=live.provider:call(method,unit.list,vector(0,0,0),rotation,live.body,arm,nil)
            assert(valid(c,containerType) and id(c),"effect rejected")
            unit.id=id(c)
            unit.container=c:add_ref()
            unit.element=nil;unit.list=nil;unit.groups=nil
            if session~=s then release(unit);error("ownership changed during request") end
            local after=source(cb,s)
            assert(after and after.key==s.key and session==s,"attachment lost after request")
        end
        local c=unit.container
        assert(valid(c,containerType) and id(c)==unit.id,"container lost")
        if c:get_field("IsReadyResource")~=true then return false end
        assert(owned(unit),"unverified private container")
        unit.confirmed=true
        if unit.asset=="020" then st.bursts=st.bursts+1 else st.plays=st.plays+1 end
        mod.status_dirty=true
        return true
    end
    local function update(cb,s)
        if cb.boost.paused or mod.boost.paused then return end
        local now=os.clock()
        if now<s.next then return end
        local live,reason=source(cb,s)
        if not live then stop(reason);return end
        if not s.key then s.key=live.key;report("checking_again");return end
        if live.key~=s.key then stop("replaced");return end
        if not s.loop then
            if now-s.start>=.5 then stop("late_receipt");return end
            cb.bind_method("via.effect.script.EPVStandard",method)
            cb.bind_method(elementType,"getResourcesCount")
            cb.bind_method(containerType,"getEPVDataElement")
            s.loop=prepare(cb,"001")
            s.flash=prepare(cb,"020")
            st.loop_asset="001";st.burst_asset="020"
        end
        if s.flash and not s.flash.container and now-s.start>=.5 then s.flash=nil end
        local ready=send(cb,s,s.loop)
        local pulse=not s.flash or send(cb,s,s.flash)
        if not ready or not pulse then
            assert(now-s.start<2,"effect not ready")
            s.next=now+.05;report("loading");return
        end
        assert(owned(s.loop),"effect replaced")
        local c=s.loop.container
        local count=c:call("getEffectNum")
        st.count=mod.valid(count) and count or nil
        if c:call("get_isFinished")==true then stop("finished")
        elseif st.count and st.count>0 then report("playing")
        else report("unconfirmed") end
        s.next=now+.15
    end
    function fx.post(cb,token)
        if not session or session.nonce~=token or blocked then return end
        st.callbacks=st.callbacks+1
        local ok,err=pcall(update,cb,session)
        if not ok then fault(err) end
    end
end
