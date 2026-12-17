-- Keyboard neutral restart. Reuse the engine's gesture and payment callback.
-- No input injection, second ledger or fallback charge on a missing pose.
do
    local driver=mod.driver115
    local function live(o)
        return o and sdk.is_managed_object and sdk.is_managed_object(o)==true
    end
    local function same(a,b)
        return live(a) and live(b) and mod.same(a,b)
    end
    local function owner(h,w)
        local host=mod.wb14
        return host and host.active_plugin==host.weapons[9] and host.active_plugin
            and host.active_plugin.engine==mod and same(h,mod.cache.hunter)
            and same(h,host.cache.hunter) and same(w,host.cache.handling)
            and same(mod.cache.go,host.cache.go) and h:call("get_IsMaster")==true
            and h:call("get_WeaponType")==9 and same(h:call("get_WeaponHandling"),w)
    end
    local function has_slot(m,slot)
        if not live(m) or type(slot)~="number" or slot%1~=0 or slot<0 or slot>17 then return false end
        local ok,n=pcall(m.call,m,"getLayerCount")
        return ok and type(n)=="number" and n%1==0 and n>slot
    end
    function driver.key_ready(h,w)
        local host,b=mod.wb14,mod.boost
        return owner(h,w) and not host.boost.in_tent and not host.boost.paused
            and b.current_state and not b.current_state.no_draw and not b.paused
            and h:call("get_IsUserControl")==true and h:call("get_IsInAllTent")==false
            and not b.area_blocked(h,b.current_state.category==0) and has_slot(mod.cache.motion,0)
    end
    function driver.key_slot(s,m,slot)
        return not s.g_restart or (owner(s.hunter,s.handling) and same(m,mod.cache.motion)
            and has_slot(m,slot))
    end
    function driver.key_owner(s)
        if not s.g_restart then return true end
        if not owner(s.hunter,s.handling) then return false end
        if not s.layer then return s.pending==true end
        local slot=0
        if s.upper then
            slot=s.record and s.record.upper_slot
            if type(slot)~="number" or slot<13 or slot>17 then return false end
        end
        local m=mod.cache.motion
        if not live(s.layer) or not has_slot(m,slot) then return false end
        return same(s.layer,m:call("getLayer",slot))
    end
    function driver.key_confirm(s)
        if not s.g_restart then return true end
        local b=mod.boost
        return driver.key_ready(s.hunter,s.handling) and driver.key_owner(s)
            and b.state.serial==s.boost_serial and b.can_start() and b.available()
            and b.neutral_state(b.current_state) and (b.current_state.category==0)==s.stowed
            and s.hunter:call("get_IsWeaponOn")== (not s.stowed)
            and s.handling:call("get_Mode")==s.mode
    end
end
