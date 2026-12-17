-- Public read-only observers. The host owns registration, lifetime, GUI and input.
do
    local stats={}
    mod.stats.observers=stats
    function mod.native2.register_observer(id,version,own,observe)
        assert(version==mod.SDK_VERSION and type(own)=="boolean","observer SDK mismatch")
        assert(type(observe)=="function","observer must return a function: "..id)
        local p={id=id,wp_type=tonumber(id:sub(3)),name=id,hosted=true,external_hud=true,
            bracer_animation=own,observer_sdk=version,ready=false}
        local function clear()
            p.observation=nil
            stats[id]=nil
            mod.status_dirty=true
        end
        function p.on_activate()
            clear()
            p.ready=true
        end
        function p.on_teardown()
            p.ready=false
            clear()
        end
        function p.on_tick(m,now)
            if not p.ready or m.active_plugin~=p then return end
            local row=m.stats.native2.latest
            if not m.cfg.enabled or m.boost.paused or m.boost.in_tent or m.input.is_ui_open() or m.hotkey.capture
                or not row or row.state~="observed" or row.weapon~=id then
                if p.observation then clear() end
                return
            end
            if not p.observation then
                p.observation={}
                stats[id]=p.observation
            end
            -- Do not pass the live host, its sample table, SDK objects or input queues.
            local edge=m.input.edge
            local sample={weapon=id,time=now,gauge=row.gauge,condition=row.condition,
                hud_mode=row.hud_mode,boost_pressed=edge.boost==true or edge.pad_boost==true,
                driver_pressed=edge.driver==true or edge.pad_driver==true or edge.kbm_chord==true,
                dodge_pressed=edge.dodge==true,action_seq=m.input.action_seq}
            local ok,err=pcall(observe,p.observation,sample)
            if not ok then
                p.on_teardown()
                m.fail("observer."..id,err)
            end
        end
        mod.register_weapon(p)
    end
end
