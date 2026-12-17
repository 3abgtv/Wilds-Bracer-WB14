-- Hunter-owned native boost. No Lua balance, timer, input injection or entity creation.
do
    local native={};mod.native2=native
    local stats={samples=0,errors=0,events={}}
    mod.stats.native2=stats
    local function readable(o)
        if not o then return false end
        if type(o)~="userdata" then return true end
        local ok,valid=pcall(sdk.is_managed_object,o)
        return ok and valid==true
    end
    local function field(o,key)
        if not readable(o) then return nil,"unreadable" end
        local ok,value=pcall(function() return o:get_field(key) end)
        if not ok or (value~=nil and value~=false and not readable(value)) then return nil,"unreadable" end
        if value==nil then return nil,"nil" end
        return value,"present"
    end
    local function get(o,key)
        return (field(o,key))
    end
    local function scalar(o,key)
        local v=get(o,key)
        if type(v)=="boolean" or mod.valid(v) then return v end
    end
    local function params(param)
        if not param then return nil end
        return {
            cost=scalar(param,"_ConsumptionAmount"),
            duration=scalar(param,"_BoostTime"),
            interval=scalar(param,"_ActivateIntervalTime"),
            regeneration=scalar(param,"_GaugeAutoIncreaseValue"),
            combat=scalar(param,"_GaugeAutoIncreaseCombatValue"),
            passive_cost=scalar(param,"_TriggerConsumptionAmount"),
            passive_duration=scalar(param,"_TriggerBoostTime"),
            scar=scalar(param,"_ScarBreakAmount"),
            guard=scalar(param,"_GuardBlockAmount")
        }
    end
    -- Store only opaque session-local identities in diagnostics.
    local ids,seq={},0
    local function identity(o)
        if not readable(o) then return nil end
        local key=mod.address(o)
        if key==0 then return nil end
        if not ids[key] then seq=seq+1;ids[key]=seq end
        return ids[key]
    end
    local function inspect(name)
        local td=sdk.find_type_definition(name)
        if not td then return "missing" end
        local result={}
        for _,method in ipairs(td:get_methods() or {}) do
            local args={}
            for _,arg in ipairs(method:get_param_types() or {}) do args[#args+1]=arg:get_full_name() end
            result[#result+1]=method:get_name().."("..table.concat(args,",")..")"
        end
        table.sort(result)
        return result
    end
    local function hud_mode()
        local sm=sdk.get_native_singleton("via.SceneManager")
        local td=sdk.find_type_definition("via.SceneManager")
        if not (sm and td and td:get_method("get_CurrentScene")) then return nil end
        local scene=sdk.call_native_func(sm,td,"get_CurrentScene")
        if not scene then return nil end
        local find=scene:get_type_definition():get_method("findGameObject(System.String)")
        local obj=find and find:call(scene,"GUI025000")
        local typ=sdk.typeof("app.GUI025000")
        local gui=obj and typ and obj:call("getComponent",typ)
        return scalar(gui,"_DisplayedMode")
    end
    -- Survey actual runtime metadata once per status/capability interval. Never
    -- infer an installation or a stock value from an absent type or nil field.
    local function status_schema(s)
        local td=s:get_type_definition()
        local fields=td:get_fields()
        if type(fields)~="table" then return end
        local field="missing"
        for _,f in ipairs(fields) do
            if f:get_name()=="_AscendanceBoostAbility" then field="present" end
        end
        return #fields,field
    end
    local names={hunter="app.cHunterBoostAbility",ascendance="app.AscendanceLongSword.cHunterBoostAbility",
        boost_on="app.PlayerCommonSubAction.cBoostOn",boost_off="app.PlayerCommonSubAction.cBoostOff",
        passive="app.PlayerCommonActionComponent.acBoostPassiveTrigger"}
    local function survey(s)
        local info={field="unknown",types={}}
        if readable(s) then
            local ok,count,field=pcall(status_schema,s)
            if ok and count then info.field_count=count;info.field=field end
        end
        for key,name in pairs(names) do
            local ok,td=pcall(sdk.find_type_definition,name)
            info.types[key]=not ok and "unknown" or td and "present" or "missing"
        end
        return info
    end
    -- Keep the untracked diagnostic interval tied to the same current status.
    -- Address lookups here never assign a new public session ID.
    function native.same_source(h,row)
        if not readable(h) then return false end
        local s=h:call("get_HunterStatus")
        if not s then return row.state=="no_status" and not row.status end
        if not readable(s) or not row.status or ids[mod.address(s)]~=row.status then return false end
        local a,access=field(s,"_AscendanceBoostAbility")
        if access~=row.field_read then return false end
        if not a then return row.state=="unavailable" and not row.ability end
        return row.ability~=nil and ids[mod.address(a)]==row.ability
    end
    local function read(h,wp,cached)
        if not readable(h) then return {state="unbound"} end
        local s=h:call("get_HunterStatus")
        if not readable(s) then s=nil end
        local a,access=field(s,"_AscendanceBoostAbility")
        local row={hunter=identity(h),weapon=wp,status=identity(s),ability=identity(a)}
        local prev=stats.latest
        if mod.active_plugin.observer_sdk then
            row.field_read=access
            if prev and prev.hunter==row.hunter and prev.status==row.status and prev.ability==row.ability
                and prev.weapon==wp and prev.capabilities then row.capabilities=prev.capabilities
            else row.capabilities=survey(s) end
        end
        if not s then row.state="no_status";return row end
        if not a then row.state="unavailable";return row end
        row.gauge=scalar(a,"_GaugeValue")
        row.condition=scalar(a,"_BoostCondition")
        row.disabled=scalar(a,"_IsDisabled")
        row.interval=scalar(a,"_BoostIntervalTime")
        row.trigger=scalar(a,"_BoostTriggerInputCheck")
        row.decided=scalar(a,"_BoostInputDecidedTimer")
        row.executed=scalar(a,"_IsExecutedBoostOnInAction")
        if not mod.valid(row.gauge) or not mod.valid(row.condition)
            or type(row.disabled)~="boolean" then row.state="incomplete"
        elseif row.disabled then row.state="disabled"
        else row.state="observed" end
        -- Only presentation, extra diagnostics and parameters may be sampled slowly.
        if cached and row.ability and row.ability==cached.ability and row.hunter==cached.hunter
            and row.status==cached.status and row.state==cached.state and row.condition==cached.condition then
            row.timer_present=cached.timer_present;row.timer_stopped=cached.timer_stopped
            row.hit_count=cached.hit_count;row.last_gain=cached.last_gain;row.sub=cached.sub
            row.gauntlet=cached.gauntlet;row.effect=cached.effect
            row.param=cached.param;row.parameters=cached.parameters
        else
            row.timer_present=get(a,"_BoostTimer")~=nil
            row.timer_stopped=scalar(a,"_IsStopTimerDecrease")
            row.hit_count=scalar(a,"_AcceptedHitCount")
            row.last_gain=scalar(a,"_LastHitGain")
            row.sub=scalar(a,"_BoostActionSub")
            row.gauntlet=identity(get(a,"_GauntletObject"))
            row.effect=identity(get(a,"_BoostGauntletEffectContainer"))
            local param=get(a,"_Param")
            row.param=identity(param)
            row.parameters=params(param)
        end
        return row
    end
    function native.read(cached)
        local h=mod.cache and mod.cache.hunter
        if not (mod.alive and h and mod.active_plugin and mod.input_weapon_is_current(h)) then
            return {state="unbound"}
        end
        local ok,row=pcall(read,h,mod.active_plugin.id,cached)
        if ok then return row end
        stats.errors=stats.errors+1
        return {state="read_failed",error=tostring(row)}
    end
    local nextRead,nextHud,lastEvent=0,0,nil
    local function remember(now,row,edge)
        local events=stats.events
        if #events>=48 then table.remove(events,1) end
        events[#events+1]={time=now,weapon=row.weapon,hunter=row.hunter,ability=row.ability,
            condition=row.condition,gauge=row.gauge,arm=row.gauntlet,effect=row.effect,
            hud_mode=row.hud_mode,hit_count=row.hit_count,trigger=row.trigger,input=edge,
            paused=mod.boost.paused,tent=mod.boost.in_tent,state=row.state}
        lastEvent=now
        mod.status_dirty=true
    end
    function native.observe(now)
        if not mod.active_plugin or not mod.cfg.enabled then
            native.clear();return
        end
        local input=mod.input.edge or {}
        local edge=input.driver and "driver" or input.kbm_chord and "kbm_chord" or input.boost and "boost"
            or input.pad_driver and "pad_driver" or input.pad_boost and "pad_boost" or nil
        local prev=stats.latest
        local cached=not edge and now<nextRead and prev and prev.weapon==mod.active_plugin.id and prev
        if cached and not native.track then return end
        if not cached then nextRead=now+.2 end
        local row=native.read(cached)
        -- Sampling a missing capability does not make it a tracked boost frame.
        if mod.frame then row.sample_index=mod.frame.index end
        if row.ability and not stats.methods then
            stats.methods={}
            for _,name in ipairs({"app.AscendanceLongSword.cHunterBoostAbility","ace.TIMER",
                "app.PlayerCommonSubAction.cBoostOn","app.PlayerCommonSubAction.cBoostOff",
                "app.PlayerCommonActionComponent.acBoostPassiveTrigger"}) do
                local ok,value=pcall(inspect,name)
                stats.methods[name]=ok and value or "unavailable"
            end
        end
        if now>=nextHud or not prev or prev.condition~=row.condition or prev.ability~=row.ability then
            nextHud=now+1
            if sdk.get_native_singleton and sdk.call_native_func then
                local ok,value=pcall(hud_mode)
                if ok then row.hud_mode=value end
            end
        else row.hud_mode=prev.hud_mode end
        stats.latest=row;stats.samples=stats.samples+1
        if edge or not prev or prev.weapon~=row.weapon or prev.ability~=row.ability
            or prev.state~=row.state or prev.field_read~=row.field_read
            or prev.condition~=row.condition or prev.effect~=row.effect
            or prev.gauntlet~=row.gauntlet or prev.trigger~=row.trigger or prev.hud_mode~=row.hud_mode
            or prev.hit_count~=row.hit_count or not lastEvent or now-lastEvent>=2 then
            remember(now,row,edge)
        end
    end
    function native.clear()
        stats.latest=nil;nextRead=0;nextHud=0
    end
end
