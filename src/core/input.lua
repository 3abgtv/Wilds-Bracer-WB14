-- MODULE core/input
do
local initialize=(function()
-- Unified KBM + native Gamepad input tracker with Beta chords, hotkey arbitration, and anti-leak latch.
return function(mod)
    local inp={
        buf=nil,
        prev={},
        edge={},
        down={},
        pending_boost=nil,
        pad_indices={},
        pad_resync=false,
    }
    mod.input=inp

    inp.VK={
        G=0x47, Z=0x5A, X=0x58, C=0x43, V=0x56,
        BACKSPACE=0x08, SPACE=0x20, ESCAPE=0x1B,
        LMB=0x01, RMB=0x02, MMB=0x04, M4=0x05, M5=0x06,
    }

    local function key_down(vk)
        if type(vk)~="number" or not (reframework and reframework.is_key_down) then return false end
        local ok,v=pcall(function() return reframework:is_key_down(vk) end)
        return ok and v==true or false
    end

    local function menu_open()
        if reframework and reframework.is_drawing_ui then
            local ok,v=pcall(function() return reframework:is_drawing_ui() end)
            if ok then return v==true end
        end
        return false
    end

    local function vkey_on(stream,idx)
        if not stream or idx==nil then return false end
        local okSeal,sealed=pcall(function() return stream:get_field("_SealAll") end)
        if okSeal and sealed==true then return false end
        local okK,k=pcall(function() return stream:call("getKey",idx) end)
        if not okK or not k then return false end
        local okOn,on=pcall(function() return k:call("get_On") end)
        return okOn and on==true or false
    end

    local function sample_streams()
        local pm=sdk and sdk.get_managed_singleton and sdk.get_managed_singleton("app.PlayerManager")
        local p=pm and pm:call("getMasterPlayer")
        if not p then return nil,nil end
        local okC,ctrl=pcall(function() return p:call("get_Controller") end)
        if not okC or not ctrl then return nil,nil end
        local okH,holder=pcall(function() return ctrl:call("get_ControllerEntityHolder") end)
        if not okH or not holder then return nil,nil end
        local okM,master=pcall(function() return holder:call("get_Master") end)
        if not okM or not master then return nil,nil end
        local okCC,cc=pcall(function() return master:call("get_CommandController") end)
        if not okCC or not cc then return nil,nil end
        local okV,merged=pcall(function() return cc:call("get_MergedVirtualInput") end)
        local okP,pad=pcall(function() return cc:call("get_VirtualInput") end)
        if not okP then inp.pad_resync=true end
        return okV and merged or nil, okP and pad or nil
    end

    function inp.install()
        local t=mod.try_bind_enum
        local idx=inp.pad_indices
        idx.l3=t and t("app.PlayerKey.PAD","DASH_TOGGLE") or nil
        idx.r3=t and t("app.PlayerKey.PAD","CAMERA_LOCK_CHANGE") or nil
        idx.rb=t and t("app.PlayerKey.PAD","WEAPON_OFF") or nil
        idx.dash=t and t("app.PlayerKey.PAD","DASH") or nil
        idx.lb=t and (t("app.PlayerKey.PAD","CAMERA_RESET") or t("app.PlayerKey.PAD","ITEM_SELECT")) or nil
        idx.primary=(t and t("app.PlayerKey.PAD","ATTACK_00")) or 0
        idx.secondary=(t and t("app.PlayerKey.PAD","ATTACK_01")) or 1
        idx.special=(t and t("app.PlayerKey.PAD","ATTACK_SP")) or 2
        idx.dodge=(t and t("app.PlayerKey.PAD","DODGE")) or 7
        return true
    end

    function inp.clear()
        inp.buf=nil
        inp.prev={};inp.edge={};inp.down={}
        inp.pending_boost=nil
        inp.pad_resync=true
    end

    function inp.queue(kind,ttl)
        inp.buf={kind=kind,expire=os.clock()+(ttl or mod.cfg.input_buffer or 0.35)}
    end

    function inp.peek()
        if not inp.buf then return nil end
        if os.clock()>inp.buf.expire then inp.buf=nil;return nil end
        return inp.buf.kind
    end

    function inp.consume(kind)
        if not inp.buf then return false end
        if os.clock()>inp.buf.expire then inp.buf=nil;return false end
        if kind==nil or inp.buf.kind==kind then inp.buf=nil;return true end
        return false
    end

    function inp.attack_down(which)
        if which=="primary" then
            return inp.down.primary==true or inp.down.lmb==true
        elseif which=="secondary" then
            return inp.down.secondary==true or inp.down.rmb==true
        elseif which=="special" then
            return inp.down.special==true
        end
        return false
    end

    local function sync_prev(state)
        for k,v in pairs(state) do
            inp.prev[k]=v
            inp.down[k]=v
        end
    end

    function inp.update()
        local isMenu=menu_open()
        if mod.hotkey and mod.hotkey.capture and not isMenu then
            mod.hotkey.cancel()
        end
        if not mod.cfg.enabled or isMenu or (mod.hotkey and mod.hotkey.capture) then
            inp.edge={}
            inp.pending_boost=nil
            return
        end

        if mod.hotkey and mod.hotkey.refresh_game_bindings then
            mod.hotkey.refresh_game_bindings(false)
        end

        local wpId=mod.active_plugin and mod.active_plugin.id
        local bk=(mod.hotkey and mod.hotkey.get and mod.hotkey.get("boost_key",wpId)) or mod.cfg.boost_key or inp.VK.G
        local dk=(mod.hotkey and mod.hotkey.get and mod.hotkey.get("driver_key",wpId)) or mod.cfg.driver_key or inp.VK.Z
        local rk=(mod.hotkey and mod.hotkey.get and mod.hotkey.get("reset_key",wpId)) or mod.cfg.reset_key or inp.VK.BACKSPACE

        local driverConflict=mod.hotkey and mod.hotkey.conflict and mod.hotkey.conflict("driver_key",wpId)
        local resetConflict=mod.hotkey and mod.hotkey.conflict and mod.hotkey.conflict("reset_key",wpId)

        local boost_down=key_down(bk)
        local driver_down=(mod.cfg.enable_driver_hotkey~=false) and (driverConflict==nil) and key_down(dk)
        local reset_down=(resetConflict==nil) and key_down(rk)
        local lmb_down=key_down(inp.VK.LMB)
        local rmb_down=key_down(inp.VK.RMB)

        local merged,pad=sample_streams()
        local idx=inp.pad_indices

        local pad_pri=vkey_on(pad,idx.primary)
        local pad_sec=vkey_on(pad,idx.secondary)
        local pad_sp=vkey_on(pad,idx.special)

        local primary_down=lmb_down or pad_pri or vkey_on(merged,idx.primary)
        local secondary_down=rmb_down or pad_sec or vkey_on(merged,idx.secondary)
        local special_down=pad_sp or vkey_on(merged,idx.special)

        local pad_l3=vkey_on(pad,idx.l3)
        local pad_r3=vkey_on(pad,idx.r3)
        local pad_rb=vkey_on(pad,idx.rb)
        local pad_dash=vkey_on(pad,idx.dash)
        local pad_lb=vkey_on(pad,idx.lb)

        local sticks=pad_l3 and pad_r3
        local boostPreset=mod.cfg.pad_boost_preset or 1
        local pad_boost=false
        if boostPreset==1 then
            pad_boost=sticks
        elseif boostPreset==2 then
            pad_boost=pad_lb and pad_l3
        end

        local driverPreset=mod.cfg.pad_driver_preset or 1
        local pad_driver=false
        if driverPreset==1 then
            pad_driver=(pad_rb or pad_dash or sticks) and pad_pri and pad_sec
        elseif driverPreset==2 then
            pad_driver=sticks and pad_pri and pad_sec
        end

        local kbm_chord=(mod.cfg.enable_driver_chord~=false) and boost_down and primary_down and secondary_down

        local cur={
            boost=boost_down,
            driver=driver_down,
            bs=reset_down,
            reset=reset_down,
            lmb=lmb_down,
            rmb=rmb_down,
            primary=primary_down,
            secondary=secondary_down,
            special=special_down,
            pad_boost=pad_boost,
            pad_driver=pad_driver,
            kbm_chord=kbm_chord,
        }

        if mod.hotkey and mod.hotkey.release_required then
            inp.edge={}
            inp.pending_boost=nil
            if not boost_down and not driver_down and not reset_down and not pad_boost and not pad_driver then
                mod.hotkey.release_required=false
            end
            sync_prev(cur)
            return
        end

        for k,v in pairs(cur) do
            inp.edge[k]=(v and not inp.prev[k])
        end

        if inp.edge.reset and mod.active_plugin and mod.active_plugin.on_emergency_reset then
            pcall(mod.active_plugin.on_emergency_reset,mod)
            inp.buf=nil
            inp.pending_boost=nil
        end

        local driver_edge=inp.edge.driver or inp.edge.kbm_chord or inp.edge.pad_driver
        if driver_edge then
            inp.pending_boost=nil
            inp.queue("driver")
        else
            if inp.edge.pad_boost and not pad_driver then
                inp.pending_boost=nil
                inp.queue("boost")
            end

            if inp.edge.boost and not kbm_chord then
                if mod.cfg.enable_driver_chord~=false and not (primary_down and secondary_down) then
                    inp.pending_boost=os.clock()+0.06
                else
                    inp.queue("boost")
                end
            elseif inp.pending_boost then
                if not boost_down or os.clock()>=inp.pending_boost then
                    inp.pending_boost=nil
                    inp.queue("boost")
                end
            end
        end

        sync_prev(cur)
    end
end
end)()
initialize(mod)
end