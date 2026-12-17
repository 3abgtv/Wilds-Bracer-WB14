-- P1 observes the existing gameplay package. Never run two visual providers.
do
    local native=mod.native2
    local animation=native.animation
    -- Protect the two legacy owners until a reversible adapter is available.
    local existing={wp03=true,wp09=true,wp10=false}
    for _,plugin in pairs(mod.weapons) do
        local capability=plugin.bracer_animation
        if capability==nil then capability=existing[plugin.id] end
        if capability~=nil then animation.register(plugin.id,capability) end
    end
    function native.tick(now)
        native.observe(now)
        local p=mod.active_plugin
        local latest=mod.stats.native2.latest
        if native.track then native.track(latest) end
        if not (mod.cfg.enabled and p and latest and latest.weapon==p.id and latest.state=="observed") then
            animation.select(nil)
        elseif not (mod.boost.in_tent or mod.boost.paused or mod.boost.is_active())
            and latest.condition==0 then
            animation.select(p.id)
        end
    end
    function native.teardown()
        native.clear()
        animation.release()
    end
    function native.draw()
        local p=mod.active_plugin
        if p then animation.draw(p.id) end
        local sample=mod.stats.native2.latest
        if not sample or not p or sample.weapon~=p.id then return end
        local zh=mod.cfg.language~="en"
        imgui.text((zh and "原生储备（只读）  " or "Native gauge (read only)  ")..tostring(sample.gauge or "-"))
        imgui.text((zh and "原生状态  " or "Native condition  ")..tostring(sample.condition or "-"))
    end
end
