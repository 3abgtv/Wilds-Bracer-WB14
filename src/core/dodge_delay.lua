-- MODULE core/dodge_delay
do
local initialize=(function()
-- Optional Space/Dodge chord window. Disabled on player installs until selected in F9.
-- so slightly late partner key presses (R / Attack) upgrade cleanly into Vault / Special Sheathe / chord attacks,
-- falling back to native dodge if the window expires with no partner input.
return function(mod)
    local dd={
        state=nil,
        installed=false,
        dodge_cmds={},
        sp_chord_cmds={},
        pri_chord_cmds={},
        sec_chord_cmds={},
        interested={},
        primary_dodge_cmd=nil,
        stats={started=0,chord_upgraded=0,fallback_dodges=0,blocked_early_dodge=0},
    }
    mod.dodge_delay=dd
    mod.stats.dodge_delay=dd.stats

    -- 1.x wrote scope 1 even on a fresh install. Only a choice made in the
    -- player build is consent to delay input. Keep the legacy value intact.
    local player=mod.bracer_profiles~=nil
    local key=player and "player_dodge_scope" or "dodge_delay_scope"
    if player then
        local scope=mod.cfg[key]
        mod.cfg[key]=(scope==1 or scope==2) and scope or 3
    end

    local function bind_set(dst,names)
        local t=mod.try_bind_enum
        if not t then return end
        for _,name in ipairs(names) do
            local id=t("app.PlayerCommand.TYPE",name)
            if id~=nil then
                dst[id]=true
                dd.interested[id]=true
            end
        end
    end

    function dd.is_active_for_weapon()
        if player and (not mod.active_plugin or not mod.alive or mod.boost.paused or mod.boost.in_tent) then return false end
        if not (mod.cfg and mod.cfg.enabled) then return false end
        if (mod.cfg.dodge_delay_ms or 35)<=0 then return false end
        local scope=mod.cfg[key] or (player and 3 or 1)
        if scope~=1 and scope~=2 then return false end
        if scope==2 then return true end
        local wp=mod.cache and mod.cache.wp_type
        return wp==10 or wp==3 -- Insect Glaive (10) & Long Sword (3)
    end

    local function rolling(cat,idx)
        return cat==1 and type(idx)=="number" and idx>=19 and idx<=23
    end

    function dd.clear()
        dd.state=nil;dd.until_time=nil
    end

    function dd.on_action_enter(cat,idx)
        -- Any accepted action invalidates the old command. Never replay it
        -- after a native dodge, even if it started inside the chord window.
        dd.state=nil
        if rolling(cat,idx) then dd.until_time=os.clock()+.12 end
    end

    function dd.step(now)
        now=now or os.clock()
        if not dd.is_active_for_weapon() or not mod.input or mod.boost.paused or not mod.cache.hunter
            or (mod.input.is_ui_open and mod.input.is_ui_open())
            or (mod.hotkey and mod.hotkey.capture) then
            dd.clear()
            return
        end

        local edge=mod.input.edge or {}
        local down=mod.input.down or {}
        local s=dd.state
        if dd.weapon~=mod.cache.wp_type then
            dd.weapon=mod.cache.wp_type;dd.clear();s=nil
        end
        if dd.until_time and now<dd.until_time then return end

        if s then
            if s.mode=="delaying" then
                local partner=nil
                if down.special then partner="special"
                elseif down.primary then partner="primary"
                elseif down.secondary then partner="secondary" end
                if partner and now<=s.expire then
                    dd.state={mode="chord",partner=partner,expire=now+.055,seq=mod.input.action_seq}
                    dd.stats.chord_upgraded=dd.stats.chord_upgraded+1
                    return
                end
                if now>=s.expire or edge.dodge then
                    if now-s.expire>.12 then dd.clear();return end
                    dd.state={mode="fallback_dodge",expire=now+.050,seq=mod.input.action_seq}
                    dd.stats.fallback_dodges=dd.stats.fallback_dodges+1
                    return
                end
            elseif now>=s.expire then
                dd.state=nil
            end
            return
        end

        if edge.dodge and mod.is_weapon_drawn() then
            local _,cat,idx=mod.current_action(mod.cache.hunter)
            if rolling(cat,idx) then return end
            if not down.special and not down.primary and not down.secondary then
                local ms=math.max(10,math.min(250,mod.cfg.dodge_delay_ms or 35))
                dd.state={
                    mode="delaying",
                    started=now,
                    expire=now+(ms/1000.0),
                    seq=mod.input.action_seq,
                }
                dd.stats.started=dd.stats.started+1
            end
        end
    end

    function dd.install()
        if dd.installed then return true end
        bind_set(dd.dodge_cmds,{"DODGE","DODGE_NEUTRAL","DODGE_FRONT","DODGE_BACK","DODGE_LEFT","DODGE_RIGHT","KEEP_DODGE"})
        dd.primary_dodge_cmd=mod.try_bind_enum and mod.try_bind_enum("app.PlayerCommand.TYPE","DODGE") or nil
        bind_set(dd.sp_chord_cmds,{"DODGE_ATTACK_03","ATTACK_SP_02"})
        bind_set(dd.pri_chord_cmds,{"ATTACK_00","ATTACK_00_01"})
        bind_set(dd.sec_chord_cmds,{"ATTACK_01","ATTACK_00_01"})

        if mod.input and mod.input.add_action_listener then
            mod.input.add_action_listener(dd.on_action_enter)
        end

        if mod.command_result and mod.command_result.add_handler then
            mod.command_result.add_handler("dodge_delay",function()
                if not dd.state or not dd.is_active_for_weapon() then return nil end
                if mod.input and mod.input.is_ui_open and mod.input.is_ui_open() then return nil end
                return dd.state
            end,function(ticket,cmd,opt,cur)
                if not ticket or ticket~=dd.state or ticket.seq~=mod.input.action_seq or not dd.is_active_for_weapon() then return nil end
                if ticket.mode~="delaying" and os.clock()>=ticket.expire then dd.state=nil;return nil end
                if ticket.mode=="delaying" then
                    if dd.dodge_cmds[cmd] then
                        if cur==true then dd.stats.blocked_early_dodge=dd.stats.blocked_early_dodge+1 end
                        return false
                    end
                elseif ticket.mode=="chord" then
                    if dd.dodge_cmds[cmd] then return false end
                    if ticket.partner=="special" and dd.sp_chord_cmds[cmd] then return true end
                    if ticket.partner=="primary" and dd.pri_chord_cmds[cmd] then return true end
                    if ticket.partner=="secondary" and dd.sec_chord_cmds[cmd] then return true end
                elseif ticket.mode=="fallback_dodge" then
                    if cmd==dd.primary_dodge_cmd or (dd.dodge_cmds[cmd] and cur==true) then
                        dd.state=nil;dd.until_time=os.clock()+.085
                        return true
                    end
                end
                return nil
            end,dd.interested)
        end

        dd.installed=true
        return true
    end

    function dd.draw(t)
        local changed=false
        if imgui.separator then imgui.separator() end
        imgui.text(t.dodge_delay_title or "Beta Space / Dodge Chord Delay")
        if imgui.combo then
            local opts=t.dodge_delay_opts or {"Insect Glaive & Long Sword (Beta Default)","All Weapons","Disabled"}
            if player then
                opts=mod.cfg.language=="en" and {"Insect Glaive and Long Sword","All integrated weapons","Off (default)"}
                    or {"操虫棍和太刀","所有已接入武器","关闭（默认）"}
            end
            local cs,vs=imgui.combo((t.dodge_delay_scope or "Apply Scope").."###WB14_DodgeScope",mod.cfg[key] or 1,opts)
            if cs and (vs==1 or vs==2 or vs==3) then mod.cfg[key]=vs;dd.clear();changed=true end
        end
        if player and mod.cfg[key]==3 then return changed end
        local curMs=math.floor((mod.cfg.dodge_delay_ms or 35)+0.5)
        local cm,vm=imgui.slider_float((t.dodge_delay_ms or "Delay Window (ms)").."###WB14_DodgeMs",curMs,20.0,150.0)
        if cm then
            mod.cfg.dodge_delay_ms=math.floor(vm+0.5)
            changed=true
        end
        if t.dodge_delay_help and imgui.text then
            imgui.text(t.dodge_delay_help)
        end
        return changed
    end
end
end)()
initialize(mod)
end
