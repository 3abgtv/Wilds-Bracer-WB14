-- Bind the configured keys for observation without installing action or command hooks.
do
    local ui={window_open=false}
    mod.ui=ui
    function ui.open() ui.window_open=true end
    function ui.close()
        ui.window_open=false
        mod.hotkey.cancel()
        mod.hotkey.release_required=true
    end
    function ui.toggle()
        if ui.window_open then ui.close() else ui.open() end
    end
    function mod.draw_menu()
        if imgui.button("WB14 L0 "..mod.VERSION.."###WB14_L0_Open") then ui.toggle() end
    end
    local function draw()
        local zh=mod.cfg.language=="zh"
        imgui.text(zh and "只读观察，按键配置仅用于记录输入" or "Read only. Bindings identify input events only.")
        if imgui.button(zh and "English" or "中文") then
            mod.cfg.language=zh and "en" or "zh"
            mod.save_config()
        end
        mod.native2.draw()
        if mod.hotkey.draw(mod.UI[mod.cfg.language]) then mod.save_config() end
    end
    local function render()
        if not (mod.alive and ui.window_open and imgui) then return end
        local open=imgui.begin_window("WB14 L0 "..mod.VERSION.."###WB14_L0",true,0)
        if open then
            local ok,err=pcall(draw)
            if not ok then mod.fail("native2.ui",err) end
        else ui.close() end
        imgui.end_window()
    end

    function mod.shutdown()
        if not mod.alive then return end
        ui.close()
        mod.teardown_active("shutdown")
        mod.alive=false
        mod.stats.ready=false
        mod.save_status()
        if _G[mod.GLOBAL_KEY]==mod then _G[mod.GLOBAL_KEY]=nil end
    end
    local function sample()
        local now=os.clock()
        if not mod.sync_player() then return end
        mod.boost.observe_pause()
        mod.input.update()
        mod.native2.tick(now)
        local p=mod.active_plugin
        if p and p.on_tick and (mod.cfg.enabled or p.observer_sdk) then p.on_tick(mod,now) end
    end
    local standalone_keys={}
    for n=0,13 do standalone_keys[n+1]=("WildsBracer_Wp%02d"):format(n) end
    local function tick()
        if not mod.alive then return end
        if _G.WildsBracer_All then mod.shutdown();return end
        for _,key in ipairs(standalone_keys) do
            if _G[key] then mod.shutdown();return end
        end
        local ok,err=pcall(sample)
        if not ok then
            mod.teardown_active("sample_failed")
            mod.cache={}
            mod.fail("native2.tick",err)
        end
        if mod.status_dirty then mod.save_status() end
    end

    mod.input.bind_layout()
    re.on_application_entry("UpdateBehavior",tick)
    re.on_frame(render)
    re.on_script_reset(mod.shutdown)
    mod.alive=true
    mod.stats.ready=true
end
