-- MODULE weapons/wp10_insect_glaive
do
local initialize=(function()
-- Wp10 Insect Glaive (操虫棍) Boost Bracer plugin based on Beta guide & Retail schema.
return function(mod)
    local p={
        id="wp10",
        wp_type=10, -- app.WeaponDef.TYPE.ROD
        short_tag="Wp10 虫棍",
        name="Insect Glaive",
        name_zh="操虫棍 (Insect Glaive)",
        bank_id=9600,
        bank_path="wb_boost/wp10/wb10_ex.motbank",
        bank_part=nil,
        ready=false,
        action_map={},
        slot=1,
        aerial_speed=1.20,
        tornado_mv=1.25,
        thrust_mv=1.25,
        spiral_mv=1.35,
        kinsect_combo_mv=1.20,
        stats={
            gestures=0, spirals=0, kinsect_slashes=0,
            offsets=0, multi_extracts=0, powder_triggers=0, aerial_boosts=0,
        },
        state={
            stage=nil,          -- "gesture" | "spiral" | "kinsect_slash" | "preview"
            mot_id=nil,
            end_frame=0.0,
            carrier_action=nil,
            speed_applied=false,
            powder_fired=false,
            triple_up=false,
            charge_lv=0,
            kinsect_charge=0.0,
            preview_id=nil,
        },
    }

    local TORNADO_CLASSES={cBatonSpinSlashSuper=true,cBatonWSlashSuper=true}
    local DESC_SLASH_CLASSES={cHoldAttack=true,cHoldAttackSuper=true}
    local AERIAL_CLASSES={cSelfJump=true,cSelfJumpNoCombo=true,cBatonJMoveSlash=true,cBatonJMoveSlashSuper=true,cBatonJSlash=true,cBatonJSlashSuper=true}
    local INSECT_CLASSES={cInsectAttackPenetrate=true,cGunShot=true,cGunShotAim=true,cGunShotAir=true,cAimAttack=true,cAimAttackAir=true}
    local TORNADO_CANCEL_FRAME=26.0
    local DESC_CANCEL_FRAME=24.0

    local Wp10Catalog={
        {0,"wpEX10_00_000",110},{1,"wpEX10_00_000",110},{2,"wpEX10_00_002",104},{3,"wpEX10_00_002",104},
        {4,"wpEX10_00_004",130},{5,"wpEX10_00_004",130},{8,"wpEX10_00_010",274},{10,"wpEX10_00_012",217},
        {15,"wpEX10_00_015",150},{16,"wpEX10_00_016",150},{20,"wpEX10_00_020",218},{23,"wpEX10_00_023",62},
        {24,"wpEX10_00_024",150},{30,"wpEX10_00_030",126},{31,"wpEX10_00_031",204},{32,"wpEX10_00_032",169},
        {33,"wpEX10_00_033",165},{34,"wpEX10_00_034",183},{40,"wpEX10_00_040",45},{41,"wpEX10_00_041",84},
        {43,"wpEX10_00_043",45},{44,"wpEX10_00_044",84},{46,"wpEX10_00_046",45},{47,"wpEX10_00_047",84},
        {49,"wpEX10_00_049",45},{50,"wpEX10_00_050",81},{51,"wpEX10_00_051_Loop",30},{52,"wpEX10_00_052",45},
        {53,"wpEX10_00_053",81},{54,"wpEX10_00_054_Loop",30},{56,"wpEX10_00_056",271},{57,"wpEX10_00_057",243},
        {60,"wpEX10_00_060",22},{61,"wpEX10_00_061",20},{62,"wpEX10_00_062",67},{63,"wpEX10_00_063",27},
        {64,"wpEX10_00_064",21},{65,"wpEX10_00_065",22},{66,"wpEX10_00_066",23},{67,"wpEX10_00_067",18},
        {70,"wpEX10_00_070",45},{71,"wpEX10_00_071",17},{72,"wpEX10_00_072",10},
    }

    local function scan_actions(ctrl)
        p.action_map={}
        if not ctrl then return end
        for cat=0,12 do
            local okN,n=pcall(function() return ctrl:call("getActionNum",cat) end)
            if okN and type(n)=="number" and n>0 and n<4096 then
                for idx=0,n-1 do
                    local okA,act=pcall(function() return ctrl:call("getAction",cat,idx) end)
                    if okA and act then
                        local nm=mod.typename(act) or ""
                        local short=nm:match("([^.]+)$") or nm
                        if short~="" and not p.action_map[short] then
                            p.action_map[short]={cat=cat,idx=idx}
                        end
                    end
                end
            end
        end
    end

    local function request_carrier(shortName)
        local entry=p.action_map[shortName]
        local h=mod.cache.hunter
        if not (entry and h) then return false end
        if mod.input and mod.input.mark_self_request then mod.input.mark_self_request() end
        local aidTD=sdk.find_type_definition("ace.ACTION_ID")
        local ok=false
        if aidTD and ValueType and ValueType.new and sdk.set_native_field then
            ok=pcall(function()
                local aid=ValueType.new(aidTD)
                sdk.set_native_field(aid,aidTD,"_Category",entry.cat)
                sdk.set_native_field(aid,aidTD,"_Index",entry.idx)
                h:call("changeActionRequest",0,aid,false)
            end)
        end
        if not ok and mod.cache.action_ctrl then
            ok=pcall(function() mod.cache.action_ctrl:call("changeActionRequest",entry.cat,entry.idx) end)
        end
        return ok
    end

    local function play_ex(motId,endFrame,stageName,carrierShort)
        local layer=mod.cache.layer
        if not (p.ready and layer) then return false end
        if carrierShort then request_carrier(carrierShort) end
        local ok=pcall(function()
            layer:call("changeMotion(System.UInt32, System.UInt32, System.Single)",p.bank_id,motId,0.0)
        end)
        if not ok then
            ok=pcall(function() layer:call("changeMotion",p.bank_id,motId,0.0) end)
        end
        if ok then
            p.state.stage=stageName
            p.state.mot_id=motId
            p.state.end_frame=endFrame or 120
            local act=mod.current_action(mod.cache.hunter)
            p.state.carrier_action=act
            if (stageName=="spiral" or stageName=="kinsect_slash") and mod.input and mod.input.begin_ex_window then
                mod.input.begin_ex_window("wp10_"..stageName)
            end
        end
        return ok
    end

    local function restore_speed()
        if p.state.speed_applied and mod.cache.hunter then
            pcall(function() mod.cache.hunter:call("set_ActionMotionSpeed",1.0) end)
            p.state.speed_applied=false
        end
    end

    local function sync_handling()
        local hnd=mod.cache.handling
        if not hnd then return end
        local tripleT=mod.scalar(pcall(function() return hnd:get_field("TrippleUpTimer") end) and hnd:get_field("TrippleUpTimer") or 0) or 0
        p.state.triple_up=tripleT>0.0
        local okC,clv=pcall(function() return hnd:get_field("ChargeAttackLv") end)
        p.state.charge_lv=(okC and mod.valid(clv)) and clv or 0
        local okIC,ict=pcall(function() return hnd:get_field("InsectChargeTimer") end)
        p.state.kinsect_charge=(okIC and mod.scalar(ict)) or 0.0
    end

    local function trigger_multi_extract(hnd)
        if not hnd then return end
        local okI,ins=pcall(function() return hnd:call("get_Insect") or hnd:get_field("_Insect") end)
        if okI and ins then
            pcall(function() ins:set_field("IsAimAttackTrippleExtraGet",true) end)
        end
        pcall(function() hnd:set_field("IsChargePreSucess",true) end)
        p.stats.multi_extracts=p.stats.multi_extracts+1
    end

    function p.install(m)
        -- Hook Descending Thrust landing & Kinsect extract penetrate for multi-extract enhancement during Boost
        local mPen=mod.try_bind_method("app.Wp10Action.cInsectAttackPenetrate","doEnter")
        if mPen then
            sdk.hook(mPen,function(args)
                if mod.alive and mod.active_plugin==p and mod.boost.is_active() then
                    trigger_multi_extract(mod.cache.handling)
                    if p.state.kinsect_charge>0 then p.stats.powder_triggers=p.stats.powder_triggers+1 end
                end
            end,function(ret) return ret end)
        end
    end

    function p.on_activate(m)
        local motion=mod.cache.motion
        if motion and mod.motion_banks then
            local okB,part=pcall(mod.motion_banks.attach,motion,"wb10_ex",p.bank_path,{p.bank_id},p.id)
            if okB and part then
                p.bank_part=part
                p.ready=true
            else
                p.ready=false
                mod.fail("wp10.attach",part)
            end
        end
        scan_actions(mod.cache.action_ctrl)
    end

    function p.on_teardown(m,reason)
        restore_speed()
        if mod.input and mod.input.clear_ex_window then mod.input.clear_ex_window() end
        p.state.stage=nil;p.state.mot_id=nil;p.state.carrier_action=nil;p.state.preview_id=nil
        p.bank_part=nil
        p.ready=false
    end

    function p.on_emergency_reset(m)
        restore_speed()
        if mod.input and mod.input.clear_ex_window then mod.input.clear_ex_window() end
        p.state.stage=nil;p.state.mot_id=nil;p.state.preview_id=nil
        if mod.cache.hunter then pcall(function() mod.cache.hunter:call("setBaseActionToIdle") end) end
    end

    function p.trigger_gesture(seamless)
        local drawn=mod.is_weapon_drawn()
        local mot=drawn and 0 or 4 -- wpEX10_00_000 (drawn) / 004 (stowed)
        local ok=play_ex(mot,drawn and 110 or 130,"gesture",seamless and nil or (drawn and "cIdle" or nil))
        if ok then p.stats.gestures=p.stats.gestures+1 end
        return ok
    end

    function p.trigger_spiral()
        if not mod.boost.is_active() and not mod.boost.can_activate() then return false end
        if not mod.boost.is_active() then
            if not mod.boost.activate("boost_driver",false) then return false end
        else
            mod.boost.activate("boost_driver_refresh",true)
        end
        local carrier=p.action_map["cHoldAttackSuper"] and "cHoldAttackSuper" or (p.action_map["cBatonUSlashSuper"] and "cBatonUSlashSuper" or "cIdle")
        if play_ex(8,274,"spiral",carrier) then -- wpEX10_00_010 Boosted Offset Spiral
            p.stats.spirals=p.stats.spirals+1
            return true
        end
        return false
    end

    function p.trigger_kinsect_slash()
        if play_ex(24,150,"kinsect_slash","cBatonSSlashSuper") then -- wpEX10_00_024 Kinsect Slash Combo
            p.stats.kinsect_slashes=p.stats.kinsect_slashes+1
            trigger_multi_extract(mod.cache.handling)
            return true
        end
        return false
    end

    function p.is_offset_window(m,act,cat,idx,short,frame)
        if p.state.stage=="spiral" then
            return frame>=10.0 and frame<=48.0
        end
        if mod.boost.is_active() and DESC_SLASH_CLASSES[short] then
            if p.state.charge_lv>=2 then
                return frame>=8.0 and frame<=46.0
            end
            return frame>=10.0 and frame<=34.0
        end
        return false
    end

    function p.on_offset_success(m,act,frame)
        p.stats.offsets=p.stats.offsets+1
    end

    function p.get_damage_mod(m,hit,atk,boosted)
        if p.state.stage=="spiral" then
            return {mv_scale=p.spiral_mv,skip_base_boost=true}
        elseif p.state.stage=="kinsect_slash" then
            return {mv_scale=p.kinsect_combo_mv}
        end
        if not boosted then return nil end
        local _,_,_,short=mod.current_action(mod.cache.hunter)
        if TORNADO_CLASSES[short] then
            return {mv_scale=p.tornado_mv,skip_base_boost=true}
        elseif short=="cBatonJDiveAttack" then
            return {mv_scale=p.thrust_mv,skip_base_boost=true}
        end
        return nil
    end

    function p.on_attack_hit(m,hit,act)
        if not mod.boost.is_active() then return end
        local _,_,_,short=mod.current_action(mod.cache.hunter)
        if short=="cBatonJDiveAttack" or p.state.stage=="kinsect_slash" then
            trigger_multi_extract(mod.cache.handling)
        end
    end

    function p.on_cancel_check(m,ctrl,cancelIdx)
        -- Allow Descending Slash to cancel after hit 1 when Boosted
        if mod.boost.is_active() then
            local _,_,_,short=mod.current_action(mod.cache.hunter)
            if DESC_SLASH_CLASSES[short] and mod.cache.layer then
                local f=mod.scalar(pcall(function() return mod.cache.layer:call("get_Frame") end) and mod.cache.layer:call("get_Frame") or 0) or 0
                if f>=24.0 then return true end
            end
        end
        return nil
    end

    function p.on_tick(m,now)
        sync_handling()
        local act,cat,idx,short=mod.current_action(mod.cache.hunter)
        local layer=mod.cache.layer

        -- 3-Extract + Boost aerial attack speed bonus
        if mod.boost.is_active() and p.state.triple_up and AERIAL_CLASSES[short] then
            if not p.state.speed_applied and mod.cache.hunter then
                pcall(function() mod.cache.hunter:call("set_ActionMotionSpeed",p.aerial_speed) end)
                p.state.speed_applied=true
                p.stats.aerial_boosts=p.stats.aerial_boosts+1
            end
        else
            restore_speed()
        end

        -- Boosted Kinsect Harvest / GunShot pierce & powder tracking
        if mod.boost.is_active() and INSECT_CLASSES[short] then
            if p.state.kinsect_charge>0 and not p.state.powder_fired then
                p.state.powder_fired=true
                p.stats.powder_triggers=p.stats.powder_triggers+1
            end
        else
            p.state.powder_fired=false
        end

        -- Active EX stage progression (using layer clock on native Bank 9600)
        if p.state.stage and layer then
            local bid=layer:call("get_MotionBankID")
            local f=layer:call("get_Frame") or 0.0
            if bid==p.bank_id then
                -- Boosted Offset Spiral follow-up window (Dodge / Primary -> Kinsect Slash Combo, Secondary -> Tornado Slash / Overhead Smash)
                if p.state.stage=="spiral" and f>=48.0 then
                    local fu=mod.input.consume_followup and mod.input.consume_followup({"dodge","primary","secondary"})
                    if fu=="dodge" then
                        p.state.stage=nil;p.state.mot_id=nil
                        if mod.input.clear_ex_window then mod.input.clear_ex_window() end
                        return
                    elseif fu=="primary" or mod.input.attack_down("primary") then
                        p.trigger_kinsect_slash();return
                    elseif fu=="secondary" or mod.input.attack_down("secondary") then
                        p.state.stage=nil;p.state.mot_id=nil
                        if mod.input.clear_ex_window then mod.input.clear_ex_window() end
                        request_carrier(p.state.triple_up and "cBatonSpinSlashSuper" or "cBatonFSlash")
                        return
                    end
                end
                if f>=(p.state.end_frame-1.5) then
                    p.state.stage=nil;p.state.mot_id=nil
                    if mod.input and mod.input.clear_ex_window then mod.input.clear_ex_window() end
                end
            else
                -- Carrier exited naturally
                p.state.stage=nil;p.state.mot_id=nil
                if mod.input and mod.input.clear_ex_window then mod.input.clear_ex_window() end
            end
        end

        -- Handle buffered Boost / Driver inputs
        local cmd=mod.input.peek()
        if cmd=="boost" then
            if TORNADO_CLASSES[short] or DESC_SLASH_CLASSES[short] then
                if mod.boost.can_activate() then
                    mod.input.consume("boost")
                    mod.boost.activate("mid_combo_seamless",false)
                end
            elseif short=="cIdle" or short=="cMove" or not mod.is_weapon_drawn() then
                mod.input.consume("boost")
                if mod.boost.is_active() then
                    mod.boost.deactivate(true,"manual_toggle")
                elseif mod.boost.can_activate() then
                    if mod.boost.activate("gesture",false) then
                        p.trigger_gesture(false)
                    end
                end
            end
        elseif cmd=="driver" then
            if short=="cIdle" or short=="cMove" then
                mod.input.consume("driver")
                p.trigger_spiral()
            elseif TORNADO_CLASSES[short] or DESC_SLASH_CLASSES[short] then
                local gate=TORNADO_CLASSES[short] and TORNADO_CANCEL_FRAME or DESC_CANCEL_FRAME
                local cf=layer and mod.scalar and mod.scalar(pcall(function() return layer:call("get_Frame") end) and layer:call("get_Frame") or 0) or 0
                if cf>=gate then
                    mod.input.consume("driver")
                    p.trigger_spiral()
                end
            end
        end
    end

    function p.draw_hud_badge(m,font,x,y,sc)
        if not font then return end
        local txt=string.format("%s%s",p.state.triple_up and "3灯 " or "",p.state.stage or "ready")
        d2d.text(font,txt,x-76*sc,y-4*sc,p.state.triple_up and 0xFFFFD066 or 0xFFB8C0C8)
    end

    function p.draw_menu(m,t)
        imgui.text(string.format("Bank %d Ready: %s | 3-Extract: %s | Stage: %s",p.bank_id,tostring(p.ready),tostring(p.state.triple_up),tostring(p.state.stage or "idle")))
        imgui.text(string.format("Gestures %d | Spirals %d | KinsectCombo %d | Offsets %d | MultiExtract %d | AerialBoost %d",
            p.stats.gestures,p.stats.spirals,p.stats.kinsect_slashes,p.stats.offsets,p.stats.multi_extracts,p.stats.aerial_boosts))
        local dName=m.hotkey and m.hotkey.name(m.hotkey.get("driver_key",p.id),m.hotkey.defaults.driver_key) or "Z"
        if imgui.button("Trigger Boosted Offset Spiral ("..dName..")###Wp10Spiral") then p.trigger_spiral() end
        if imgui.button("Trigger Kinsect Slash Combo (24)###Wp10KCombo") then p.trigger_kinsect_slash() end
        local cr,nv=imgui.slider_float("EX Slot (1-43)###Wp10Slot",p.slot,1,#Wp10Catalog)
        if cr then p.slot=math.floor(nv+0.5) end
        local cur=Wp10Catalog[p.slot]
        imgui.text(string.format("Slot %d: ID %d (%s, %df)",p.slot,cur[1],cur[2],cur[3]))
        if imgui.button("Preview Selected EX Motion###Wp10Preview") then
            play_ex(cur[1],cur[3],"preview",nil)
        end
    end

    p.catalog=Wp10Catalog
    mod.register_weapon(p)
end
end)()
initialize(mod)
end
