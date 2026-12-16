-- MODULE core/config
do
local initialize=(function()
-- Persistent JSON configuration loader, validator, and saver.
return function(mod)
    local defaults={
        enabled=true,
        language="zh",
        boost_hud=true,
        native_hud=true,
        gauntlet_model=true,
        beta_camera=true,
        boost_audio=true,
        audio_arm=true,audio_hud=true,
        audio_trial_once=false,
        hud_scale=0.85,
        hud_x=0.5,
        hud_y=0.875,
        hud_layout_v1=true,
        hud_layout_v2=true,
        input_buffer=0.35,
        boost_key=0x47,
        driver_key=0x5A,
        reset_key=0x08,
        ui_toggle_key=0x78,
        ui_key_auto=true,
        ui_key_v2=true,
        ui_show_hint=true,
        ui_tab=1,
        dodge_delay_scope=1,
        dodge_delay_ms=35,dodge_window_v2=true,
        enable_driver_chord=true,
        enable_driver_hotkey=true,
        pad_boost_preset=1,
        pad_driver_preset=1,
        pad_boost_mask=3,pad_driver_mask=4,
        boost_status=false,demo_defaults_v1=true,
        ls_double_cost=40.0,ls_cost_v2=true,
        boost_focus=true,
        boost_prolonger=true,
        weapon_keys={},
    }

    local function clamp_cfg(k,lo,hi)
        local v=mod.cfg[k]
        if type(v)~="number" or v~=v or v<lo or v>hi then
            mod.cfg[k]=defaults[k]
        end
    end

    function mod.save_config()
        if not (json and json.dump_file) then return false end
        local ok,res=pcall(json.dump_file,mod.CONFIG_FILE,mod.cfg)
        if not ok or res==false then
            if mod.fail then mod.fail("config.save",res) end
            return false
        end
        return true
    end

    function mod.load_config()
        local saved=nil
        local loaded=false
        if json and json.load_file then
            local ok,data=pcall(json.load_file,mod.CONFIG_FILE)
            if ok and type(data)=="table" then
                saved=data
                loaded=true
            end
        end

        mod.cfg=mod.cfg or {}
        for k,def in pairs(defaults) do
            local cand=saved and saved[k]
            if k=="weapon_keys" then
                local clean={}
                if type(cand)=="table" then
                    for wid,slots in pairs(cand) do
                        if type(wid)=="string" and type(slots)=="table" then
                            local cs={}
                            for slot,code in pairs(slots) do
                                if (slot=="boost_key" or slot=="driver_key" or slot=="reset_key")
                                    and mod.hotkey and mod.hotkey.valid(code) then
                                    cs[slot]=code
                                elseif slot=="pad_boost_preset" or slot=="pad_driver_preset" then
                                    if type(code)=="number" and code%1==0 and code>=1 and code<=4 then cs[slot]=code end
                                elseif slot=="pad_boost_mask" or slot=="pad_driver_mask" then
                                    if type(code)=="number" and code%1==0 and code>=1 and code<=15 then cs[slot]=code end
                                end
                            end
                            clean[wid]=cs
                        end
                    end
                end
                mod.cfg.weapon_keys=clean
            elseif cand~=nil and type(cand)==type(def) then
                mod.cfg[k]=cand
            elseif mod.cfg[k]==nil or type(mod.cfg[k])~=type(def) then
                mod.cfg[k]=def
            end
        end

        if mod.hotkey and mod.hotkey.valid then
            if not mod.hotkey.valid(mod.cfg.boost_key) then mod.cfg.boost_key=defaults.boost_key end
            if not mod.hotkey.valid(mod.cfg.driver_key) then mod.cfg.driver_key=defaults.driver_key end
            if not mod.hotkey.valid(mod.cfg.reset_key) then mod.cfg.reset_key=defaults.reset_key end
            if not mod.hotkey.valid(mod.cfg.ui_toggle_key) then mod.cfg.ui_toggle_key=defaults.ui_toggle_key end
        end

        local migrated=false
        if saved and not saved.dodge_window_v2 then
            if saved.dodge_delay_ms==60 then mod.cfg.dodge_delay_ms=defaults.dodge_delay_ms end
            mod.cfg.dodge_window_v2=true;migrated=true
        end
        -- Legacy installs wrote true even when the user never opted in.
        if saved and saved.demo_defaults_v1~=true then
            mod.cfg.boost_status=false
            migrated=true
        end
        mod.cfg.demo_defaults_v1=true
        if not (saved and saved.hud_layout_v2==true) then
            mod.cfg.hud_x=defaults.hud_x
            mod.cfg.hud_y=defaults.hud_y
            mod.cfg.hud_scale=defaults.hud_scale
            mod.cfg.hud_layout_v1=true
            mod.cfg.hud_layout_v2=true
            migrated=true
        end
        if not (saved and saved.ui_key_v2==true) then
            if type(mod.cfg.ui_toggle_key)=="number" and mod.cfg.ui_toggle_key>=0x70 and mod.cfg.ui_toggle_key<=0x77 then
                mod.cfg.ui_toggle_key=defaults.ui_toggle_key
                mod.cfg.ui_key_auto=true
            end
            mod.cfg.ui_key_v2=true
            migrated=true
        end

        if saved and saved.ls_cost_v2~=true then
            if mod.cfg.ls_double_cost==50 then mod.cfg.ls_double_cost=defaults.ls_double_cost end
            mod.cfg.ls_cost_v2=true
            migrated=true
        end
        clamp_cfg("ls_double_cost",1,100)
        clamp_cfg("hud_scale",0.3,4.0)
        clamp_cfg("hud_x",0.0,1.0)
        clamp_cfg("hud_y",0.0,1.0)
        clamp_cfg("input_buffer",0.1,1.0)
        for _,slot in ipairs({"pad_boost_preset","pad_driver_preset"}) do
            local value=saved and saved[slot]
            local max=4
            if type(value)~="number" or value%1~=0 or value<1 or value>max then value=defaults[slot] end
            mod.cfg[slot]=value
        end
        for _,slot in ipairs({"pad_boost_mask","pad_driver_mask"}) do
            local value=saved and saved[slot]
            if type(value)~="number" or value%1~=0 or value<1 or value>15 then value=defaults[slot] end
            mod.cfg[slot]=value
        end
        clamp_cfg("ui_tab",1,5)
        clamp_cfg("dodge_delay_scope",1,3)
        clamp_cfg("dodge_delay_ms",20,150)
        if mod.cfg.language~="zh" and mod.cfg.language~="en" then
            mod.cfg.language=defaults.language
        end

        if not loaded or migrated then
            mod.save_config()
        end
        return true
    end

    mod.config={defaults=defaults,load=mod.load_config,save=mod.save_config}
    mod.load_config()
end
end)()
initialize(mod)
end
