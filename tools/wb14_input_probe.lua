-- WB14 Read-Only Operation Probe (zero native hooks; Lua 5.1 & 5.4 compatible)
-- Records physical key edges, MergedVirtualInput / VirtualInput PAD edges, checkCommand edges,
-- weapon draw/swap transitions, BaseAction changes + position deltas, Motion Layer 0 changes,
-- and WB14 runtime state transitions to reframework/data/wb14_op_probe_*.json.
do
local VERSION="1.0.0"
local MAX_EVENTS=6000
local LATEST_FILE="wb14_op_probe_latest.json"
local FLUSH_INTERVAL=3.0

local PAD_NAMES={
    "ATTACK_00","ATTACK_01","ATTACK_SP","ATTACK_SP_B",
    "DODGE","DASH","DASH_TOGGLE","WEAPON_OFF",
    "CAMERA_LOCK_CHANGE","SLINGER_SHOOT",
}
local CMD_NAMES={
    "DODGE","DODGE_ATTACK_03","ATTACK_SP_02",
    "ATTACK_00","ATTACK_01","ATTACK_SP","ATTACK_00_01",
}
local BASE_KEYS={
    {0x01,"LMB"},{0x02,"RMB"},{0x04,"MMB"},{0x05,"Mouse4"},{0x06,"Mouse5"},
    {0x20,"Space"},{0x10,"Shift"},{0x11,"Ctrl"},{0x12,"Alt"},
    {0x45,"E"},{0x46,"F"},{0x47,"G"},{0x51,"Q"},{0x52,"R"},
    {0x56,"V"},{0x5A,"Z"},{0x58,"X"},{0x43,"C"},
    {0x08,"Backspace"},{0x1B,"Esc"},
}
for i=1,12 do
    BASE_KEYS[#BASE_KEYS+1]={0x6F+i,"F"..tostring(i)}
end
local WASD_KEYS={
    {0x57,"W"},{0x41,"A"},{0x53,"S"},{0x44,"D"},
}

local KEY_LABELS={}
for _,e in ipairs(BASE_KEYS) do KEY_LABELS[e[1]]=e[2] end
for _,e in ipairs(WASD_KEYS) do KEY_LABELS[e[1]]=e[2] end
for c=0x41,0x5A do if not KEY_LABELS[c] then KEY_LABELS[c]=string.char(c) end end
for c=0x30,0x39 do if not KEY_LABELS[c] then KEY_LABELS[c]=string.char(c) end end

local VK_ALIASES={
    C_CLICK=0x04,SIDE_1=0x05,SIDE_2=0x06,
    ENTER=0x0D,TAB=0x09,SPACE=0x20,BACK_SPACE=0x08,
    L_SHIFT=0x10,R_SHIFT=0x10,L_CTRL=0x11,R_CTRL=0x11,L_ALT=0x12,R_ALT=0x12,
    LEFT=0x25,UP=0x26,RIGHT=0x27,DOWN=0x28,CAPITAL=0x14,DELETE=0x2E,
    HOME=0x24,["END"]=0x23,PAGE_UP=0x21,PAGE_DOWN=0x22,
    MULTIPLY=0x6A,ADD=0x6B,SUBTRACT=0x6D,DECIMAL=0x6E,DIVIDE=0x6F,
    OEM_1=0xBA,OEM_PLUS=0xBB,OEM_COMMA=0xBC,OEM_MINUS=0xBD,
    OEM_PERIOD=0xBE,OEM_2=0xBF,OEM_3=0xC0,OEM_4=0xDB,OEM_6=0xDD,OEM_7=0xDE,
}
for i=65,90 do VK_ALIASES[string.char(i)]=i end
for i=0,9 do VK_ALIASES["ALPHA"..i]=0x30+i; VK_ALIASES["NUM"..i]=0x60+i end
for i=1,12 do VK_ALIASES["F"..i]=0x6F+i end

local function round3(v)
    if type(v)~="number" or v~=v or math.abs(v)>=1e9 then return nil end
    return math.floor(v*1000+0.5)/1000
end

local function round0(v)
    if type(v)~="number" or v~=v or math.abs(v)>=1e9 then return nil end
    return math.floor(v+0.5)
end

local function bind_enum_map(typeName,names)
    local out={}
    if not (sdk and sdk.find_type_definition) then return out end
    local okTd,td=pcall(sdk.find_type_definition,typeName)
    if not (okTd and td) then return out end
    for _,n in ipairs(names) do
        local okF,f=pcall(function() return td:get_field(n) end)
        if okF and f then
            local okV,v=pcall(function() return f:get_data(nil) end)
            if okV and type(v)=="number" then out[n]=v end
        end
    end
    return out
end

local function read_mkb_bindings()
    local empty="00000000-0000-0000-0000-000000000000"
    local mkbEnum,rawEnum={},{}
    local tdMkb=sdk.find_type_definition("app.PlayerKey.MKB")
    local tdRaw=sdk.find_type_definition("ace.ACE_MKB_KEY.INDEX_Fixed")
    local mgr=sdk.get_managed_singleton("app.GameInputManager")
    if not (tdMkb and tdRaw and mgr) then return nil end

    for _,f in ipairs(tdMkb:get_fields()) do
        if f:is_static() then mkbEnum[f:get_data(nil)]=f:get_name() end
    end
    for _,f in ipairs(tdRaw:get_fields()) do
        if f:is_static() then rawEnum[f:get_data(nil)]=f:get_name() end
    end

    local raw=mgr:call("get_RawKeyDefinitonMkb"):call("get_Values")
    local n=raw:get_size()
    local physical={}
    for i=0,n-1 do
        local v=raw:get_element(i)
        local guid=v:call("get_InstanceGuid"):call("ToString")
        local rname=rawEnum[v:call("get_Key")]
        if guid and rname then
            physical[guid]={rname=rname,vk=VK_ALIASES[rname]}
        end
    end

    local values=mgr:call("get_MkbPlayerGameKeyDefData"):call("get_Values")
    local cnt=values:call("get_Count")
    local map={}
    for i=0,cnt-1 do
        local v=values:call("get_Item",i)
        local cname=mkbEnum[v:call("get_Define")]
        if cname and not cname:match("^DUMMY_") and cname~="MAX" then
            local keys=v:call("get_Key")
            local ksz=keys:get_size()
            for j=0,ksz-1 do
                local guid=keys:get_element(j):call("ToString")
                local phys=guid~=empty and physical[guid] or nil
                if phys then
                    local label=(phys.vk and KEY_LABELS[phys.vk]) or phys.rname
                    local entry=map[label]
                    if not entry then
                        entry={vk=phys.vk,raw=phys.rname,commands={}}
                        map[label]=entry
                    end
                    entry.commands[#entry.commands+1]=cname
                end
            end
        end
    end
    return map
end

local function find_wb14()
    local m=_G and _G.WildsBracer_ALL or nil
    if type(m)=="table" then return m end
    local insts=_G and _G.WildsBracer_Instances or nil
    if type(insts)=="table" then
        for _,inst in pairs(insts) do
            if type(inst)=="table" and inst.alive then return inst end
        end
        for _,inst in pairs(insts) do
            if type(inst)=="table" then return inst end
        end
    end
    return nil
end

local function read_wb14_snapshot()
    local m=find_wb14()
    if not m then return nil end
    local cfg=m.cfg or {}
    local playerStats=m.stats and m.stats.player or {}
    return {
        global_key=m.GLOBAL_KEY,
        version=m.VERSION,
        alive=m.alive==true,
        ready=m.stats and m.stats.ready==true or false,
        active_weapon=playerStats.active_name or (m.cache and m.cache.wp_type),
        cfg={
            enabled=cfg.enabled,
            ui_toggle_key=cfg.ui_toggle_key,
            boost_key=cfg.boost_key,
            driver_key=cfg.driver_key,
            reset_key=cfg.reset_key,
            dodge_delay_scope=cfg.dodge_delay_scope,
            dodge_delay_ms=cfg.dodge_delay_ms,
            input_buffer=cfg.input_buffer,
        },
    }
end

local function read_wb14_state()
    local m=find_wb14()
    if not m then return nil,nil end
    local bs=(m.boost and m.boost.state) or {}
    local dd=m.dodge_delay or {}
    local dds=dd.state
    local ddst=dd.stats or {}
    local inp=m.input or {}
    local mp=m.motion_player or {}
    local plugin=m.active_plugin
    local ps=(plugin and plugin.state) or {}
    local uiOpen=(m.ui and m.ui.window_open==true) or false

    local st={
        boost_phase=bs.phase or "normal",
        boost_remaining=bs.remaining and (math.floor(bs.remaining*10+0.5)/10) or 0,
        in_tent=(m.boost and m.boost.in_tent==true) or false,
        reserve=round0(bs.reserve or 0) or 0,
        dd_mode=dds and dds.mode or "idle",
        dd_partner=dds and dds.partner or nil,
        dd_started=ddst.started or 0,
        dd_chord=ddst.chord_upgraded or 0,
        dd_fallback=ddst.fallback_dodges or 0,
        dd_blocked=ddst.blocked_early_dodge or 0,
        buf_kind=inp.buf and inp.buf.kind or nil,
        followup_kind=inp.followup and inp.followup.kind or nil,
        ex_tag=inp.ex_tag,
        mp_stage=mp.active and mp.active.stage or nil,
        mp_bank=mp.active and mp.active.bank_id or nil,
        mp_mot=mp.active and mp.active.mot_id or nil,
        mp_pending=(mp.pending~=nil),
        plugin_id=plugin and plugin.id or nil,
        plugin_stage=ps.stage or nil,
        ui_open=uiOpen,
        errors=(m.stats and m.stats.errors) or 0,
        last_error=m.stats and m.stats.error or nil,
    }
    local sig=table.concat({
        tostring(st.boost_phase),tostring(st.in_tent),tostring(st.reserve),
        tostring(st.dd_mode),tostring(st.dd_partner),
        tostring(st.dd_started),tostring(st.dd_chord),tostring(st.dd_fallback),tostring(st.dd_blocked),
        tostring(st.buf_kind),tostring(st.followup_kind),tostring(st.ex_tag),
        tostring(st.mp_stage),tostring(st.mp_bank),tostring(st.mp_mot),tostring(st.mp_pending),
        tostring(st.plugin_id),tostring(st.plugin_stage),tostring(st.ui_open),
        tostring(st.errors),tostring(st.last_error),
    },"|")
    return st,sig
end

local function make_session_name()
    local ts=os.date and os.date("%Y%m%d_%H%M%S") or tostring(math.floor(os.clock()*1000))
    return "wb14_op_probe_"..ts..".json"
end

local probe={
    version=VERSION,
    recording=true,
    started=false,
    paused=false,
    record_wasd=false,
    tick=0,
    t0=nil,
    session_file=make_session_name(),
    events={},
    dropped=0,
    marks=0,
    dirty=false,
    last_flush=0,
    save_count=0,
    last_save_ok=nil,
    pad_indices={},
    cmd_types={},
    mkb_bindings=nil,
    wb14_snapshot=nil,
    qs_api=nil,
    prev_keys={},
    prev_vkeys={merged={},pad={}},
    prev_cmds={},
    prev_wp=nil,
    prev_drawn=nil,
    prev_act_addr=0,
    prev_act_short=nil,
    prev_pos=nil,
    prev_bank=nil,
    prev_mot=nil,
    prev_wb14_sig=nil,
    live={
        wp=nil,drawn=false,act=nil,bank=nil,mot=nil,frame=nil,
        merged_held="",wb14_summary="none",
    },
    mot_type=nil,
    aid_td=nil,
    enums_resolved=false,
    cancelled=false,
    stable_hunter=0,
    stable_since=nil,
    stable_samples=0,
}
_G.WB14_OperationProbe=probe

local function elapsed_ms(now)
    if not probe.t0 then return 0 end
    return round0((now-probe.t0)*1000) or 0
end

local function resolve_enums()
    if probe.enums_resolved then return end
    probe.pad_indices=bind_enum_map("app.PlayerKey.PAD",PAD_NAMES)
    probe.cmd_types=bind_enum_map("app.PlayerCommand.TYPE",CMD_NAMES)
    if next(probe.pad_indices)~=nil or next(probe.cmd_types)~=nil then
        probe.enums_resolved=true
    end
    local okM,mt=pcall(function() return sdk and sdk.typeof and sdk.typeof("via.motion.Motion") end)
    if okM then probe.mot_type=mt end
    local okA,atd=pcall(function() return sdk and sdk.find_type_definition and sdk.find_type_definition("ace.ACTION_ID") end)
    if okA then probe.aid_td=atd end
end

local function probe_quick_sheathe_api(hunter)
    local out={methods={},enums={}}
    if not (sdk and sdk.find_type_definition) then return out end
    local okS,sk=pcall(function() return hunter and hunter:call("get_HunterSkill") end)
    local skill=(okS and sk) or nil
    local okT,td=pcall(sdk.find_type_definition,"app.cHunterSkill")
    if okT and td and td.get_methods then
        local okM,ms=pcall(function() return td:get_methods() end)
        if okM and ms then
            for _,m in ipairs(ms) do
                local mn=m.get_name and m:get_name() or ""
                if type(mn)=="string" and (mn:match("WpOff") or mn:match("Iai") or mn:match("Sheath") or mn:match("Quick") or mn:match("Nouto")) then
                    local np=m.get_num_params and m:get_num_params() or -1
                    local entry={name=mn,np=np}
                    if skill then
                        if np==0 then
                            local okV,val=pcall(function() return skill:call(mn) end)
                            entry.val0=okV and val or tostring(val)
                        elseif np==1 then
                            local okV3,val3=pcall(function() return skill:call(mn,3) end)
                            entry.val3=okV3 and val3 or tostring(val3)
                        end
                    end
                    out.methods[#out.methods+1]=entry
                end
            end
        end
    end
    for _,en in ipairs({"app.HunterDef.Skill","app.HunterDef.SKILL_ID","app.SkillDef.ID"}) do
        local okE,etd=pcall(sdk.find_type_definition,en)
        if okE and etd and etd.get_fields then
            local okF,fs=pcall(function() return etd:get_fields() end)
            if okF and fs then
                for _,f in ipairs(fs) do
                    local fn=f.get_name and f:get_name() or ""
                    local up=type(fn)=="string" and fn:upper() or ""
                    if up:find("WP_OFF") or up:find("QUICK_SHEATH") or up:find("NOUTO") or up:find("SHEATH") then
                        local okV,val=pcall(function() return f:get_data(nil) end)
                        if okV and type(val)=="number" then
                            local lv=nil
                            if skill then
                                local okL,lval=pcall(function() return skill:call("getSkillLv",val) end)
                                if okL then lv=lval end
                            end
                            out.enums[#out.enums+1]={type=en,field=fn,id=val,lv=lv}
                        end
                    end
                end
            end
        end
    end
    return out
end

local function build_meta()
    if not probe.mkb_bindings then
        local ok,mb=pcall(read_mkb_bindings)
        if ok and type(mb)=="table" then probe.mkb_bindings=mb end
    end
    local snap=read_wb14_snapshot()
    if snap then probe.wb14_snapshot=snap end
    return {
        version=VERSION,
        started_utc=probe.started_utc or (os.date and os.date("!%Y-%m-%dT%H:%M:%SZ") or ""),
        file=probe.session_file,
        latest_file=LATEST_FILE,
        pad_indices=probe.pad_indices,
        cmd_types=probe.cmd_types,
        mkb_bindings=probe.mkb_bindings,
        wb14_snapshot=probe.wb14_snapshot,
        qs_api=probe.qs_api,
    }
end

local function flush(force)
    if not (json and json.dump_file) then return false end
    if not probe.started and not force then return false end
    if not probe.dirty and not force then return true end
    local payload={
        meta=build_meta(),
        recording=probe.recording and not probe.paused,
        record_wasd=probe.record_wasd,
        event_count=#probe.events,
        dropped=probe.dropped,
        tick=probe.tick,
        events=probe.events,
    }
    local ok1=pcall(json.dump_file,LATEST_FILE,payload)
    local ok2=pcall(json.dump_file,probe.session_file,payload)
    probe.dirty=false
    probe.last_flush=os.clock()
    probe.save_count=probe.save_count+1
    probe.last_save_ok=(ok1==true and ok2==true)
    return probe.last_save_ok
end

local function push_event(evType,payload,now)
    if not probe.started then return end
    if #probe.events>=MAX_EVENTS then
        probe.dropped=probe.dropped+1
        probe.dirty=true
        return
    end
    local ev={
        t=elapsed_ms(now or os.clock()),
        tick=probe.tick,
        type=evType,
    }
    if type(payload)=="table" then
        for k,v in pairs(payload) do ev[k]=v end
    end
    probe.events[#probe.events+1]=ev
    probe.dirty=true
end

local function key_down(vk)
    if type(vk)~="number" or not (reframework and reframework.is_key_down) then return false end
    local ok,v=pcall(function() return reframework:is_key_down(vk) end)
    return ok and v==true or false
end

local function vkey_on(stream,idx)
    if not stream or idx==nil then return false end
    local okS,sealed=pcall(function() return stream:get_field("_SealAll") end)
    if okS and sealed==true then return false end
    local okK,k=pcall(function() return stream:call("getKey",idx) end)
    if not okK or not k then return false end
    local okO,on=pcall(function() return k:call("get_On") end)
    return okO and on==true or false
end

local function collect_tracked_keys()
    local list={}
    local seen={}
    local function add(vk,label)
        if type(vk)=="number" and not seen[vk] then
            seen[vk]=true
            list[#list+1]={vk=vk,label=label or KEY_LABELS[vk] or string.format("0x%02X",vk)}
        end
    end
    for _,e in ipairs(BASE_KEYS) do add(e[1],e[2]) end
    if probe.record_wasd then
        for _,e in ipairs(WASD_KEYS) do add(e[1],e[2]) end
    end
    local snap=read_wb14_snapshot()
    if snap and snap.cfg then
        for _,slot in ipairs({"ui_toggle_key","boost_key","driver_key","reset_key"}) do
            add(snap.cfg[slot],nil)
        end
    end
    return list
end

local function get_master_player()
    local pm=sdk and sdk.get_managed_singleton and sdk.get_managed_singleton("app.PlayerManager")
    if not pm then return nil,nil,nil end
    local okP,p=pcall(function() return pm:call("getMasterPlayer") end)
    if not (okP and p) then return nil,nil,nil end
    local okH,hunter=pcall(function() return p:call("get_Character") end)
    if not (okH and hunter) then return nil,nil,nil end
    local okM,isM=pcall(function() return hunter:call("get_IsMaster") end)
    local okU,isU=pcall(function() return hunter:call("get_IsUserControl") end)
    if not (okM and isM and okU and isU) then return nil,nil,nil end
    local okCtrl,bctrl=pcall(function() return hunter:call("get_BaseActionController") end)
    if not (okCtrl and bctrl) then return nil,nil,nil end
    local okAct,curAct=pcall(function() return bctrl:call("get_CurrentAction") end)
    if not (okAct and curAct) then return nil,nil,nil end
    local okG,go=pcall(function() return p:call("get_Object") end)
    local okA,hAddr=pcall(function() return hunter:get_address() end)
    if not (okA and hAddr and hAddr~=0 and okG and go) then return nil,nil,nil end
    return p,hunter,go,hAddr
end

local function read_action(hunter)
    local okC,ctrl=pcall(function() return hunter:call("get_BaseActionController") end)
    if not (okC and ctrl) then return 0,-1,-1,nil end
    local okA,act=pcall(function() return ctrl:call("get_CurrentAction") end)
    if not (okA and act) then return 0,-1,-1,nil end
    local okAddr,addr=pcall(function() return act:get_address() end)
    addr=(okAddr and addr) or 0
    local cat,idx=-1,-1
    local okId,aid=pcall(function() return ctrl:call("get_CurrentActionID") end)
    if okId and aid then
        pcall(function()
            cat=aid._Category or (probe.aid_td and sdk.get_native_field(aid,probe.aid_td,"_Category")) or -1
        end)
        pcall(function()
            idx=aid._Index or (probe.aid_td and sdk.get_native_field(aid,probe.aid_td,"_Index")) or -1
        end)
    end
    local short=nil
    local okT,fn=pcall(function() return act:get_type_definition():get_full_name() end)
    if okT and type(fn)=="string" then
        short=fn:match("([^.]+)$") or fn
    end
    return addr,cat,idx,short
end

local function read_motion(go)
    if not go then return nil,nil,nil,nil end
    if not probe.mot_type and sdk and sdk.typeof then
        local okM,mt=pcall(sdk.typeof,"via.motion.Motion")
        if okM then probe.mot_type=mt end
    end
    if not probe.mot_type then return nil,nil,nil,nil end
    local okC,motComp=pcall(function() return go:call("getComponent",probe.mot_type) end)
    if not (okC and motComp) then return nil,nil,nil,nil end
    local okL,layer=pcall(function() return motComp:call("getLayer",0) end)
    if not (okL and layer) then return nil,nil,nil,nil end
    local okB,bank=pcall(function() return layer:call("get_MotionBankID") end)
    local okM,mot=pcall(function() return layer:call("get_MotionID") end)
    local okF,frame=pcall(function() return layer:call("get_Frame") end)
    local okE,endF=pcall(function() return layer:call("get_EndFrame") end)
    return (okB and bank or nil),(okM and mot or nil),(okF and round3(frame) or nil),(okE and round3(endF) or nil)
end

local function read_pos(go)
    if not go then return nil end
    local okT,tr=pcall(function() return go:call("get_Transform") end)
    if not (okT and tr) then return nil end
    local okP,v=pcall(function() return tr:call("get_Position") end)
    if not (okP and v) then return nil end
    local x,y,z=round3(v.x),round3(v.y),round3(v.z)
    if x and y and z then return {x=x,y=y,z=z} end
    return nil
end

local function pos_dist(a,b)
    if not a or not b then return nil end
    local dx,dy,dz=a.x-b.x,a.y-b.y,a.z-b.z
    return round3(math.sqrt(dx*dx+dy*dy+dz*dz))
end

local function reset_session()
    local now=os.clock()
    probe.session_file=make_session_name()
    probe.events={}
    probe.dropped=0
    probe.marks=0
    probe.tick=0
    probe.t0=now
    probe.started_utc=os.date and os.date("!%Y-%m-%dT%H:%M:%SZ") or ""
    probe.prev_keys={}
    probe.prev_vkeys={merged={},pad={}}
    probe.prev_cmds={}
    probe.prev_wp=nil
    probe.prev_drawn=nil
    probe.prev_act_addr=0
    probe.prev_act_short=nil
    probe.prev_pos=nil
    probe.prev_bank=nil
    probe.prev_mot=nil
    probe.prev_wb14_sig=nil
    probe.wb14_snapshot=nil
    probe.dirty=true
    flush(true)
end

local function step()
    if probe.cancelled then return end
    local now=os.clock()
    resolve_enums()

    local p,hunter,go,hAddr=get_master_player()
    if not hunter then
        probe.stable_hunter=0;probe.stable_since=nil;probe.stable_samples=0
        return
    end
    if not probe.started then
        if hAddr~=probe.stable_hunter or not probe.stable_since then
            probe.stable_hunter=hAddr;probe.stable_since=now;probe.stable_samples=0
        end
        probe.stable_samples=probe.stable_samples+1
        if (now-probe.stable_since)<1.5 or probe.stable_samples<10 then
            return
        end
    end

    if not probe.started then
        probe.started=true
        probe.t0=now
        probe.started_utc=os.date and os.date("!%Y-%m-%dT%H:%M:%SZ") or ""
        probe.last_flush=now
        probe.dirty=true
        if not probe.qs_api then
            local okQ,q=pcall(probe_quick_sheathe_api,hunter)
            if okQ and type(q)=="table" then probe.qs_api=q end
        end
    end

    if probe.paused or not probe.recording then return end

    probe.tick=probe.tick+1

    if not probe.wb14_snapshot or not probe.wb14_snapshot.ready then
        local snap=read_wb14_snapshot()
        if snap then probe.wb14_snapshot=snap end
    end

    -- 1. Physical keyboard/mouse edges
    local keys=collect_tracked_keys()
    for _,e in ipairs(keys) do
        local d=key_down(e.vk)
        local prev=probe.prev_keys[e.vk]==true
        if d~=prev then
            probe.prev_keys[e.vk]=d
            push_event("key_edge",{vk=e.vk,key=e.label,down=d},now)
        end
    end

    -- 2. CommandController MergedVirtualInput / VirtualInput + checkCommand
    local cc,merged,pad=nil,nil,nil
    local okCC=pcall(function()
        local ctrl=p:call("get_Controller")
        local holder=ctrl and ctrl:call("get_ControllerEntityHolder")
        local master=holder and holder:call("get_Master")
        cc=master and master:call("get_CommandController")
        if cc then
            local okV,mv=pcall(function() return cc:call("get_MergedVirtualInput") end)
            if okV then merged=mv end
            local okP,pv=pcall(function() return cc:call("get_VirtualInput") end)
            if okP then pad=pv end
        end
    end)

    local heldNames={}
    if okCC then
        for _,name in ipairs(PAD_NAMES) do
            local idx=probe.pad_indices[name]
            if idx~=nil then
                if merged then
                    local on=vkey_on(merged,idx)
                    if on then heldNames[#heldNames+1]=name end
                    local prev=probe.prev_vkeys.merged[name]==true
                    if on~=prev then
                        probe.prev_vkeys.merged[name]=on
                        push_event("vkey_edge",{stream="merged",name=name,on=on},now)
                    end
                end
                if pad then
                    local on=vkey_on(pad,idx)
                    local prev=probe.prev_vkeys.pad[name]==true
                    if on~=prev then
                        probe.prev_vkeys.pad[name]=on
                        push_event("vkey_edge",{stream="pad",name=name,on=on},now)
                    end
                end
            end
        end
        if cc then
            for _,name in ipairs(CMD_NAMES) do
                local cid=probe.cmd_types[name]
                if cid~=nil then
                    local okCmd,hit=pcall(function() return cc:call("checkCommand",cid) end)
                    local on=(okCmd and hit==true) or false
                    local prev=probe.prev_cmds[name]==true
                    if on~=prev then
                        probe.prev_cmds[name]=on
                        push_event("cmd_edge",{name=name,on=on},now)
                    end
                end
            end
        end
    end
    probe.live.merged_held=(#heldNames>0) and table.concat(heldNames,", ") or "none"

    -- 3. Weapon type / drawn state
    local okW,wp=pcall(function() return hunter:call("get_WeaponType") end)
    local okD,drawn=pcall(function() return hunter:call("get_IsWeaponOn") end)
    wp=okW and wp or nil
    drawn=(okD and drawn==true) or false
    probe.live.wp=wp; probe.live.drawn=drawn
    if wp~=probe.prev_wp or drawn~=probe.prev_drawn then
        probe.prev_wp=wp; probe.prev_drawn=drawn
        push_event("weapon",{wp=wp,drawn=drawn},now)
    end

    -- 4. Motion Layer 0 + Position + BaseAction
    local bank,mot,frame,endF=read_motion(go)
    local pos=read_pos(go)
    local addr,cat,aidx,short=read_action(hunter)
    probe.live.act=short; probe.live.bank=bank; probe.live.mot=mot; probe.live.frame=frame

    if addr~=probe.prev_act_addr or short~=probe.prev_act_short then
        local dist=pos_dist(pos,probe.prev_pos)
        probe.prev_act_addr=addr
        probe.prev_act_short=short
        if pos then probe.prev_pos=pos end
        local extraSpeed,extraQsIai,extraQsWpOff=nil,nil,nil
        if short=="cIaiWpOff" or short=="cIaiSlash" then
            local okSp,sp=pcall(function() return hunter:call("get_ActionMotionSpeed") end)
            if okSp and type(sp)=="number" then extraSpeed=round3(sp) end
            local okSk,sk=pcall(function() return hunter:call("get_HunterSkill") end)
            if okSk and sk then
                local okI,ri=pcall(function() return sk:call("getSkillWpOffIaiMotionSpeedRate") end)
                if okI and type(ri)=="number" then extraQsIai=round3(ri) end
                local okW,rw=pcall(function() return sk:call("getSkillWpOffMotionSpeedRate") end)
                if okW and type(rw)=="number" then extraQsWpOff=round3(rw) end
            end
        end
        push_event("action",{
            cat=cat,idx=aidx,short=short,wp=wp,drawn=drawn,
            bank=bank,mot=mot,frame=frame,end_frame=endF,
            pos=pos,delta_dist=dist,
            action_speed=extraSpeed,qs_iai=extraQsIai,qs_wpoff=extraQsWpOff,
        },now)
    end

    if (bank~=nil and bank~=probe.prev_bank) or (mot~=nil and mot~=probe.prev_mot) then
        probe.prev_bank=bank
        probe.prev_mot=mot
        push_event("motion",{
            bank=bank,mot=mot,frame=frame,end_frame=endF,
            action=short,wp=wp,drawn=drawn,
        },now)
    end

    -- 5. WB14 runtime state transitions
    local wbSt,wbSig=read_wb14_state()
    if wbSt and wbSig~=probe.prev_wb14_sig then
        probe.prev_wb14_sig=wbSig
        push_event("wb14",wbSt,now)
        probe.live.wb14_summary=string.format("phase=%s dd=%s buf=%s err=%s",
            tostring(wbSt.boost_phase),tostring(wbSt.dd_mode),tostring(wbSt.buf_kind),tostring(wbSt.errors))
    elseif not wbSt then
        probe.live.wb14_summary="WB14 not loaded"
    end

    if probe.dirty and (now-probe.last_flush)>=FLUSH_INTERVAL then
        flush(false)
    end
end

local function draw_ui()
    if probe.cancelled or not (imgui and imgui.tree_node and imgui.tree_pop) then return end
    local statusTag=(probe.recording and not probe.paused) and "ON" or "PAUSED"
    if imgui.tree_node("WB14 Operation Probe ["..statusTag.."] ("..tostring(#probe.events)..")###WB14_OpProbe") then
        imgui.text(string.format("Status: %s | Events: %d / %d (dropped %d) | Saves: %d",
            probe.started and statusTag or "WAITING_PLAYER",
            #probe.events,MAX_EVENTS,probe.dropped,probe.save_count))
        imgui.text(string.format("Weapon: wp=%s drawn=%s | Action: %s",
            tostring(probe.live.wp),tostring(probe.live.drawn),tostring(probe.live.act)))
        imgui.text(string.format("Motion: bank=%s mot=%s frame=%s | Merged: %s",
            tostring(probe.live.bank),tostring(probe.live.mot),tostring(probe.live.frame),tostring(probe.live.merged_held)))
        imgui.text("WB14: "..tostring(probe.live.wb14_summary))
        imgui.text("Files: "..LATEST_FILE.." & "..probe.session_file)

        if imgui.button((probe.paused and "Resume" or "Pause").."###WB14_ProbePause") then
            probe.paused=not probe.paused
            if probe.paused then flush(true) end
        end
        if imgui.same_line then imgui.same_line() end
        if imgui.button("Save Now###WB14_ProbeSave") then
            flush(true)
        end
        if imgui.same_line then imgui.same_line() end
        if imgui.button("Drop Marker###WB14_ProbeMark") then
            probe.marks=probe.marks+1
            push_event("mark",{label="mark_"..tostring(probe.marks)},os.clock())
            flush(true)
        end
        if imgui.same_line then imgui.same_line() end
        if imgui.button("Clear & New Session###WB14_ProbeClear") then
            reset_session()
        end

        if imgui.checkbox then
            local cw,vw=imgui.checkbox("Record WASD###WB14_ProbeWASD",probe.record_wasd)
            if cw then probe.record_wasd=vw end
        end
        imgui.tree_pop()
    end
end

local function on_reset()
    probe.cancelled=true
    flush(true)
end

if re and re.on_application_entry then
    re.on_application_entry("UpdateBehavior",function()
        pcall(step)
    end)
end
if re and re.on_draw_ui then
    re.on_draw_ui(function()
        pcall(draw_ui)
    end)
end
if re and re.on_script_reset then
    re.on_script_reset(on_reset)
end

probe.step=step
probe.draw_ui=draw_ui
probe.flush=flush
probe.reset_session=reset_session
probe.on_reset=on_reset
end
