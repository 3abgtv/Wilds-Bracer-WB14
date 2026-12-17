-- MODULE core/player
do
local initialize=(function()
-- 14-weapon plugin registry, single master-hunter snapshot, and clean hot-swap lifecycle.
return function(mod)
    mod.weapons=mod.weapons or {}
    mod.cache=mod.cache or {}
    mod.stats.player={swaps=0,active_wp=-1,active_name="None"}

    function mod.register_weapon(plugin)
        assert(type(plugin)=="table" and type(plugin.wp_type)=="number","Invalid weapon plugin")
        assert(not mod.weapons[plugin.wp_type],"Duplicate weapon type")
        mod.weapons[plugin.wp_type]=plugin
        if plugin.install and not plugin._installed then
            local ok,err=pcall(plugin.install,mod)
            if ok then plugin._installed=true
            else mod.fail("plugin.install["..tostring(plugin.wp_type).."]",err) end
        end
    end

    -- Validate native references before following the observer's ownership chain.
    local function checked(o)
        if not mod.observe_only or type(o)~="userdata" then return o end
        local ok,valid=pcall(sdk.is_managed_object,o)
        if ok and valid==true then return o end
    end
    local function read_handling(hunter)
        hunter=checked(hunter)
        if not hunter then return nil,nil end
        local okM,isMaster=pcall(function() return hunter:call("get_IsMaster") end)
        local okU,isUser=pcall(function() return hunter:call("get_IsUserControl") end)
        if not (okM and isMaster and okU and isUser) then return nil,nil end
        local okW,wpType=pcall(function() return hunter:call("get_WeaponType") end)
        local okH,handling=pcall(function() return hunter:call("get_WeaponHandling") end)
        return (okW and wpType or nil),(okH and checked(handling) or nil)
    end

    local function readable_action_object(o)
        if not o then return false end
        if not mod.observe_only then return true end
        local ok,valid=pcall(sdk.is_managed_object,o)
        return ok and valid==true
    end

    function mod.current_action(hunter)
        local h=hunter or mod.cache.hunter
        if not readable_action_object(h) then return nil,nil,nil,nil end
        local ctrl=mod.cache.action_ctrl
        if not ctrl or not mod.same(h,mod.cache.hunter) then
            local ok,c=pcall(function() return h:call("get_BaseActionController") end)
            ctrl=ok and c or nil
        end
        if not readable_action_object(ctrl) then return nil,nil,nil,nil end
        local okA,act=pcall(function() return ctrl:call("get_CurrentAction") end)
        if not okA or not readable_action_object(act) then return nil,nil,nil,nil end
        local cat,idx=-1,-1
        if not readable_action_object(ctrl) then return nil,nil,nil,nil end
        local okId,aid=pcall(function() return ctrl:call("get_CurrentActionID") end)
        if okId and aid then
            pcall(function() cat=aid._Category or sdk.get_native_field(aid,sdk.find_type_definition("ace.ACTION_ID"),"_Category") or -1 end)
            pcall(function() idx=aid._Index or sdk.get_native_field(aid,sdk.find_type_definition("ace.ACTION_ID"),"_Index") or -1 end)
        end
        if not readable_action_object(act) then return nil,nil,nil,nil end
        local name=mod.typename(act) or ""
        local short=name:match("([^.]+)$") or name
        return act,cat,idx,short
    end

    function mod.is_weapon_drawn(hunter)
        local h=hunter or mod.cache.hunter
        if not h then return false end
        local ok,on=pcall(function() return h:call("get_IsWeaponOn") end)
        return ok and on==true or false
    end

    function mod.input_weapon_is_current(hunter)
        local c=mod.cache
        if not (c.hunter and c.handling and mod.same(c.hunter,hunter)) then return false end
        local wp,hnd=read_handling(hunter)
        if wp==c.wp_type and mod.same(hnd,c.handling) then return true end
        return false
    end

    function mod.teardown_active(reason)
        mod.command_result.invalidate()
        local prev=mod.active_plugin
        if prev then
            if prev.on_teardown then
                pcall(prev.on_teardown,mod,reason or "swap")
            end
            if mod.motion_banks then
                mod.motion_banks.detach_owner(prev.id or ("wp"..tostring(prev.wp_type)))
            end
            mod.active_plugin=nil
        end
        if mod.boost and mod.boost.on_weapon_clear then
            pcall(mod.boost.on_weapon_clear,reason or "swap")
        end
        if mod.native_hud and mod.native_hud.on_weapon_switch then pcall(mod.native_hud.on_weapon_switch) end
        if mod.gauntlet_model and mod.gauntlet_model.on_weapon_switch then pcall(mod.gauntlet_model.on_weapon_switch) end
        if mod.boost_audio and mod.boost_audio.on_weapon_switch then pcall(mod.boost_audio.on_weapon_switch) end
        mod.stats.player.active_wp=-1
        mod.stats.player.active_name="None"
    end

    function mod.sync_player()
        local pm=checked(sdk.get_managed_singleton("app.PlayerManager"))
        local p=pm and checked(pm:call("getMasterPlayer"))
        local hunter=p and checked(p:call("get_Character"))
        local wpType,handling=read_handling(hunter)
        local c=mod.cache
        c.pm=pm

        if not hunter or wpType==nil or (mod.observe_only and not handling) then
            mod.boost.leave(mod.active_plugin,false)
            if mod.active_plugin then mod.teardown_active("no_hunter") end
            mod.cache={}
            return false
        end

        local go=checked(p:call("get_Object"))
        local motType=sdk.typeof("via.motion.Motion")
        local motion=go and motType and checked(go:call("getComponent",motType)) or nil
        -- Observers inspect layer zero locally only after validating the layer count.
        local layer=not mod.observe_only and motion and motion:call("getLayer",0) or nil
        local weapon=hunter:call("get_Weapon")
        local ctrl=hunter:call("get_BaseActionController")

        local changed=(not mod.same(c.hunter,hunter)) or (c.wp_type~=wpType) or (not mod.same(c.handling,handling))
        if changed then
            mod.boost.leave(mod.active_plugin,mod.same(c.hunter,hunter) and c.wp_type~=wpType)
            mod.teardown_active("weapon_change")
            c.hunter=hunter;c.player=p;c.go=go;c.motion=motion;c.layer=layer
            c.weapon=weapon;c.handling=handling;c.wp_type=wpType;c.action_ctrl=ctrl
            mod.stats.player.swaps=mod.stats.player.swaps+1

            local plugin=mod.weapons[wpType]
            if plugin then
                mod.active_plugin=plugin
                mod.stats.player.active_wp=wpType
                mod.stats.player.active_name=plugin.name_zh or plugin.name or ("Wp"..tostring(wpType))
                if plugin.on_activate then
                    local ok,err=pcall(plugin.on_activate,mod)
                    mod.boost.enter(plugin)
                    if not ok then mod.fail("plugin.activate["..tostring(wpType).."]",err) end
                end
            end
        else
            c.player=p;c.go=go;c.motion=motion;c.layer=layer;c.weapon=weapon;c.action_ctrl=ctrl
        end
        return true
    end
end
end)()
initialize(mod)
end
