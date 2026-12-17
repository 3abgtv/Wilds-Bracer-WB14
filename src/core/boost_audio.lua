-- MODULE core/boost_audio
do
local initialize=(function()
-- Shared L0 Boost/Gauntlet/HUD event audio router using Human_Common_Gauntlet & GUI_Cmn_2_00_00 Wwise banks.
return function(mod)
    local LOAD="requestDynamicLoad(soundlib.SoundContainableUserData)"
    local UNLOAD="requestDynamicUnload(soundlib.SoundContainableUserData)"
    local PLAY="trigger(soundlib.SoundTriggerInfo)"

    local BANKS={
        pursuit={user="ls_boost/sound/ls_wb14_ex026.user",
            bank="sound/wwise/ls_wb14_ex026.sbnk",id=0x7b9fec11},
        gauntlet={
            user="wb_boost/sound/wb14_gauntlet.user",
            bank="sound/wwise/wb14_gauntlet.sbnk",
            id=0xd795df8e,
        },
        hud={
            user="wb_boost/sound/wb14_hud_gui025000.user",
            bank="sound/wwise/wb14_hud_gui025000.sbnk",
            id=0x339babf2,
        },
    }

    local CUES={
        ex026={bank="pursuit",trigger=0x2f5abbac,event=0x09ce264a,ttl=20/60},
        on_arm={bank="gauntlet",trigger=0x83c38017,event=0x9beb3ebb,joint=0x28a88b85,ttl=2.2},
        off_arm={bank="gauntlet",trigger=0x3d1a2ecb,event=0xffecdbb4,joint=0x28a88b85,ttl=2.0},
        on_flash={bank="gauntlet",trigger=0x7d430135,event=0x19a77cd8,ttl=3.2},
        off_flash={bank="gauntlet",trigger=0x7b59e949,event=0xefc541e0,ttl=2.2},
        off_stop={bank="gauntlet",trigger=0x7b59e949,event=0x174ec55d,ttl=1.8},
        boost_charge={bank="gauntlet",trigger=0x7542822e,event=0xa7c7f47d,ttl=2.0},
        boost_pulse={bank="gauntlet",trigger=0x479a7be1,event=0xf4a0010b,ttl=2.0},
        hud_open={bank="hud",trigger=0xff685958,event=0x7aad86c6,ttl=1.5},
        hud_stock={bank="hud",trigger=0xb8643065,event=0xe4c37977,ttl=1.5},
        hud_active={bank="hud",trigger=0x8e91796d,event=0xfc380403,ttl=1.5},
        hud_warn={bank="hud",trigger=0x9bbe4915,event=0xf053b95a,ttl=1.5},
        hud_end={bank="hud",trigger=0x8391a859,event=0xaa36cbfc,ttl=1.5},
    }

    local ba={
        ready=false,disabled=false,bound=false,
        owner=nil,container=nil,template=nil,
        banks={},active={},seen_serials={},
        last_serial=nil,last_active=false,
        stats={ready=false,banks=0,plays=0,verified=0,missed=0,stops=0,hosted_routed=0,error=nil},
    }
    mod.boost_audio=ba
    mod.stats.boost_audio=ba.stats

    -- Preserve explicit opt-outs. Still wait for a stable local hunter before loading.
    ba.request={gauntlet=mod.cfg.audio_arm~=false,hud=mod.cfg.audio_hud~=false}
    if mod.cfg.audio_trial_once then
        mod.cfg.audio_trial_once=false
        if mod.save_config() then
            mod.cfg.boost_audio=true
            ba.request.gauntlet=true;ba.request.hud=true
        end
    end
    local function wanted()
        return mod.alive==true and mod.cfg and mod.cfg.enabled~=false and mod.cfg.boost_audio~=false
            and (ba.request.gauntlet or ba.request.hud) and not ba.disabled and mod.active_plugin~=nil
            and mod.active_plugin.external_gauntlet~=true
            and mod.cache and mod.cache.hunter~=nil and mod.cache.go~=nil
    end

    local function live(o) return o and (not mod.live or mod.live(o)) end
    local function item(list,index,kind)
        if mod.checked_item then return mod.checked_item(list,index,kind) end
        if kind=="get_Count" then return list:call("get_Item",index) end
        return list:get_element(index)
    end
    local function bank_matches(bank,target)
        local path=live(bank) and bank:call("get_ResourcePath")
        return type(path)=="string" and path:lower():gsub("\\","/")==target
    end

    local function is_bank_registered(container,target)
        local list=live(container) and container:call("get_BankResourceList")
        if not live(list) then return false end
        local cnt=list:call("get_Count") or 0
        for i=0,math.min(cnt,256)-1 do
            if mod.vfx_sfx and mod.vfx_sfx.matches_bank then
                if mod.vfx_sfx.matches_bank(list,i,bank_matches,target) then return true end
            else
                local b=item(list,i,"get_Count")
                if b and bank_matches(b,target) then return true end
            end
        end
        return false
    end

    local function bind_api()
        if ba.bound then return true end
        if not (sdk and sdk.typeof and sdk.find_type_definition) then return false end
        ba.container_type=sdk.typeof("soundlib.SoundContainer")
        for _,m in ipairs({LOAD,UNLOAD,PLAY}) do
            if mod.bind_method then pcall(mod.bind_method,"soundlib.SoundContainer",m) end
        end
        local td=sdk.find_type_definition("soundlib.SoundManager")
        if td then
            ba.stop_method=td:get_method("stopEventByRequestId(via.GameObject, System.UInt32, System.UInt32)")
            ba.requests_field=td:get_field("_RequestInfoDict")
        end
        ba.bound=ba.container_type~=nil
        return ba.bound
    end

    local function acquire_template(container)
        if live(ba.template) then return ba.template end
        local okL,lists=pcall(function() return container:call("get_AllTriggerInfoListData") end)
        if okL and live(lists) then
            local cnt=lists:call("get_Count") or 0
            for i=0,math.min(cnt,128)-1 do
                local data=item(lists,i,"get_Count")
                local list=live(data) and data:call("get_TriggerInfoList")
                if live(list) then
                    local len=list:call("get_Length") or 0
                    for j=0,math.min(len,256)-1 do
                        local info=item(list,j,"get_Length")
                        local valid,yes=pcall(function() return live(info) and info:call("get_Valid") end)
                        if valid and yes==true then
                            local okC,cloned=pcall(function() return info:call("MemberwiseClone()"):add_ref() end)
                            if okC and live(cloned) then
                                cloned:set_field("_StopOnEffectVanished",false)
                                cloned:set_field("_OffsetGameObj","")
                                ba.template=cloned
                                return cloned
                            end
                        end
                    end
                end
            end
        end
        return nil
    end

    local function stop_entry(e,fade)
        if not e or e.stopped then return end
        e.stopped=true
        if e.id and ba.stop_method and live(e.go) then
            pcall(ba.stop_method.call,ba.stop_method,nil,e.go,e.id,fade or 45)
            ba.stats.stops=ba.stats.stops+1
        end
    end

    local function stop_cue_channel(cueKey)
        local prev=ba.active[cueKey]
        if prev then
            stop_entry(prev,35)
            ba.active[cueKey]=nil
        end
    end

    function ba.stop()
        for k,e in pairs(ba.active) do
            stop_entry(e,35)
            ba.active[k]=nil
        end
    end

    function ba.release()
        ba.stop()
        ba.candidate=nil;ba.hunter=nil;ba.since=nil;ba.frames=0;ba.next_check=nil
        ba.stats.gauntlet=false;ba.stats.hud=false
        local c=ba.container
        for key,entry in pairs(ba.banks) do
            if live(c) and entry.requested and live(entry.data) then
                pcall(c.call,c,UNLOAD,entry.data)
            end
            ba.banks[key]=nil
        end
        ba.owner=nil
        ba.container=nil
        ba.template=nil
        ba.ready=false
        ba.pursuit_owner=nil;ba.request.pursuit=nil;ba.pursuit_fault=nil
        ba.last_clip=nil;ba.last_serial=nil
        ba.last_active=false
        ba.seen_serials={}
        ba.stats.ready=false
        ba.stats.banks=0
    end

    function ba.on_weapon_switch()
        ba.release()
    end

    local function drop_bank(key)
        local entry=ba.banks[key]
        if not entry then return end
        for channel,e in pairs(ba.active) do
            if e.bank==key then stop_entry(e,35);ba.active[channel]=nil end
        end
        if live(ba.container) and entry.requested and live(entry.data) then
            pcall(ba.container.call,ba.container,UNLOAD,entry.data)
        end
        ba.banks[key]=nil;ba.stats[key]=false
    end

    function ba.is_ready(bankKey)
        if not wanted() or not live(ba.template) or not live(ba.container) or not live(ba.owner) or not live(ba.hunter)
            or (mod.live and not mod.input_weapon_is_current(ba.hunter)) or not mod.same(ba.owner,mod.cache.go)
            or not mod.same(ba.hunter,mod.cache.hunter) then return false end
        if bankKey then
            if not ba.request[bankKey] then return false end
            local b=ba.banks[bankKey]
            return b~=nil and b.ready==true
        end
        return ba.ready==true
    end

    local function prepare_bank(container,bankKey,now)
        local spec=BANKS[bankKey]
        local entry=ba.banks[bankKey]
        if not entry then
            entry={key=bankKey,spec=spec,started=now,ready=false,requested=false,validated=false,data=nil}
            ba.banks[bankKey]=entry
        end
        if entry.ready then return true end
        if now-entry.started>8 then error("Bank timeout: "..bankKey) end
        if entry.next_check and now<entry.next_check then return false end
        entry.next_check=now+((now-entry.started)>2.0 and 1.0 or 0.05)

        if not entry.data and sdk and sdk.create_userdata then
            local okU,ud=pcall(function() return sdk.create_userdata("soundlib.SoundBankListData",spec.user):add_ref() end)
            if okU and ud then entry.data=ud end
        end
        if not live(entry.data) or not live(container) then return false end

        if not entry.validated then
            local okB,list=pcall(function() return entry.data:get_field("_BankList") end)
            if not (okB and live(list)) then return false end
            local len=list:call("get_Length") or 0
            if len~=1 or not bank_matches(item(list,0,"get_Length"),spec.bank) then
                error("Unexpected WB14 bank list path: "..spec.user)
            end
            entry.validated=true
        end

        if is_bank_registered(container,spec.bank) then
            entry.ready=true
            return true
        end
        if not entry.requested then
            if container:call(LOAD,entry.data)==false then error("Bank rejected: "..bankKey) end
            entry.requested=true
        end
        return false
    end

    local function prepare(now,s)
        local go=s.go
        if not ba.container then
            if now<(ba.next_check or 0) then return end
            ba.next_check=now+.5
            if not bind_api() then return end
            local c=go:call("getComponent(System.Type)",ba.container_type)
            if not live(c) or not acquire_template(c) then return end
            ba.container=c;ba.owner=go
        end
        local function load(key)
            if not ba.request[key] then drop_bank(key);return false end
            local ok,result=pcall(prepare_bank,ba.container,key,now)
            if not ok then
                if key=="pursuit" then ba.pursuit_fault=true end
                ba.stats.error=key..": "..tostring(result)
                ba.request[key]=false;drop_bank(key)
                if mod.fail then mod.fail("boost_audio."..key,result) end
                return false
            end
            return result==true
        end
        local g,h=load("gauntlet"),load("hud")
        ba.request.pursuit=s.weapon_id=="wp03" and ba.request.gauntlet and ba.stop_method~=nil and not ba.pursuit_fault
        local ls=load("pursuit")
        ba.stats.pursuit=ls
        ba.stats.gauntlet=g;ba.stats.hud=h
        ba.stats.banks=(g and 1 or 0)+(h and 1 or 0)+(ls and 1 or 0)
        ba.ready=g or h or ls;ba.stats.ready=ba.ready
    end

    local function dispatch_cue(cueKey,cue,now)
        if not (live(ba.container) and live(ba.template) and mod.cache and live(ba.owner)
            and mod.same(ba.owner,mod.cache.go)) then return false end
        local bank=ba.banks[cue.bank]
        if not (bank and bank.ready) then return false end
        stop_cue_channel(cueKey)
        local okC,info=pcall(function() return ba.template:call("MemberwiseClone()"):add_ref() end)
        if not (okC and live(info)) then return false end
        info:set_field("_TriggerId",cue.trigger)
        info:set_field("_EventId",cue.event)
        info:set_field("_OffsetJointHash",cue.joint or 0xFFFFFFFF)
        info:set_field("_StopOnEffectVanished",false)
        local id=ba.container:call(PLAY,info)
        if type(id)~="number" or id<0 or id==0xFFFFFFFF then
            ba.stats.missed=ba.stats.missed+1
            return false
        end
        ba.active[cueKey]={
            key=cueKey,bank=cue.bank,id=id,go=ba.owner,info=info,
            started=now,expires=now+(cue.ttl or 2.5),playing=nil,
        }
        ba.stats.plays=ba.stats.plays+1
        return true
    end

    function ba.trigger(cueName,opts)
        local cue=CUES[cueName]
        if not cue or not ba.is_ready(cue.bank) then return false end
        local snap=mod.presentation.active_state()
        if not snap.visible or snap.paused then return false end
        local ok,res=pcall(dispatch_cue,(opts and opts.channel) or cueName,cue,os.clock())
        if not ok or not res then
            if cue.bank=="pursuit" then ba.pursuit_fault=true end
            ba.stats.error=cue.bank..": "..tostring(res)
            ba.request[cue.bank]=false;drop_bank(cue.bank)
            return false
        end
        return true
    end

    -- Called by hosted wp03/wp09 engines before their private mini-banks to prevent double audio.
    function ba.trigger_hosted(name,serial,frame)
        if not wanted() then return false end
        local mapped=CUES[name] and name or nil
        if not mapped then return false end
        if not ba.is_ready(CUES[mapped].bank) then return false end
        local dedupKey
        if serial~=nil then
            dedupKey=tostring(serial)
            if mapped=="boost_charge" or mapped=="boost_pulse" then
                dedupKey=dedupKey..":"..tostring(frame or "")
            end
            if ba.seen_serials[mapped]==dedupKey then return true end

        end
        local ok=ba.trigger(mapped,{channel=mapped})
        if ok and dedupKey then ba.seen_serials[mapped]=dedupKey end
        if ok then ba.stats.hosted_routed=ba.stats.hosted_routed+1 end
        return ok
    end

    -- Beta EX026 uses a loop track. Never let it outlive the contact,
    -- restart from a stale hit after loading, or touch an ordinary attack.
    function ba.pursuit_step(now,session)
        local e=ba.active.ex026
        local valid=session and session.phase=="followup" and session.follow_hit_at
            and (session.stage=="follow_finish" or session.stage=="follow_second")
            and not session.second_hitted
        if e and (not valid or session~=ba.pursuit_owner or now>=e.expires) then
            stop_cue_channel("ex026")
        end
        if not ba.active.ex026 then ba.pursuit_owner=nil end
        if not valid or session.wb14_ex026 then return end
        session.wb14_ex026=true
        if not ba.is_ready("pursuit") then return end
        if ba.trigger("ex026") then
            ba.pursuit_owner=session
            ba.stats.ex026=(ba.stats.ex026 or 0)+1
        end
    end

    function ba.sync(now,snap)
        if not wanted() then
            if ba.candidate or ba.owner then ba.release() end
            return
        end
        local ok,err=pcall(function()
            local s=snap or mod.presentation.active_state()
            if not s or not s.visible or s.in_tent or not live(s.go) or not live(s.hunter)
                or (mod.live and not mod.input_weapon_is_current(s.hunter))
                or not s.hunter:call("get_IsMaster") then
                if ba.candidate then ba.release() end
                return
            end
            if not live(ba.candidate) or not live(ba.hunter) or not mod.same(ba.candidate,s.go)
                or not mod.same(ba.hunter,s.hunter) or (ba.container and not live(ba.container))
                or (ba.template and not live(ba.template)) then
                if ba.candidate then ba.release() end
                ba.candidate=s.go;ba.hunter=s.hunter;ba.since=now;ba.frames=0
            end
            if s.paused then
                stop_cue_channel("ex026");ba.pursuit_owner=nil
                ba.since=now;ba.frames=0
                return
            end
            ba.frames=ba.frames+1
            if ba.frames<30 or now-ba.since<2 then return end
            prepare(now,s)
            local eng=s.weapon_id=="wp03" and mod.active_plugin.engine
            local r=eng and eng.radiance
            local session=r and r.logic and r.logic.session
            if session and session.hunter and not mod.same(session.hunter,s.hunter) then session=nil end
            ba.pursuit_step(now,session)

            -- Dispatch on the main update, never from native damage/enter hooks.
            local clip=mod.motion_player and mod.motion_player.active
            if s.weapon_id=="wp10" and clip and ba.last_clip~=clip then
                local cue=clip.stage=="spiral" and "boost_charge" or
                    (clip.stage=="kinsect_slash" and "boost_pulse")
                if cue and now-clip.commit_clock<0.25 and ba.is_ready("gauntlet") then
                    ba.last_clip=clip
                    if ba.trigger(cue,{channel="wp10_move"}) then
                        ba.stats.move_plays=(ba.stats.move_plays or 0)+1
                    end
                end
            elseif not clip then ba.last_clip=nil end

            -- Non-hosted weapons (wp10 & future 11 weapons) get automatic ignition/expiry audio transitions
            if not s.hosted then
                if ba.last_serial==nil then
                    ba.last_serial=s.serial
                    ba.last_active=s.active
                else
                    if s.active and s.serial>ba.last_serial then
                        ba.trigger("on_flash")
                    elseif ba.last_active and not s.active and not s.ending then
                        ba.trigger("off_flash")
                    end
                    ba.last_serial=s.serial
                    ba.last_active=s.active or (ba.last_active and s.ending)
                end
            end

            -- Track active playing status & auto-expire
            local dict=next(ba.active) and ba.requests_field and ba.requests_field:get_data(nil) or nil
            for key,e in pairs(ba.active) do
                if not live(e.go) or not live(ba.owner) or not mod.same(e.go,ba.owner)
                    or now>=e.expires and not (live(dict) and e.playing and now<e.started+10) then
                    stop_entry(e,45)
                    ba.active[key]=nil
                elseif live(dict) then
                    local req=dict:call("ContainsKey",e.id) and dict:call("get_Item",e.id) or nil
                    if live(req) and not e.playing then
                        local pid=req:call("get_PlayingId")
                        if type(pid)=="number" and pid>0 and pid~=0xFFFFFFFF then
                            e.playing=pid
                            ba.stats.verified=ba.stats.verified+1
                        end
                    elseif not req and e.playing then
                        ba.active[key]=nil
                    end
                end
            end
        end)
        if not ok then
            ba.stats.error=tostring(err)
            ba.disabled=true
            ba.release()
            if mod.fail then mod.fail("boost_audio",err) end
        end
    end
end
end)()
initialize(mod)
end
