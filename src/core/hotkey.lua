-- MODULE core/hotkey
do
local initialize=(function()
-- Full VK keybind registry, automatic unused-key detection, interactive menu capture, conflict checks, and ImGui controls.
return function(mod)
    local key={
        defaults={boost_key=0x47,driver_key=0x5A,reset_key=0x08,ui_toggle_key=0x78},
        ui_candidates={0x78,0x79,0x7A,0x24,0x23,0x21,0x22,0xDD,0xDB,0xDC,0x6F,0x6A,0x6D,0x6B,0x4F,0x50},
        names={},
        codes={},
        game_map=nil,
        all_game_map=nil,
        auto_detect_info=nil,
        _auto_scanned_game=false,
        next_scan=0,
        capture=nil,
        release_required=false,
    }
    mod.hotkey=key

    local function add(code,name)
        key.names[code]=name
        key.codes[#key.codes+1]=code
    end

    for code=0x41,0x5A do add(code,string.char(code)) end
    for code=0x30,0x39 do add(code,string.char(code)) end
    for i=1,12 do add(0x6F+i,"F"..i) end
    for i=0,9 do add(0x60+i,"Num "..i) end
    for _,entry in ipairs({
        {0x08,"Backspace"},{0x09,"Tab"},{0x0D,"Enter"},
        {0x10,"Shift"},{0x11,"Ctrl"},{0x12,"Alt"},{0x14,"Caps Lock"},{0x20,"Space"},
        {0x21,"Page Up"},{0x22,"Page Down"},{0x23,"End"},{0x24,"Home"},
        {0x25,"Left"},{0x26,"Up"},{0x27,"Right"},{0x28,"Down"},{0x2E,"Delete"},
        {0x6A,"Num *"},{0x6B,"Num +"},{0x6D,"Num -"},{0x6E,"Num ."},{0x6F,"Num /"},
        {0xBA,";"},{0xBB,"="},{0xBC,","},{0xBD,"-"},{0xBE,"."},{0xBF,"/"},
        {0xC0,"`"},{0xDB,"["},{0xDC,"\\"},{0xDD,"]"},{0xDE,"'"},
        {0x04,"Mouse Middle"},{0x05,"Mouse 4"},{0x06,"Mouse 5"},
    }) do add(entry[1],entry[2]) end

    local vk_aliases={
        C_CLICK=0x04,SIDE_1=0x05,SIDE_2=0x06,
        ENTER=0x0D,TAB=0x09,SPACE=0x20,BACK_SPACE=0x08,
        L_SHIFT=0x10,R_SHIFT=0x10,L_CTRL=0x11,R_CTRL=0x11,L_ALT=0x12,R_ALT=0x12,
        LEFT=0x25,UP=0x26,RIGHT=0x27,DOWN=0x28,CAPITAL=0x14,DELETE=0x2E,
        HOME=0x24,["END"]=0x23,PAGE_UP=0x21,PAGE_DOWN=0x22,
        MULTIPLY=0x6A,ADD=0x6B,SUBTRACT=0x6D,DECIMAL=0x6E,DIVIDE=0x6F,
        OEM_1=0xBA,OEM_PLUS=0xBB,OEM_COMMA=0xBC,OEM_MINUS=0xBD,
        OEM_PERIOD=0xBE,OEM_2=0xBF,OEM_3=0xC0,OEM_4=0xDB,OEM_6=0xDD,OEM_7=0xDE,
    }
    for i=65,90 do vk_aliases[string.char(i)]=i end
    for i=0,9 do vk_aliases["ALPHA"..i]=0x30+i; vk_aliases["NUM"..i]=0x60+i end
    for i=1,12 do vk_aliases["F"..i]=0x6F+i end

    function key.valid(code)
        return type(code)=="number" and key.names[code]~=nil
    end

    function key.name(code,fallback)
        if type(code)=="number" and key.names[code] then return key.names[code] end
        local fb=fallback or key.defaults.boost_key
        return key.names[fb] or "G"
    end

    function key.down(code)
        if type(code)~="number" or not (reframework and reframework.is_key_down) then return false end
        local ok,v=pcall(function() return reframework:is_key_down(code) end)
        return ok and v==true or false
    end

    function key.cancel()
        key.capture=nil
        if mod.input then
            mod.input.prev_esc_key=key.down(0x1B)
        end
    end

    function key.get(slot,weapon_id)
        if weapon_id and type(mod.cfg.weapon_keys)=="table" then
            local wk=mod.cfg.weapon_keys[weapon_id]
            if type(wk)=="table" and key.valid(wk[slot]) then
                return wk[slot]
            end
        end
        return mod.cfg[slot] or key.defaults[slot]
    end

    function key.pad_get(slot,weapon_id)
        local global=mod.cfg[slot]
        if weapon_id and type(mod.cfg.weapon_keys)=="table" then
            local wk=mod.cfg.weapon_keys[weapon_id]
            if type(wk)=="table" and wk[slot]~=nil then return wk[slot] end
        end
        return global
    end

    function key.pad_set(slot,value,weapon_id)
        if weapon_id then
            if type(mod.cfg.weapon_keys)~="table" then mod.cfg.weapon_keys={} end
            if type(mod.cfg.weapon_keys[weapon_id])~="table" then mod.cfg.weapon_keys[weapon_id]={} end
            mod.cfg.weapon_keys[weapon_id][slot]=value
        else
            mod.cfg[slot]=value
        end
        key.release_required=true
    end

    function key.pad_reset(kind,weapon_id)
        local prefix="pad_"..kind
        if weapon_id and mod.cfg.weapon_keys and mod.cfg.weapon_keys[weapon_id] then
            mod.cfg.weapon_keys[weapon_id][prefix.."_preset"]=nil
            mod.cfg.weapon_keys[weapon_id][prefix.."_mask"]=nil
        end
        key.release_required=true
    end

    function key.set(slot,code,weapon_id)
        if not key.valid(code) then return false end
        local targetSlot=slot or (key.capture and key.capture.slot) or "boost_key"
        local targetWp=weapon_id or (key.capture and key.capture.weapon_id)
        if targetWp then
            if type(mod.cfg.weapon_keys)~="table" then mod.cfg.weapon_keys={} end
            if type(mod.cfg.weapon_keys[targetWp])~="table" then mod.cfg.weapon_keys[targetWp]={} end
            mod.cfg.weapon_keys[targetWp][targetSlot]=code
        else
            mod.cfg[targetSlot]=code
        end
        if targetSlot=="ui_toggle_key" then
            mod.cfg.ui_key_auto=false
        end
        key.cancel()
        key.release_required=true
        if mod.input then
            mod.input.buf=nil
            mod.input.pending_boost=nil
            mod.input.prev_ui_key=true
        end
        return true
    end

    function key.reset(slot,weapon_id)
        local targetSlot=slot or "boost_key"
        local def=key.defaults[targetSlot]
        if not def then return false end
        if weapon_id and type(mod.cfg.weapon_keys)=="table" and type(mod.cfg.weapon_keys[weapon_id])=="table" then
            mod.cfg.weapon_keys[weapon_id][targetSlot]=nil
        else
            mod.cfg[targetSlot]=def
        end
        key.cancel()
        key.release_required=true
        if mod.input then
            mod.input.buf=nil
            mod.input.pending_boost=nil
            mod.input.prev_ui_key=true
        end
        return true
    end

    function key.begin(slot,weapon_id)
        local held={}
        for _,code in ipairs(key.codes) do
            held[code]=key.down(code)
        end
        key.capture={
            slot=slot or "boost_key",
            weapon_id=weapon_id,
            down=held,
            escape=key.down(0x1B),
        }
    end

    function key.poll()
        local cap=key.capture
        if not cap then return false end
        local esc=key.down(0x1B)
        if esc and not cap.escape then
            key.cancel()
            return false
        end
        cap.escape=esc
        for _,code in ipairs(key.codes) do
            local d=key.down(code)
            local fresh=d and not cap.down[code]
            cap.down[code]=d
            if fresh then
                return key.set(cap.slot,code,cap.weapon_id)
            end
        end
        return false
    end

    local function is_core_command(name)
        return name and (
            name:match("^ATTACK_") or name:match("^WEAPON_") or name:match("^MOVE_")
            or name=="DODGE" or name=="ITEM" or name=="DASH" or name=="DASH_TOGGLE"
            or name=="SLINGER_SHOOT" or name=="WP_ON_SLINGER_SHOOT"
            or name=="AIM" or name=="AIM_TOGGLE" or name=="AIM_SHOOTING" or name=="AIM_SHOOTING_TOGGLE"
        )
    end

    local function binding_at(values,i,kind)
        if mod.checked_item then return assert(mod.checked_item(values,i,kind),"key list changed") end
        if kind=="get_size" then return values:get_element(i) end
        return values:call("get_Item",i)
    end
    local function read_game_bindings()
        local empty="00000000-0000-0000-0000-000000000000"
        local mkbEnum,rawEnum={},{}
        local tdMkb=assert(sdk.find_type_definition("app.PlayerKey.MKB"))
        for _,f in ipairs(tdMkb:get_fields()) do
            if f:is_static() then mkbEnum[f:get_data(nil)]=f:get_name() end
        end
        local tdRaw=assert(sdk.find_type_definition("ace.ACE_MKB_KEY.INDEX_Fixed"))
        for _,f in ipairs(tdRaw:get_fields()) do
            if f:is_static() then rawEnum[f:get_data(nil)]=f:get_name() end
        end
        local mgr=assert(sdk.get_managed_singleton("app.GameInputManager"))
        local raw=assert(mgr:call("get_RawKeyDefinitonMkb")):call("get_Values")
        local n=raw:get_size()
        assert(type(n)=="number" and n>0 and n<=512)
        local physical={}
        for i=0,n-1 do
            local v=binding_at(raw,i,"get_size")
            local guid=v:call("get_InstanceGuid"):call("ToString")
            local rname=rawEnum[v:call("get_Key")]
            if guid and rname and vk_aliases[rname] then
                physical[guid]=vk_aliases[rname]
            end
        end
        local values=assert(mgr:call("get_MkbPlayerGameKeyDefData")):call("get_Values")
        local cnt=values:call("get_Count")
        assert(type(cnt)=="number" and cnt>0 and cnt<=512)
        local coreMap,allMap={},{}
        for i=0,cnt-1 do
            local v=binding_at(values,i,"get_Count")
            local cname=mkbEnum[v:call("get_Define")]
            if cname and not cname:match("^DUMMY_") and cname~="MAX" then
                local keys=v:call("get_Key")
                local ksz=keys:get_size()
                assert(type(ksz)=="number" and ksz>=0 and ksz<=512 and ksz%1==0)
                for j=0,ksz-1 do
                    local guid=binding_at(keys,j,"get_size"):call("ToString")
                    local code=guid~=empty and physical[guid]
                    if code then
                        if not allMap[code] then allMap[code]=cname end
                        if is_core_command(cname) and not coreMap[code] then
                            coreMap[code]=cname
                        end
                    end
                end
            end
        end
        return coreMap,allMap
    end

    function key.refresh_game_bindings(force)
        local now=os.clock()
        if not force and now<key.next_scan then return end
        key.next_scan=now+10.0
        local ok,coreMap,allMap=pcall(read_game_bindings)
        if ok and type(coreMap)=="table" then
            key.game_map=coreMap
            key.all_game_map=type(allMap)=="table" and allMap or coreMap
        end
    end

    function key.is_used(code,exclude_slot)
        if code==0x2D or code==0x1B then
            return true,"System"
        end
        if code>=0x70 and code<=0x77 then
            return true,"Game:ShortcutBar (F1-F8)"
        end
        if key.all_game_map and key.all_game_map[code] then
            return true,"Game:"..tostring(key.all_game_map[code])
        end
        for _,s in ipairs({"boost_key","driver_key","reset_key","ui_toggle_key"}) do
            if s~=exclude_slot and mod.cfg[s]==code then
                return true,"WB14:"..s
            end
        end
        if type(mod.cfg.weapon_keys)=="table" then
            for wid,slots in pairs(mod.cfg.weapon_keys) do
                if type(slots)=="table" then
                    for s,sc in pairs(slots) do
                        if s~=exclude_slot and sc==code then
                            return true,"WB14:"..tostring(wid).."."..tostring(s)
                        end
                    end
                end
            end
        end
        return false,nil
    end

    function key.auto_detect_ui_key(force)
        key.refresh_game_bindings(force~=false)
        local picked=nil
        for _,c in ipairs(key.ui_candidates) do
            if key.valid(c) and not key.is_used(c,"ui_toggle_key") then
                picked=c
                break
            end
        end
        if not picked then
            for _,c in ipairs(key.codes) do
                if c~=0x04 and c~=0x05 and c~=0x06 and not key.is_used(c,"ui_toggle_key") then
                    picked=c
                    break
                end
            end
        end
        picked=picked or key.defaults.ui_toggle_key
        local cnt=0
        if key.all_game_map then
            for _ in pairs(key.all_game_map) do cnt=cnt+1 end
        end
        mod.cfg.ui_toggle_key=picked
        mod.cfg.ui_key_auto=true
        key.release_required=false
        key.auto_detect_info={
            key=picked,
            scanned_game=(key.all_game_map~=nil),
            game_keys_count=cnt,
        }
        key._auto_scanned_game=(key.all_game_map~=nil)
        if mod.save_config then mod.save_config() end
        return picked,key.auto_detect_info
    end

    function key.ensure_auto_ui_key()
        if mod.cfg.ui_key_auto==false then return false end
        local cur=mod.cfg.ui_toggle_key
        local invalid=not key.valid(cur)
        local used=(not invalid) and key.is_used(cur,"ui_toggle_key")
        local freshGame=(not key._auto_scanned_game) and (key.all_game_map~=nil)
        if invalid or used or freshGame then
            key.auto_detect_ui_key(false)
            return true
        end
        return false
    end

    function key.reset_all()
        for slot,def in pairs(key.defaults) do
            mod.cfg[slot]=def
        end
        mod.cfg.weapon_keys={}
        mod.cfg.enable_driver_chord=true
        mod.cfg.enable_driver_hotkey=true
        mod.cfg.pad_boost_preset=1
        mod.cfg.pad_driver_preset=1
        mod.cfg.pad_boost_mask=3;mod.cfg.pad_driver_mask=4
        mod.cfg.ui_key_auto=true
        key.cancel()
        key.auto_detect_ui_key(false)
        key.release_required=true
        if mod.input then
            mod.input.buf=nil
            mod.input.pending_boost=nil
        end
        return true
    end

    function key.conflict(slot,weapon_id)
        local wp=weapon_id or (mod.active_plugin and mod.active_plugin.id)
        local bk=key.get("boost_key",wp)
        local dk=key.get("driver_key",wp)
        local rk=key.get("reset_key",wp)
        local uk=key.get("ui_toggle_key",wp)
        if slot=="driver_key" then
            if dk==bk then return "boost_key" end
            if dk==uk then return "ui_toggle_key" end
            if key.game_map and key.game_map[dk] then return key.game_map[dk] end
        elseif slot=="reset_key" then
            if rk==bk then return "boost_key" end
            if rk==dk then return "driver_key" end
            if rk==uk then return "ui_toggle_key" end
            if key.game_map and key.game_map[rk] then return key.game_map[rk] end
        elseif slot=="boost_key" then
            if bk==uk then return "ui_toggle_key" end
            if key.game_map and key.game_map[bk] then return key.game_map[bk] end
        elseif slot=="ui_toggle_key" then
            if uk>=0x70 and uk<=0x77 then return "ShortcutBar (F1-F8)" end
            if uk==bk then return "boost_key" end
            if uk==dk then return "driver_key" end
            if uk==rk then return "reset_key" end
            if key.all_game_map and key.all_game_map[uk] then return key.all_game_map[uk] end
        end
        return nil
    end

    local function draw_slot(t,slot,label,idTag,withAutoDetect,wp)
        local curCode=key.get(slot,wp)
        local capturing=key.capture and key.capture.slot==slot and key.capture.weapon_id==wp
        local suffix=""
        if slot=="ui_toggle_key" then
            suffix=(mod.cfg.ui_key_auto~=false) and (" "..(t.ui_auto_tag or "[Auto]")) or (" "..(t.ui_custom_tag or "[Custom]"))
        end
        imgui.text(label..": "..key.name(curCode,key.defaults[slot])..suffix)
        if capturing then
            imgui.text(t.key_wait or "Press a new key; Esc cancels")
            if imgui.button((t.key_cancel or "Cancel").."###WB14_KCancel_"..idTag) then
                key.cancel()
            end
        elseif not key.capture then
            if imgui.button((t.key_change or "Rebind").."###WB14_KChange_"..idTag) then
                key.begin(slot,wp)
            end
            if withAutoDetect then
                if imgui.same_line then imgui.same_line() end
                if imgui.button((t.ui_auto_detect or "Auto-Detect Unused Key").."###WB14_KAuto_"..idTag) then
                    key.auto_detect_ui_key(true)
                    return true
                end
            end
            if imgui.same_line then imgui.same_line() end
            if (not wp or (mod.cfg.weapon_keys[wp] and mod.cfg.weapon_keys[wp][slot])) and
                imgui.button((wp and t.use_global or t.key_reset or "Reset").."###WB14_KReset_"..idTag) then
                key.reset(slot,wp)
                return true
            end
        end
        return false
    end

    function key.pad_label(t,kind,weapon_id)
        local prefix="pad_"..kind
        local preset=key.pad_get(prefix.."_preset",weapon_id)
        if preset~=4 then return t[prefix.."_opts"][preset or 1] end
        local parts={}
        local mask=key.pad_get(prefix.."_mask",weapon_id)
        for i,name in ipairs(t.pad_actions) do
            if math.floor(mask/2^(i-1))%2==1 then parts[#parts+1]=name end
        end
        if kind=="driver" then parts[#parts+1]=t.attack_pair end
        return table.concat(parts," + ")
    end

    local function draw_pad(t,kind,weapon_id)
        local prefix="pad_"..kind
        local slot=prefix.."_preset"
        local current=key.pad_get(slot,weapon_id)
        local options=t[prefix.."_opts"]
        local shown=current
        if weapon_id then
            local with_global={t.follow_global}
            for _,option in ipairs(options) do with_global[#with_global+1]=option end
            options=with_global
            shown=current and current+1 or 1
        end
        local changed,value=imgui.combo(t[slot]..(weapon_id and ("###WB14_"..prefix.."_"..weapon_id) or ("###WB14_"..prefix)),shown,options)
        if changed then
            if weapon_id then
                if value==1 then key.pad_reset(kind,weapon_id);current=key.pad_get(slot)
                else current=value-1;key.pad_set(slot,current,weapon_id) end
            else current=value;key.pad_set(slot,current) end
        end
        if current==4 then
            local field=prefix.."_mask"
            for i,name in ipairs(t.pad_actions) do
                local bit=2^(i-1)
                local mask=key.pad_get(field,weapon_id)
                local selected=math.floor(mask/bit)%2==1
                local clicked=imgui.checkbox(name.."###WB14_"..field..tostring(weapon_id or "global")..i,selected)
                if clicked and mask~=bit then
                    key.pad_set(field,mask+(selected and -bit or bit),weapon_id)
                    changed=true
                end
            end
            imgui.text(key.pad_label(t,kind,weapon_id))
        end
        if changed then key.release_required=true end
        return changed
    end

    function key.draw(t)
        local changed=false
        if key.poll() then changed=true end

        if draw_slot(t,"ui_toggle_key",t.ui_toggle_key or "Standalone UI Key","UI",true) then changed=true end
        if key.auto_detect_info and imgui.text then
            local info=key.auto_detect_info
            local scanTag=info.scanned_game and ("scanned "..tostring(info.game_keys_count or 0).." game keys") or "offline fallback"
            imgui.text("  ("..scanTag..")")
        end
        if draw_slot(t,"boost_key",t.boost_key or "Boost Hotkey","Boost",false) then changed=true end
        if draw_slot(t,"driver_key",t.driver_key or "Boost Driver Key","Driver",false) then changed=true end
        if draw_slot(t,"reset_key",t.reset_key or "Emergency Reset Key","Reset",false) then changed=true end

        local wp=mod.active_plugin and mod.active_plugin.id
        if wp then
            imgui.text(t.weapon_keys_title.." ("..wp..")")
            if draw_slot(t,"boost_key",t.boost_key,"WpBoost",false,wp) then changed=true end
            if draw_slot(t,"driver_key",t.driver_key,"WpDriver",false,wp) then changed=true end
            imgui.text(t.weapon_pad_title.." ("..wp..")")
            if draw_pad(t,"boost",wp) then changed=true end
            if draw_pad(t,"driver",wp) then changed=true end
        end
        local uc=key.conflict("ui_toggle_key")
        if uc then
            imgui.text((t.key_conflict or "Conflict detected: ")..tostring(uc).." ("..(t.ui_toggle_key or "UI Key")..")")
        end
        local bc=key.conflict("boost_key")
        if bc then
            imgui.text((t.key_conflict or "Conflict detected: ")..tostring(bc).." ("..(t.boost_key or "Boost")..")")
        end
        local dc=key.conflict("driver_key")
        if dc then
            imgui.text((t.key_conflict or "Conflict detected: ")..tostring(dc).." ("..(t.driver_key or "Driver")..")")
        end
        local rc=key.conflict("reset_key")
        if rc then
            imgui.text((t.key_conflict or "Conflict detected: ")..tostring(rc).." ("..(t.reset_key or "Reset")..")")
        end

        local c1,v1=imgui.checkbox((t.enable_driver_chord or "Enable Beta KBM Chord (Boost + LMB + RMB)").."###WB14_KbmChord",mod.cfg.enable_driver_chord~=false)
        if c1 then mod.cfg.enable_driver_chord=v1; changed=true end

        local c2,v2=imgui.checkbox((t.enable_driver_hotkey or "Enable Single-Key Driver Shortcut").."###WB14_DriverHK",mod.cfg.enable_driver_hotkey~=false)
        if c2 then mod.cfg.enable_driver_hotkey=v2; changed=true end

        if imgui.combo then
            imgui.text(t.pad_help)
            if draw_pad(t,"boost") then changed=true end
            if draw_pad(t,"driver") then changed=true end
        end

        if imgui.button((t.key_reset_all or "Restore All Default Keys").."###WB14_KResetAll") then
            key.reset_all()
            changed=true
        end
        if t.key_auto_save then imgui.text(t.key_auto_save) end
        return changed
    end
end
end)()
initialize(mod)
end
