-- One explicit Driver edge can span the draw carrier and the spiral.
-- Store a generation number, never a hunter, layer or action pointer.
do
    local neutral={cIdle=true,cMove=true,cRun=true,cRunStop=true}
    function mod.bind_draw_driver(p,request_carrier)
        local st={requests=0,submitted=0,cancelled=0}
        mod.stats.wp10_driver=st
        local pending
        local function state(v)
            st.state=v;mod.status_dirty=true
        end
        function p.cancel_draw(reason)
            if not pending then return end
            pending=nil;st.cancelled=st.cancelled+1;state(reason)
        end
        local function submit(manual)
            if p.trigger_spiral(manual) then
                st.submitted=st.submitted+1;state("submitted")
            else state("spiral_rejected") end
        end
        function p.step_draw(now,short)
            local input=mod.input
            if input.edge.driver and input.peek()=="driver" then p.state.driver_input=input.buf end
            if not pending then return false end
            local r=pending
            if now-r.start>2.5 or now<r.start or mod.stats.player.generation~=r.generation
                or mod.boost.state.serial~=r.serial or not mod.input_weapon_is_current(mod.cache.hunter)
                or input.is_ui_open() or input.edge.dodge or input.edge.primary or input.edge.secondary
                or input.edge.special or input.edge.boost or input.peek()=="boost" then
                p.cancel_draw("interrupted");return true
            end
            input.consume("driver")
            if short=="cWpOn" then r.entered=true
            elseif not neutral[short] then p.cancel_draw("action_changed");return true end
            if not r.entered and now-r.start>.35 then p.cancel_draw("draw_timeout");return true end
            if mod.is_weapon_drawn() and (short=="cWpOn" or short=="cMove" or short=="cIdle") then
                pending=nil;submit(r.manual)
            end
            return true
        end
        function p.handle_driver(now,short)
            local drawn=mod.is_weapon_drawn()
            if not (neutral[short] or short=="cWpOn") or (drawn and (short=="cRun" or short=="cRunStop")) then
                return false
            end
            local manual=mod.input.buf~=nil and p.state.driver_input==mod.input.buf
            p.state.driver_input=nil
            mod.input.consume("driver")
            if not p.ready or mod.motion_player.pending or mod.motion_player.active
                or not mod.input_weapon_is_current(mod.cache.hunter)
                or ((manual or not mod.boost.is_active()) and not mod.boost.can_activate()) then
                state("unavailable");return true
            end
            if drawn then submit(manual);return true end
            local entering=short=="cWpOn"
            pending={start=now,entered=entering,generation=mod.stats.player.generation,
                serial=mod.boost.state.serial,manual=manual}
            st.requests=st.requests+1;st.from=short;state("drawing")
            if not entering and not request_carrier("cWpOn") then p.cancel_draw("rejected") end
            return true
        end
    end
end
