-- MODULE ui/menu
do
local initialize=(function()
-- Shared Script Generated UI menu delegating active weapon controls, keybinds & diagnostics.
return function(mod)
    function mod.draw_menu()
        if not mod.alive or not (imgui and imgui.tree_node) then return end
        local cfg=mod.cfg
        local t=mod.UI[cfg.language=="en" and "en" or "zh"]
        if imgui.tree_node(t.title.."###WB14_Root") then
            local dirty=false
            local ce,ve=imgui.checkbox(t.enabled.."###WB14_Enabled",cfg.enabled)
            if ce then cfg.enabled=ve;dirty=true end
            local cl,vl=imgui.combo(t.language.."###WB14_Lang",cfg.language=="en" and 2 or 1,{"简体中文","English"})
            if cl then cfg.language=(vl==2) and "en" or "zh";dirty=true end
            local ch,vh=imgui.checkbox(t.hud_show.."###WB14_HudShow",cfg.boost_hud)
            if ch then cfg.boost_hud=vh;dirty=true end
            local cs,vs=imgui.slider_float(t.hud_scale.."###WB14_HudScale",cfg.hud_scale or 1.0,0.5,2.0)
            if cs then cfg.hud_scale=vs;dirty=true end
            if imgui.button(t.hud_reset.."###WB14_HudReset") then mod.hud.reset_position();dirty=true end

            local wpId=mod.active_plugin and mod.active_plugin.id
            local hk=mod.hotkey
            local bName=hk and hk.name(hk.get("boost_key",wpId),hk.defaults.boost_key) or "G"
            local dName=hk and hk.name(hk.get("driver_key",wpId),hk.defaults.driver_key) or "Z"
            local pbLabel=(t.pad_boost_opts and t.pad_boost_opts[cfg.pad_boost_preset or 1]) or "L3+R3"
            local pdLabel=(t.pad_driver_opts and t.pad_driver_opts[cfg.pad_driver_preset or 1]) or "RB+Y+B"

            imgui.text(t.active_weapon..": "..tostring(mod.stats.player and mod.stats.player.active_name or "None"))
            local b=mod.boost.state
            imgui.text(string.format("%s: %.0f / 300 | %s: %.1fs (%s)",t.boost_reserve,b.reserve or 0,t.boost_time,b.remaining or 0,b.phase))
            if imgui.button(t.fill_stocks.."###WB14_Fill") then b.reserve=mod.DEV.boost_capacity or 300 end
            if imgui.button(string.format(t.toggle_boost,bName).."###WB14_Toggle") then
                if mod.boost.is_active() then mod.boost.deactivate(true,"menu")
                else mod.boost.activate("menu",false) end
            end

            if imgui.tree_node((t.controls or "Controls").."###WB14_Controls") then
                if hk and hk.draw and hk.draw(t) then
                    dirty=true
                end
                imgui.tree_pop()
            end

            local plugin=mod.active_plugin
            if plugin then
                imgui.text(string.format(t.key_hint_boost,bName,pbLabel).." | "..string.format(t.key_hint_driver,dName,bName,pdLabel))
                if imgui.tree_node(t.plugin_settings.."###WB14_Plugin") then
                    if plugin.draw_menu then pcall(plugin.draw_menu,mod,t) end
                    imgui.tree_pop()
                end
            else
                imgui.text(t.no_plugin)
            end

            if imgui.tree_node(t.diagnostics.."###WB14_Diag") then
                imgui.text(string.format("%s: %d | %s: %d",t.weapon_swaps,mod.stats.player.swaps or 0,t.bank_attached,mod.stats.motion_banks.attached or 0))
                imgui.text(string.format("%s: %d | %s: %d | %s: %d",t.cmd_overrides,mod.command_result.overrides or 0,t.dmg_modified,mod.damage.modified or 0,t.offset_triggers,mod.offset.triggers or 0))
                local is=(mod.stats and mod.stats.input) or {}
                imgui.text(string.format("Pre-input: Q %d / C %d / X %d / Native %d",is.queued or 0,is.consumed or 0,is.cancelled or 0,is.native_hits or 0))
                local ms=(mod.stats and mod.stats.motion_player) or {}
                imgui.text(string.format("Motion: plays %d / blends %d / rootRestores %d / staleBlocked %d",ms.plays or 0,ms.blends or 0,ms.root_restores or 0,ms.stale_blocked or 0))
                imgui.text(string.format("%s: %d | HUD images: %d",t.status_errors,mod.stats.errors or 0,mod.hud.images_loaded or 0))
                if mod.stats.error then imgui.text(tostring(mod.stats.error)) end
                imgui.tree_pop()
            end

            imgui.text("v"..tostring(mod.VERSION))
            if dirty and mod.save_config then mod.save_config() end
            imgui.tree_pop()
        end
    end
end
end)()
initialize(mod)
end