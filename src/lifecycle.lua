-- MODULE lifecycle
do
local initialize=(function()
-- Runtime wiring for all L0 modules + registered L2 weapon plugins.
return function(mod)
    local function run(label,fn,...)
        local ok,err=pcall(fn,...)
        if not ok then mod.fail(label,err) end
        return ok
    end

    local okCore=run("command_result",mod.command_result.install)
        and run("input.install",mod.input.install)
        and run("dodge_delay.install",mod.dodge_delay.install)
        and run("motion_player.install",mod.motion_player.install)
        and run("boost",mod.boost.install)
        and run("damage",mod.damage.install)
        and run("offset",mod.offset.install)
        and run("hud",mod.hud.install)

    if mod.register_all_plugins then
        run("register_plugins",mod.register_all_plugins,mod)
    end

    mod.alive=true
    mod.stats.ready=okCore==true

    function mod.tick()
        if not mod.alive then return end
        local now=os.clock()
        run("sync_player",mod.sync_player)
        run("input",mod.input.update)
        -- Disabled modules still need the falling edge of the global switch.
        if mod.weapon_host then run("host.sync",mod.weapon_host.sync_all) end
        run("dodge_delay.step",mod.dodge_delay.step,now)
        run("motion_player.step",mod.motion_player.step)
        run("boost.step",mod.boost.step,now)
        if mod.cfg.enabled and mod.active_plugin and mod.active_plugin.on_tick then
            run("plugin.tick",mod.active_plugin.on_tick,mod,now)
        end
        if mod.hud and mod.hud.step_snapshot then run("hud.snapshot",mod.hud.step_snapshot) end
        if mod.status_dirty then mod.save_status() end
    end

    function mod.render()
        if not mod.alive then return end
        if mod.hud and mod.hud.draw_fallback then
            mod.hud.draw_fallback()
        end
        if mod.draw_standalone_ui then
            pcall(mod.draw_standalone_ui)
        end
    end

    function mod.shutdown()
        if not mod.alive then return end
        if mod.ui and mod.ui.close then mod.ui.close() end
        if _G.WildsBracer_Instances and mod.GLOBAL_KEY then
            _G.WildsBracer_Instances[mod.GLOBAL_KEY]=nil
        end
        mod.teardown_active("shutdown")
        if mod.weapon_host and mod.weapon_host.shutdown_all then mod.weapon_host.shutdown_all() end
        if mod.vfx_sfx and mod.vfx_sfx.reset then mod.vfx_sfx.reset() end
        if mod.motion_player then mod.motion_player.stop("shutdown",false) end
        if mod.motion_banks then mod.motion_banks.detach_all() end
        if mod.hotkey then mod.hotkey.cancel() end
        if mod.dodge_delay then mod.dodge_delay.clear() end
        if mod.input then mod.input.clear() end
        mod.alive=false
        mod.save_status()
    end

    if re and re.on_application_entry then
        re.on_application_entry("UpdateBehavior",mod.tick)
    end
    if re and re.on_frame then
        re.on_frame(mod.render)
    end
    if re and re.on_script_reset then
        re.on_script_reset(mod.shutdown)
    end
end
end)()
initialize(mod)
end
