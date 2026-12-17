-- Hunter-owned native boost. No Lua balance, timer, input injection or entity creation.
do
    local native={};mod.native2=native
    local stats={samples=0,errors=0,events={}}
    mod.stats.native2=stats
    local function get(o,key)
        if not o then return nil end
        local ok,value=pcall(o.get_field,o,key)
        if ok then return value end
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
    local function read(h,wp,cached)
        local s=h:call("get_HunterStatus")
        local a=get(s,"_AscendanceBoostAbility")
        local row={hunter=identity(h),weapon=wp,status=identity(s),ability=identity(a)}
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
            or prev.state~=row.state or prev.condition~=row.condition or prev.effect~=row.effect
            or prev.gauntlet~=row.gauntlet or prev.trigger~=row.trigger or prev.hud_mode~=row.hud_mode
            or prev.hit_count~=row.hit_count or not lastEvent or now-lastEvent>=2 then
            remember(now,row,edge)
        end
    end
    function native.clear()
        stats.latest=nil;nextRead=0;nextHud=0
    end
end
