-- MODULE ui/menu
do
local initialize=(function()
-- Independent tabbed ImGui settings window + compact REFramework launcher & multi-package window arbitration.
return function(mod)
    _G.WildsBracer_Instances=_G.WildsBracer_Instances or {}
    _G.WildsBracer_Instances[mod.GLOBAL_KEY]=mod

    local ui={
        window_open=false,
        tab=mod.cfg.ui_tab or 1,
        width=560,
        height=520,
    }
    mod.ui=ui

    function ui.open()
        ui.window_open=true
    end

    function ui.close()
        ui.window_open=false
        if mod.hotkey and mod.hotkey.capture then
            mod.hotkey.cancel()
        end
    end

    function ui.toggle()
        if ui.window_open then ui.close() else ui.open() end
    end

    function ui.can_own_hotkey()
        if ui.window_open then return true end
        if mod.active_plugin~=nil then return true end
        local list=_G.WildsBracer_Instances
        if type(list)~="table" then return true end
        local smallestKey=nil
        for k,inst in pairs(list) do
            if inst and inst.alive then
                if inst.active_plugin~=nil then return false end
                if smallestKey==nil or tostring(k)<tostring(smallestKey) then
                    smallestKey=k
                end
            end
        end
        return smallestKey==nil or smallestKey==mod.GLOBAL_KEY
    end

    local function key_labels(t)
        local cfg=mod.cfg
        local wpId=mod.active_plugin and mod.active_plugin.id
        local hk=mod.hotkey
        local uName=hk and hk.name(hk.get("ui_toggle_key"),hk.defaults.ui_toggle_key) or "F8"
        local bName=hk and hk.name(hk.get("boost_key",wpId),hk.defaults.boost_key) or "G"
        local dName=hk and hk.name(hk.get("driver_key",wpId),hk.defaults.driver_key) or "Z"
        local pbLabel=(t.pad_boost_opts and t.pad_boost_opts[cfg.pad_boost_preset or 1]) or "L3+R3"
        local pdLabel=(t.pad_driver_opts and t.pad_driver_opts[cfg.pad_driver_preset or 1]) or "RB+Y+B"
        return uName,bName,dName,pbLabel,pdLabel
    end

    local function draw_body(t,uName,bName,dName,pbLabel,pdLabel)
        local cfg=mod.cfg
        local dirty=false

        -- Header bar
        local wpName=tostring(mod.stats.player and mod.stats.player.active_name or "None")
        imgui.text(t.active_weapon..": "..wpName)
        if imgui.same_line then imgui.same_line() end
        if imgui.button((cfg.language=="en" and "中文" or "EN").."###WB14_QuickLang") then
            cfg.language=(cfg.language=="en") and "zh" or "en"
            dirty=true
        end
        if imgui.same_line then imgui.same_line() end
        if imgui.button(string.format(t.ui_close_btn or "Close (%s)",uName).."###WB14_CloseWin") then
            ui.close()
        end
        if imgui.separator then imgui.separator() end

        -- 5-Tab Bar using verified REFramework imgui buttons
        local tabs={
            t.tab_overview or "Overview",
            t.tab_controls or "Controls",
            t.tab_weapon or "Weapon",
            t.tab_hud or "HUD & General",
            t.tab_diag or "Diagnostics",
        }
        for i,label in ipairs(tabs) do
            if i>1 and imgui.same_line then imgui.same_line() end
            local btnText=(ui.tab==i) and ("[ "..label.." ]") or label
            if imgui.button(btnText.."###WB14_Tab"..i) then
                ui.tab=i
                cfg.ui_tab=i
                dirty=true
            end
        end
        if imgui.separator then imgui.separator() end

        if ui.tab==1 then
            local ce,ve=imgui.checkbox(t.enabled.."###WB14_ST_Enabled",cfg.enabled)
            if ce then cfg.enabled=ve; dirty=true end

            local b=mod.boost.state
            imgui.text(string.format("%s: %.0f / 300 | %s: %.1fs (%s)",t.boost_reserve,b.reserve or 0,t.boost_time,b.remaining or 0,b.phase))
            if imgui.button(t.fill_stocks.."###WB14_ST_Fill") then
                b.reserve=mod.DEV.boost_capacity or 300
            end
            if imgui.same_line then imgui.same_line() end
            if imgui.button(string.format(t.toggle_boost,bName).."###WB14_ST_Toggle") then
                if mod.boost.is_active() then mod.boost.deactivate(true,"menu")
                else mod.boost.activate("menu",false) end
            end

            if imgui.separator then imgui.separator() end
            imgui.text((t.ui_toggle_key or "Standalone UI Key")..": "..uName)
            imgui.text(string.format(t.key_hint_boost,bName,pbLabel))
            imgui.text(string.format(t.key_hint_driver,dName,bName,pdLabel))
        elseif ui.tab==2 then
            if mod.hotkey and mod.hotkey.draw and mod.hotkey.draw(t) then
                dirty=true
            end
            if mod.dodge_delay and mod.dodge_delay.draw and mod.dodge_delay.draw(t) then
                dirty=true
            end
        elseif ui.tab==3 then
            local plugin=mod.active_plugin
            if plugin then
                imgui.text(string.format(t.key_hint_boost,bName,pbLabel).." | "..string.format(t.key_hint_driver,dName,bName,pdLabel))
                if plugin.draw_menu then pcall(plugin.draw_menu,mod,t) end
            else
                imgui.text(t.no_plugin)
            end
        elseif ui.tab==4 then
            local ch,vh=imgui.checkbox(t.hud_show.."###WB14_ST_HudShow",cfg.boost_hud)
            if ch then cfg.boost_hud=vh; dirty=true end
            local cui,vui=imgui.checkbox((t.ui_hint_show or "Show UI Key Hint").."###WB14_ST_UIHint",cfg.ui_show_hint~=false)
            if cui then cfg.ui_show_hint=vui; dirty=true end
            local cs,vs=imgui.slider_float(t.hud_scale.."###WB14_ST_HudScale",cfg.hud_scale or 1.0,0.5,2.0)
            if cs then cfg.hud_scale=vs; dirty=true end
            local cx,vx=imgui.slider_float((t.hud_x_label or "HUD Offset X").."###WB14_ST_HudX",cfg.hud_x or 0,-800.0,800.0)
            if cx then cfg.hud_x=vx; dirty=true end
            local cy,vy=imgui.slider_float((t.hud_y_label or "HUD Offset Y").."###WB14_ST_HudY",cfg.hud_y or 0,-400.0,600.0)
            if cy then cfg.hud_y=vy; dirty=true end
            if imgui.button(t.hud_reset.."###WB14_ST_HudReset") then
                mod.hud.reset_position()
                dirty=true
            end

            if imgui.separator then imgui.separator() end
            local cib,vib=imgui.slider_float((t.input_buffer_label or "Pre-Input Buffer").."###WB14_ST_Buf",cfg.input_buffer or 0.35,0.15,0.60)
            if cib then cfg.input_buffer=vib; dirty=true end
            local cbs,vbs=imgui.checkbox((t.boost_status_opt or "Boost Status").."###WB14_ST_Status",cfg.boost_status~=false)
            if cbs then cfg.boost_status=vbs; dirty=true end
            local cbf,vbf=imgui.checkbox((t.boost_focus_opt or "Focus Skill").."###WB14_ST_Focus",cfg.boost_focus~=false)
            if cbf then cfg.boost_focus=vbf; dirty=true end
            local cbp,vbp=imgui.checkbox((t.boost_prolonger_opt or "Power Prolonger").."###WB14_ST_Prolonger",cfg.boost_prolonger~=false)
            if cbp then cfg.boost_prolonger=vbp; dirty=true end
        elseif ui.tab==5 then
            imgui.text(string.format("%s: %d | %s: %d",t.weapon_swaps,mod.stats.player.swaps or 0,t.bank_attached,mod.stats.motion_banks.attached or 0))
            imgui.text(string.format("%s: %d | %s: %d | %s: %d",t.cmd_overrides,mod.command_result.overrides or 0,t.dmg_modified,mod.damage.modified or 0,t.offset_triggers,mod.offset.triggers or 0))
            local is=(mod.stats and mod.stats.input) or {}
            imgui.text(string.format("Pre-input: Q %d / C %d / X %d / Native %d",is.queued or 0,is.consumed or 0,is.cancelled or 0,is.native_hits or 0))
            local ms=(mod.stats and mod.stats.motion_player) or {}
            imgui.text(string.format("Motion: plays %d / blends %d / rootRestores %d / staleBlocked %d",ms.plays or 0,ms.blends or 0,ms.root_restores or 0,ms.stale_blocked or 0))
            local ds=(mod.stats and mod.stats.dodge_delay) or {}
            imgui.text(string.format("DodgeDelay: start %d / chord %d / fallback %d / blocked %d",ds.started or 0,ds.chord_upgraded or 0,ds.fallback_dodges or 0,ds.blocked_early_dodge or 0))
            local info=mod.hotkey and mod.hotkey.auto_detect_info
            if info then
                imgui.text(string.format("UI Key Auto: %s | scannedGame=%s (%d keys)",
                    mod.hotkey.name(info.key),tostring(info.scanned_game),info.game_keys_count or 0))
            end
            imgui.text(string.format("%s: %d | HUD images: %d | v%s",t.status_errors,mod.stats.errors or 0,mod.hud.images_loaded or 0,tostring(mod.VERSION)))
            if mod.stats.error then imgui.text(tostring(mod.stats.error)) end
        end

        if imgui.separator then imgui.separator() end
        imgui.text(string.format(t.ui_cursor_tip or "Press %s or Esc to close.",uName))
        if dirty and mod.save_config then mod.save_config() end
    end

    function mod.draw_standalone_ui()
        if not (mod.alive and ui.window_open and imgui and imgui.begin_window and imgui.end_window) then return end
        local cfg=mod.cfg
        local t=mod.UI[cfg.language=="en" and "en" or "zh"]
        local uName,bName,dName,pbLabel,pdLabel=key_labels(t)

        if imgui.set_next_window_size then
            pcall(imgui.set_next_window_size,{ui.width,ui.height},4)
        end
        local keepOpen=imgui.begin_window(t.title.." v"..tostring(mod.VERSION).."###WB14_Standalone_"..tostring(mod.GLOBAL_KEY),true,0)
        if keepOpen~=false then
            local ok,err=pcall(draw_body,t,uName,bName,dName,pbLabel,pdLabel)
            if not ok and mod.fail then mod.fail("ui.standalone",err) end
        end
        imgui.end_window()
        if keepOpen==false then
            ui.close()
        end
    end

    function mod.draw_menu()
        if not mod.alive or not (imgui and imgui.tree_node) then return end
        local cfg=mod.cfg
        local t=mod.UI[cfg.language=="en" and "en" or "zh"]
        local uName,bName,dName=key_labels(t)
        if imgui.tree_node(t.title.." ["..uName.."]###WB14_Root") then
            local dirty=false
            imgui.text(t.active_weapon..": "..tostring(mod.stats.player and mod.stats.player.active_name or "None").." | v"..tostring(mod.VERSION))

            if imgui.button(string.format(t.ui_open_btn or "Open / Close Standalone Settings (%s)",uName).."###WB14_OpenUI") then
                ui.toggle()
            end
            if imgui.same_line then imgui.same_line() end
            if imgui.button((t.ui_auto_detect or "Auto-Detect Unused Key").."###WB14_RefAutoKey") then
                if mod.hotkey and mod.hotkey.auto_detect_ui_key then
                    mod.hotkey.auto_detect_ui_key(true)
                    dirty=true
                end
            end

            if imgui.tree_node((t.ui_quick_toggles or "Quick Toggles").."###WB14_Quick") then
                local ce,ve=imgui.checkbox(t.enabled.."###WB14_Enabled",cfg.enabled)
                if ce then cfg.enabled=ve; dirty=true end
                local cl,vl=imgui.combo(t.language.."###WB14_Lang",cfg.language=="en" and 2 or 1,{"简体中文","English"})
                if cl then cfg.language=(vl==2) and "en" or "zh"; dirty=true end
                imgui.text(string.format("Boost: %s | Driver: %s | UI: %s",bName,dName,uName))
                imgui.tree_pop()
            end

            if dirty and mod.save_config then mod.save_config() end
            imgui.tree_pop()
        end
    end
end
end)()
initialize(mod)
end