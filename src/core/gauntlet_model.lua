-- MODULE core/gauntlet_model
do
local initialize=(function()
-- Shared L0 physical Boost Bracer (it5104_0000 + pl_gauntlet EFX) entity controller for local master hunter only.
return function(mod)
    local PFB_PATH="wb_boost/gauntlet/wb14_gauntlet.pfb"
    local MOTBANK_PATH="Motion/Gimmick/ItemModel/it5104_0000/it5104_0000.motbank"
    local EFX_PATHS={
        "Art/VFX/EffectEditor/Player/pl_cm/pl_gauntlet/11_pl_gauntlet_000.efx",
        "Art/VFX/EffectEditor/Player/pl_cm/pl_gauntlet/11_pl_gauntlet_001.efx",
        "Art/VFX/EffectEditor/Player/pl_cm/pl_gauntlet/11_pl_gauntlet_010.efx",
    }
    local JOINT_CANDIDATES={"L_ForearmTwist_HJ_02","L_Forearm","L_Hand"}
    local CLIP_DEPLOY,CLIP_LOOP,CLIP_RETRACT=0,1,2

    local gm={
        ready=false,disabled=false,
        pfb_res=nil,pfb_holder=nil,pfb_obj=nil,motbank_res=nil,motbank_holder=nil,
        owner_hunter=nil,owner_go=nil,
        instance=nil,tr=nil,mesh=nil,motion=nil,layer=nil,efx_mgr=nil,
        attached_joint=nil,visible=false,clip_state=nil,retract_until=nil,
        last_fx_serial=nil,followers={},
        stats={
            state="idle",ready=false,visible=false,
            deploys=0,recoveries=0,efx_plays=0,cleanups=0,joint=nil,error=nil,
        },
    }
    mod.gauntlet_model=gm
    mod.stats.gauntlet_model=gm.stats

    local function is_master_hunter(hunter)
        if not (hunter and mod.cache and mod.same(hunter,mod.cache.hunter)) then return false end
        local okM,isMaster=pcall(function() return hunter:call("get_IsMaster") end)
        return okM and isMaster==true
    end

    local function wanted()
        return mod.alive==true and mod.cfg and mod.cfg.enabled~=false and mod.cfg.gauntlet_model~=false
            and not gm.disabled and mod.active_plugin~=nil
            and mod.cache and mod.cache.go~=nil and is_master_hunter(mod.cache.hunter)
    end

    local function set_entity_visible(show)
        gm.visible=show==true
        gm.stats.visible=gm.visible
        if not gm.instance then return end
        pcall(function() gm.instance:call("set_DrawSelf",gm.visible) end)
        if gm.mesh then
            pcall(function() gm.mesh:call("set_Enabled",gm.visible) end)
            pcall(function() gm.mesh:call("set_DrawDefault",gm.visible) end)
        end
    end

    local function stop_entity_efx()
        gm.followers={};gm.follow_until=nil
        if not gm.efx_mgr then return end
        pcall(function() gm.efx_mgr:call("killAllEffects") end)
        pcall(function() gm.efx_mgr:call("finishAllEffects") end)
    end

    local function play_clip(clipId)
        if not (gm.layer and gm.motbank_attached) then return false end
        local ok=pcall(function()
            gm.layer:call("changeMotion(System.UInt32, System.UInt32, System.Single)",0,clipId,0.0)
        end)
        if ok then gm.clip_state=clipId end
        return ok
    end

    local function play_activation_efx()
        local played=false
        if gm.efx_mgr then
            local okE,res=pcall(function()
                return gm.efx_mgr:call("requestEffectFromFsm",0,1)
            end)
            if okE and res and res~=0 then played=true;gm.stats.fx_source="provider" end
        end
        gm.followers={}
        if not played and mod.vfx_sfx and gm.owner_go and gm.attached_joint then
            for i=1,2 do
                if mod.vfx_sfx.play_efx_joint(EFX_PATHS[i],gm.owner_go,gm.attached_joint,gm.followers) then
                    played=true;gm.stats.fx_source="joint"
                    gm.follow_until=os.clock()+25/60
                end
            end
        end
        if played then
            gm.stats.efx_plays=gm.stats.efx_plays+1
        end
        return played
    end

    local function destroy_instance()
        if gm.instance then
            stop_entity_efx()
            set_entity_visible(false)
            pcall(function()
                local tr=gm.tr or gm.instance:call("get_Transform")
                if tr then pcall(function() tr:call("set_Parent",nil,false) end) end
            end)
            pcall(function() gm.instance:call("destroy",gm.instance) end)
            gm.stats.cleanups=gm.stats.cleanups+1
        end
        gm.instance=nil;gm.tr=nil;gm.mesh=nil;gm.motion=nil;gm.layer=nil;gm.efx_mgr=nil
        gm.motbank_attached=false;gm.attached_joint=nil;gm.clip_state=nil;gm.retract_until=nil
        gm.visible=false;gm.ready=false
        gm.stats.visible=false;gm.stats.ready=false;gm.stats.joint=nil
    end

    function gm.hide(useRetract)
        if not gm.instance then return end
        if useRetract and gm.visible and gm.clip_state~=CLIP_RETRACT then
            if play_clip(CLIP_RETRACT) then
                gm.retract_until=os.clock()+15/60
                return
            end
        end
        stop_entity_efx()
        set_entity_visible(false)
        gm.retract_until=nil
        gm.clip_state=nil
    end

    function gm.stop()
        gm.retract_until=nil
        stop_entity_efx()
        set_entity_visible(false)
        gm.clip_state=nil
        if gm.stats.state=="active" then gm.stats.state="hidden" end
    end

    function gm.on_weapon_switch()
        gm.last_fx_serial=nil
        gm.stop()
    end

    function gm.release()
        destroy_instance()
        gm.owner_hunter=nil;gm.owner_go=nil
        gm.last_fx_serial=nil
        gm.pfb_res=nil;gm.pfb_holder=nil;gm.pfb_obj=nil
        gm.motbank_res=nil;gm.motbank_holder=nil
        gm.stats.state="released"
    end

    local function ensure_preloaded()
        if not (sdk and sdk.create_resource) then return false end
        if not gm.pfb_res then
            local okR,res=pcall(sdk.create_resource,"via.PrefabResource",PFB_PATH)
            if not (okR and res) then return false end
            gm.pfb_res=res
            if res.create_holder then
                pcall(function() gm.pfb_holder=res:create_holder("via.PrefabResourceHolder"):add_ref() end)
            end
        end
        if not gm.motbank_res then
            local okM,mres=pcall(sdk.create_resource,"via.motion.MotionBankResource",MOTBANK_PATH)
            if okM and mres then
                gm.motbank_res=mres
                if mres.create_holder then
                    pcall(function() gm.motbank_holder=mres:create_holder("via.motion.MotionBankResourceHolder"):add_ref() end)
                end
            end
        end
        return gm.pfb_res~=nil
    end

    local function attach_to_hunter(hunterGo)
        if not (gm.tr and hunterGo) then return false end
        local okT,htr=pcall(function() return hunterGo:call("get_Transform") end)
        if not (okT and htr) then return false end
        local chosen
        for _,jname in ipairs(JOINT_CANDIDATES) do
            local okJ,j=pcall(function() return htr:call("getJointByName(System.String)",jname) end)
            if okJ and j then chosen=jname; break end
        end
        if not chosen then return false end
        local ok,bound=pcall(function()
            if gm.tr:call("set_Parent",htr,false)==false then return false end
            return gm.tr:call("set_ParentJoint",chosen)~=false
        end)
        if not ok or not bound then return false end
        gm.attached_joint=chosen
        gm.stats.joint=chosen
        return true
    end

    local function bind_instance_components()
        if not gm.instance then return false end
        pcall(function() gm.tr=gm.instance:call("get_Transform") end)
        if sdk.typeof then
            pcall(function() gm.mesh=gm.instance:call("getComponent(System.Type)",sdk.typeof("via.render.Mesh")) end)
            pcall(function() gm.motion=gm.instance:call("getComponent(System.Type)",sdk.typeof("via.motion.Motion")) end)
            pcall(function() gm.efx_mgr=gm.instance:call("getComponent(System.Type)",sdk.typeof("via.effect.script.ObjectEffectManager2")) end)
        end
        if gm.motion then
            pcall(function() gm.layer=gm.motion:call("getLayer",0) end)
            if gm.motbank_holder and sdk.create_instance then
                pcall(function()
                    local db=sdk.create_instance("via.motion.DynamicMotionBank"):add_ref()
                    if db then
                        db:call("set_MotionBank",gm.motbank_holder)
                        local cnt=gm.motion:call("getDynamicMotionBankCount") or 0
                        gm.motion:call("setDynamicMotionBankCount",cnt+1)
                        gm.motion:call("setDynamicMotionBank",cnt,db)
                        gm.motbank_attached=true
                    end
                end)
            end
        end
        return gm.tr~=nil and gm.mesh~=nil
    end

    function gm.prepare(hunter,go)
        if not wanted() then return false end
        local targetHunter=hunter or (mod.cache and mod.cache.hunter)
        local targetGo=go or (mod.cache and mod.cache.go)
        if not (is_master_hunter(targetHunter) and targetGo) then return false end

        if (gm.owner_hunter and not mod.same(gm.owner_hunter,targetHunter))
            or (gm.owner_go and not mod.same(gm.owner_go,targetGo)) then
            destroy_instance()
            gm.last_fx_serial=nil
        end

        gm.owner_hunter=targetHunter
        gm.owner_go=targetGo

        if gm.instance and gm.ready then return true end
        if gm.retry and os.clock()<gm.retry then return false end
        gm.retry=os.clock()+0.5
        if not ensure_preloaded() then
            gm.stats.state="missing_resource"
            return false
        end

        if not gm.instance then
            local pos=Vector3f and Vector3f.new and Vector3f.new(0,0,0) or {x=0,y=0,z=0}
            local inst=nil
            if gm.pfb_holder and sdk.create_instance then
                local okP,pobj=pcall(function() return sdk.create_instance("via.Prefab"):add_ref() end)
                if okP and pobj then
                    gm.pfb_obj=pobj
                    pcall(function() pobj:call("set_Resource",gm.pfb_holder) end)
                    pcall(function() pobj:call("set_Standby",true) end)
                    local ok1,i1=pcall(function() return pobj:call("instantiate(via.vec3)",pos) end)
                    if ok1 and i1 then inst=i1
                    else
                        local ok2,i2=pcall(function() return pobj:call("instantiate",pos) end)
                        if ok2 and i2 then inst=i2 end
                    end
                end
            end
            if not inst and gm.pfb_res and gm.pfb_res.instantiate then
                local okI,i3=pcall(function() return gm.pfb_res:instantiate(pos) end)
                if okI and i3 then inst=i3 end
            end
            if not inst then
                gm.stats.state="instantiate_pending"
                return false
            end
            gm.instance=inst
            if inst.add_ref then pcall(function() inst:add_ref() end) end
            if not bind_instance_components() or not attach_to_hunter(targetGo) then
                destroy_instance()
                gm.stats.state="bind_failed"
                return false
            end
            set_entity_visible(false)
        end

        gm.retry=nil
        gm.ready=true
        gm.stats.ready=true
        gm.stats.state="ready"
        return true
    end

    function gm.sync(now,snap)
        if not wanted() then
            if gm.instance or gm.owner_hunter then
                destroy_instance()
                gm.owner_hunter=nil;gm.owner_go=nil
                gm.last_fx_serial=nil
                gm.stats.state="disabled"
            end
            return
        end
        local ok,err=pcall(function()
            local s=snap or (mod.presentation and mod.presentation.active_state())
            if not s or not is_master_hunter(s.hunter) or not s.go then
                if gm.instance then gm.hide(false) end
                return
            end
            if not gm.prepare(s.hunter,s.go) then return end

            if gm.follow_until then
                if now>=gm.follow_until then gm.followers={};gm.follow_until=nil
                elseif not s.paused then mod.vfx_sfx.follow_joints(gm.followers) end
            end
            local shouldShow=s.visible and (s.active or s.ending) and not s.in_tent
            if shouldShow then
                gm.retract_until=nil
                if not gm.attached_joint then attach_to_hunter(s.go) end
                set_entity_visible(true)
                if gm.last_fx_serial==nil or s.serial>gm.last_fx_serial then
                    gm.last_fx_serial=s.serial
                    gm.deploy_at=now
                    if not play_clip(CLIP_DEPLOY) then play_clip(CLIP_LOOP) end
                    play_activation_efx()
                    gm.stats.deploys=gm.stats.deploys+1
                    gm.stats.state="active_deploy"
                elseif not gm.clip_state or gm.clip_state==CLIP_RETRACT then
                    -- Active recovery after drink/gesture/tent/toggle: restore model + loop WITHOUT replaying ignition EFX
                    play_clip(CLIP_LOOP)
                    gm.stats.recoveries=gm.stats.recoveries+1
                    gm.stats.state="active_recover"
                else
                    -- Transition deploy clip 0 -> loop clip 1 seamlessly once deploy completes
                    if gm.clip_state==CLIP_DEPLOY and gm.layer then
                        local okF,f=pcall(function() return gm.layer:call("get_Frame") end)
                        if (okF and type(f)=="number" and f>=24.0) or (not s.paused and now-gm.deploy_at>0.8) then
                            play_clip(CLIP_LOOP)
                        end
                    end
                    gm.stats.state="active"
                end
            else
                if s.in_tent then
                    gm.stop()
                    gm.stats.state="in_tent"
                elseif gm.retract_until then
                    if now>=gm.retract_until then
                        gm.retract_until=nil
                        stop_entity_efx()
                        set_entity_visible(false)
                        gm.clip_state=nil
                        gm.stats.state="hidden"
                    end
                elseif gm.visible then
                    gm.hide(true)
                    gm.stats.state=gm.retract_until and "retracting" or "hidden"
                else
                    gm.stats.state="ready"
                end
            end
        end)
        if not ok then
            gm.stats.error=tostring(err)
            gm.stats.state="failed"
            gm.disabled=true
            destroy_instance()
            if mod.fail then mod.fail("gauntlet_model",err) end
        end
    end
end
end)()
initialize(mod)
end
