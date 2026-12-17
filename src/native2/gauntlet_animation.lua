-- Select ONLY the bracer's animation source. The weapon owns all its moves.
-- A provider must confirm each enable/disable. Unmanaged native clips stay on.
do
    local api={}
    mod.native2.animation=api
    local st={state="idle",effective="none"}
    mod.stats.native2.animation=st
    local registry,common={},nil
    -- The animation provider receives a fresh resource description, never a
    -- second prefab or a second motion bank attached by the manager.
    function api.resources()
        return {
            bank="Motion/Gimmick/ItemModel/it5104_0000/it5104_0000.motbank",
            deploy="it5104_0000_0_000",loop="it5104_0000_0_001_Loop",
            retract="it5104_0000_0_002"
        }
    end
    local active,activeId
    local file="wb14_native2_animation.json"
    local prefs={}
    local loaded=false
    local function load_preferences()
        if loaded then return end
        loaded=true
        local ok,saved=pcall(json and json.load_file,file)
        if ok and type(saved)=="table" then
            for id,choice in pairs(saved) do
                if type(id)=="string" and id:match("^wp%d%d$") and choice=="common" then
                    prefs[id]=choice
                end
            end
        end
    end
    -- The observer SDK exposes preferences before a weapon registers. In the
    -- player, only switchable providers need to read this optional file.
    if not mod.bracer_profiles then load_preferences() end
    local function provider(value)
        return type(value)=="table" and type(value.ready)=="function"
            and type(value.set_enabled)=="function"
    end
    function api.register(id,own)
        -- false = explicitly lacks a clip, true = built-in clip without a switch
        assert(id:match("^wp%d%d$") and registry[id]==nil,"invalid or duplicate weapon")
        assert(type(own)=="boolean" or provider(own),"missing animation capability")
        registry[id]=own
    end
    function api.provide_common(adapter)
        assert(not common and provider(adapter),"invalid or duplicate common animation provider")
        common=adapter
    end
    function api.preference(id)
        if provider(registry[id]) then load_preferences() end
        return prefs[id] or "auto"
    end
    function api.prefer(id,choice)
        if registry[id]==nil or (choice~="common" and choice~="auto") then return false end
        load_preferences()
        local prev=prefs[id]
        prefs[id]=choice=="common" and choice or nil
        local wrote,result=pcall(json and json.dump_file,file,prefs)
        if not wrote or result==false then prefs[id]=prev;return false end
        return true
    end
    local function ready(adapter,id)
        if not adapter or adapter==true then return false end
        local success,value=pcall(adapter.ready,id)
        return success and value==true
    end
    local function enable(adapter,id,on)
        local success,value=pcall(adapter.set_enabled,id,on,adapter==common and api.resources() or nil)
        return success and value==true
    end
    local function report(state,effective)
        st.state=state;st.effective=effective;mod.status_dirty=true
    end
    function api.release()
        if active then
            if not enable(common,activeId,false) then
                report("stop_failed","unknown");return false
            end
            active=nil
        end
        if activeId and registry[activeId] then
            if not enable(registry[activeId],activeId,true) then
                report("restore_failed","unknown");return false
            end
        end
        activeId=nil;st.weapon=nil;st.preference=nil;report("idle","none")
        return true
    end
    function api.select(id)
        if st.effective=="unknown" then return end
        local own=id and registry[id]
        if not id and not st.weapon then return end
        if st.weapon==id and st.preference==api.preference(id) then
            if st.state~="common_unavailable" or not ready(common,id) then return end
        end
        if not api.release() then return end
        if own==nil then return end
        st.weapon=id;st.preference=api.preference(id)
        if own and st.preference=="auto" then report("default","weapon");return end
        if own==true then report("no_native_switch","weapon");return end
        if not ready(common,id) then report("common_unavailable",own and "weapon" or "none");return end
        if own and (not ready(own,id) or not enable(own,id,false)) then
            report("disable_refused","weapon");return
        end
        activeId=id
        if enable(common,id,true) then
            active=true;report("selected","common");return
        end
        -- No second source until the first one is confirmed stopped.
        active=true
        if api.release() then
            st.weapon=id;st.preference=api.preference(id)
            report("common_failed",own and "weapon" or "none")
        end
    end
    function api.draw(id)
        if not id or registry[id]==nil then return end
        local zh=mod.cfg.language~="en"
        local own=registry[id]
        if own and (not mod.bracer_profiles or provider(own)) then
            local title=zh and "关闭武器自带护腕动画，改用 L0 通用动画" or "Replace weapon bracer animation with L0"
            local changed,value=imgui.checkbox(title.."###WB14_ArmSource_"..id,api.preference(id)=="common")
            if changed then
                st.save_error=not api.prefer(id,value and "common" or "auto")
            end
        end
        if st.save_error then imgui.text(zh and "偏好未保存" or "Preference not saved") end
        if st.weapon~=id then return end
        local labels=zh and {weapon="武器自带",common="L0 通用",none="未接入",unknown="切换失败"}
            or {weapon="Weapon",common="L0",none="Unavailable",unknown="Switch failed"}
        imgui.text((zh and "当前护腕动画  " or "Bracer animation  ")..labels[st.effective])
        if st.state=="no_native_switch" or st.state=="common_unavailable" then
            imgui.text(zh and "尚无可验证的切换接口，保持当前动画。" or "Animation unchanged until switching is supported.")
        elseif st.state~="default" and st.state~="selected" and st.state~="idle" then
            imgui.text((zh and "动画切换状态  " or "Switch status  ")..st.state)
        end
    end
end
