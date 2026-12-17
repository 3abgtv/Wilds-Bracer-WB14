-- Loaded only inside the pinned HUD02 Charge Blade engine. The engine still
-- owns requests, animation confirmation and the single stock ledger.
do
    local driver={}
    mod.driver115=driver

    function driver.stowed(edge,state,modifier,held,neutral,blocked)
        if not edge or modifier or held or neutral or blocked then return false end
        local host=mod.wb14
        return state and state.category==0 and not state.no_draw
            and host.active_plugin==host.weapons[9] and not host.boost.in_tent and not host.boost.paused
            and mod.boost.neutral_state(state) and not mod.boost.area_blocked(mod.cache.hunter,true)
    end

    function driver.invalid(pending,now,dodge)
        if not pending.driver_stowed then return false end
        local cfg=mod.wb14.cfg
        return now>pending.expires or dodge or cfg.enable_driver_hotkey==false
            or mod.hotkey.driver_conflict() or not mod.boost.current_state
            or mod.boost.current_state.no_draw or mod.boost.area_blocked(mod.cache.hunter,true)
    end

    -- Preserve the ledger serial sampled at the button edge through any
    -- buffering. Only the matching entry callback is allowed to charge it.
    function driver.tag(ticket,input)
        if input.driver_serial~=nil then
            ticket.driver_restart=true
            ticket.boost_serial=input.driver_serial
        end
    end

    function driver.restart(ticket,route)
        return ticket.driver_restart==true and ticket.boost_serial~=nil
            and (route=="sword" or route=="axe")
    end
end
