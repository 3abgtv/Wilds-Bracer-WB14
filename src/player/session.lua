-- A session belongs to one local hunter, body, handling object and weapon.
-- Switch and error paths both invalidate commands before activating a successor.
do
    local stats={swaps=0,active_wp=-1,active_name="None",generation=0}
    mod.stats.player=stats
    mod.weapons={}
    mod.cache={}
    local function live(o)
        if not o or not sdk.is_managed_object then return false end
        local ok,valid=pcall(sdk.is_managed_object,o)
        return ok and valid==true
    end
    local function same(a,b)
        return live(a) and live(b) and mod.same(a,b)
    end
    mod.live=live
    -- List<T> and System.Array can shrink while a bank is being released.
    -- Check the current length at the read site, not just at loop entry.
    function mod.checked_item(list,index,length)
        if not live(list) or not mod.valid(index) or index<0 or index%1~=0 then return nil end
        local n
        if length=="get_size" then n=list:get_size()
        elseif length=="get_Length" or length=="get_Count" then n=list:call(length)
        else return nil end
        if not mod.valid(n) or n%1~=0 or index>=n or not live(list) then return nil end
        if length=="get_Count" then return list:call("get_Item",index) end
        return list:get_element(index)
    end
    -- Every Charge Blade layer request, including the original driver's
    -- non-restart paths, is routed through this same bounds check.
    function mod.checked_layer(m,slot)
        if not live(m) or not mod.valid(slot) or slot<0 or slot%1~=0 then return nil end
        local ok,count=pcall(m.call,m,"getLayerCount")
        if not ok or not mod.valid(count) or count%1~=0 or slot>=count then return nil end
        local layer=m:call("getLayer",slot)
        if live(layer) then return layer end
    end
    function mod.register_weapon(p)
        assert(type(p)=="table" and type(p.wp_type)=="number" and not mod.weapons[p.wp_type])
        mod.assign_bracer(p)
        mod.weapons[p.wp_type]=p
        if p.install then
            local ok,err=pcall(p.install,mod)
            p._installed=ok and not p.load_failed
            if not ok then mod.fail("install."..p.id,err) end
        end
    end
    local function matches(h)
        local c=mod.cache
        if not mod.active_plugin or not same(c.hunter,h) or not live(c.handling)
            or not live(c.player) or not live(c.go) or not live(c.pm) then return false end
        return h:call("get_IsMaster")==true and h:call("get_IsUserControl")==true
            and same(c.pm:call("getMasterPlayer"),c.player) and same(c.player:call("get_Character"),h)
            and same(c.player:call("get_Object"),c.go) and c.go:call("get_Valid")==true
            and same(h:call("get_WeaponHandling"),c.handling) and h:call("get_WeaponType")==c.wp_type
    end
    function mod.input_weapon_is_current(h)
        local ok,owner=pcall(matches,h)
        return ok and owner==true
    end
    -- Native callbacks can run between the game changing equipment and our
    -- next frame. A cached plugin alone is never permission to touch a hit.
    function mod.owns_glaive(h)
        return mod.alive and mod.cfg.enabled and not stats.leaving
            and mod.cache.wp_type==10 and mod.active_plugin==mod.weapons[10]
            and not mod.boost.paused and not mod.boost.in_tent
            and mod.input_weapon_is_current(h or mod.cache.hunter)
    end
    function mod.is_weapon_drawn(h)
        h=h or mod.cache.hunter
        if not mod.input_weapon_is_current(h) then return false end
        local ok,v=pcall(h.call,h,"get_IsWeaponOn")
        return ok and v==true
    end
    function mod.current_action(h)
        h=h or mod.cache.hunter
        local ctrl=mod.cache.action_ctrl
        if not same(h,mod.cache.hunter) or not live(ctrl) then return nil end
        local ok,act=pcall(ctrl.call,ctrl,"get_CurrentAction")
        if not ok or not live(act) then return nil end
        local cat,idx=-1,-1
        local read,aid=pcall(ctrl.call,ctrl,"get_CurrentActionID")
        if read and aid then
            pcall(function() cat=aid._Category or sdk.get_native_field(aid,sdk.find_type_definition("ace.ACTION_ID"),"_Category") or -1 end)
            pcall(function() idx=aid._Index or sdk.get_native_field(aid,sdk.find_type_definition("ace.ACTION_ID"),"_Index") or -1 end)
        end
        local name=mod.typename(act) or ""
        return act,cat,idx,name:match("([^.]+)$") or name
    end

    local function cleanup(label,fn,...)
        local ok,err=pcall(fn,...)
        if not ok then mod.fail(label,err) end
    end
    function mod.teardown_active(reason)
        local prev=mod.active_plugin
        stats.leaving=true
        stats.generation=stats.generation+1
        mod.command_result.invalidate()
        mod.damage.release()
        mod.input.clear()
        mod.input.last_action_addr=nil;mod.input.last_action_short=nil
        mod.input.self_request_until=0
        mod.dodge_delay.clear()
        if prev then mod.hotkey.release_required=true end
        cleanup("fx.stop",mod.bracer_fx.stop)
        cleanup("arm.release",mod.release_bracer)
        if prev then
            if prev.on_teardown then cleanup("leave."..prev.id,prev.on_teardown,mod,reason) end
            cleanup("detach."..prev.id,mod.motion_banks.detach_owner,prev.id)
        end
        mod.active_plugin=nil
        cleanup("boost.clear",mod.boost.on_weapon_clear,reason)
        cleanup("hud.clear",mod.native_hud.on_weapon_switch)
        cleanup("audio.clear",mod.boost_audio.on_weapon_switch)
        stats.active_wp=-1;stats.active_name="None"
        stats.leaving=false
    end
    local function suspend(h,reason)
        local c=mod.cache
        local keep=same(c.hunter,h)
        if mod.active_plugin or (c.hunter and not keep) then
            mod.boost.leave(mod.active_plugin,keep)
            mod.teardown_active(reason)
        end
        mod.cache=keep and {hunter=h} or {}
        return false
    end
    local function read_player()
        local pm=sdk.get_managed_singleton("app.PlayerManager")
        local p=live(pm) and pm:call("getMasterPlayer")
        local h=live(p) and p:call("get_Character")
        if not live(h) or h:call("get_IsMaster")~=true then return suspend(nil,"no_hunter") end
        if h:call("get_IsUserControl")~=true then return suspend(h,"control_lost") end
        local wp=h:call("get_WeaponType")
        local handling=h:call("get_WeaponHandling")
        local go=p:call("get_Object")
        local ctrl=h:call("get_BaseActionController")
        if not mod.valid(wp) or not live(handling) or not live(go) or go:call("get_Valid")~=true
            or not live(ctrl) then return suspend(h,"loading") end
        local plugin=mod.weapons[wp]
        local motion,layer,weapon
        if wp==10 then
            local typ=sdk.typeof("via.motion.Motion")
            motion=typ and go:call("getComponent(System.Type)",typ)
            if not live(motion) or not same(motion:call("get_GameObject"),go) then return suspend(h,"motion") end
            layer=mod.checked_layer(motion,0)
            if not live(layer) then return suspend(h,"layer") end
            weapon=h:call("get_Weapon")
        end
        if not same(h:call("get_WeaponHandling"),handling) or h:call("get_WeaponType")~=wp
            or not same(p:call("get_Character"),h) or not same(p:call("get_Object"),go) then
            return suspend(h,"changed_during_read")
        end
        local c=mod.cache
        local keep=same(c.hunter,h)
        local changed=not keep or c.wp_type~=wp or not same(c.handling,handling) or not same(c.go,go)
            or (wp==10 and (not same(c.motion,motion) or not same(c.layer,layer)))
        if changed then
            mod.boost.leave(mod.active_plugin,keep)
            mod.teardown_active("weapon_change")
        end
        mod.cache={pm=pm,player=p,hunter=h,go=go,handling=handling,wp_type=wp,action_ctrl=ctrl,
            motion=motion,layer=layer,weapon=weapon}
        if changed then
            stats.swaps=stats.swaps+1
            if plugin and plugin._installed~=false then
                mod.active_plugin=plugin
                stats.active_wp=wp;stats.active_name=plugin.name_zh or plugin.name
                if plugin.on_activate then plugin.on_activate(mod) end
                mod.boost.enter(plugin)
            end
        end
        return mod.active_plugin~=nil
    end
    function mod.sync_player()
        if not sdk.is_managed_object then
            if mod.active_plugin then
                mod.boost.leave(mod.active_plugin,false)
                mod.teardown_active("no_validity_check")
            end
            mod.cache={}
            return false
        end
        local ok,res=pcall(read_player)
        if ok then return res end
        -- Never continue a tick using a partially populated or previous cache.
        mod.fail("read_player",res)
        suspend(nil,"read_error")
        return false
    end
end
