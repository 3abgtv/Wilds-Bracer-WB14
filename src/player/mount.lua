    -- Player-only extension inside the checked model adapter. Return a fresh
    -- reference on demand, never put an engine handle into the animation state.
    function api.has_provider(p)
        return blocked or owner(p)~=nil
    end
    function api.motion_target(id,switched)
        local p=mod.active_plugin
        if not lease or blocked or owner(p) or p.id~=id or p.wp_type~=lease.wp then return end
        if not (mod.alive and mod.cfg.enabled and mod.cfg.gauntlet_model) then return end
        -- Already visible before L0 arrived: defer to its existing owner.
        if not (lease.Enabled or lease.DrawSelf or lease.DrawDefault or switched) then return end
        local b=resolve(false,lease.wp)
        if not b or b.key~=lease.key then return end
        for _,f in ipairs(flags) do if b.values[f[2]]==false then return end end
        return b.object,b.key
    end
