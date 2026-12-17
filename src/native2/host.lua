-- Read-only implementation of the shared player lifecycle. The hunter owns the gauge.
do
    local boost={paused=false,in_tent=false}
    mod.observe_only=true
    mod.boost=boost
    mod.stats.weapon_host={engines={}}
    mod.weapon_host={stats=mod.stats.weapon_host}

    function boost.enter() end
    function boost.leave() end
    function boost.is_active()
        local row=mod.stats.native2.latest
        return row~=nil and row.condition==1
    end
    function boost.on_weapon_clear()
        mod.native2.teardown()
        mod.input.clear()
        mod.input.last_action_short=nil
        mod.hotkey.release_required=true
        mod.status_dirty=true
    end
    function boost.observe_pause()
        local h,pm=mod.cache.hunter,mod.cache.pm
        local ok,tent=pcall(function() return h:call("get_IsInAllTent") end)
        local read,pause=pcall(function() return pm:get_field("_IsCurrentFramePause") end)
        boost.in_tent=ok and tent==true
        boost.paused=boost.in_tent or not read or pause~=false or not ok or tent~=false
    end

    -- Hosted observers never queue actions. Combat UI belongs to GUI025000.
    mod.register_weapon{id="wp09",wp_type=9,name="Charge Blade",hosted=true,external_hud=true}
    mod.register_weapon{id="wp10",wp_type=10,name="Insect Glaive",hosted=true,external_hud=true}
end
