    -- Player-only extension inside the checked model adapter. Return a fresh
    -- reference on demand, never put an engine handle into the animation state.
    function api.has_provider(p)
        return blocked or owner(p)~=nil
    end
    function api.motion_current(id,key)
        local p=mod.active_plugin
        return lease and lease.key==key and not restoring and not blocked
            and p and p.id==id and authorized(lease,p,true)
    end
    function api.motion_target(id,switched)
        local p,auth=mod.active_plugin,lease
        if not auth or restoring or blocked or owner(p) or p.id~=id or not authorized(auth,p,true) then return end
        if not (mod.alive and mod.cfg.enabled and mod.cfg.gauntlet_model) then return end
        -- Already visible before L0 arrived: defer to its existing owner.
        if not (auth.Enabled or auth.DrawSelf or auth.DrawDefault or switched) then return end
        local b=resolve(false,auth.wp)
        if not b or b.key~=auth.key or not authorized(auth,p,true) then return end
        for _,f in ipairs(flags) do if b.values[f[2]]==false then return end end
        return b.object,b.key
    end
