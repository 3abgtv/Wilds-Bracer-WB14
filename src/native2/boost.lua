-- One local observation per UpdateBehavior. No synthetic gauge, clock or action.
do
    local boost,native=mod.boost,mod.native2
    local frame={index=0,epoch=0,continuous=false}
    mod.frame=frame
    local stats={activations=0,restarts=0,uncertain=0,requests=0,submitted=0,events={}}
    mod.stats.boost=stats
    local previous,current,owner,reason,highestReceipt
    local adapters={}
    local lastRequest,serialCounter=0,0
    local function log_event(kind,row,result)
        local events=stats.events
        if #events>=48 then table.remove(events,1) end
        events[#events+1]={frame=frame.index,time=frame.time,epoch=frame.epoch,
            weapon=row.weapon,ability=row.ability,gauge=row.gauge,condition=row.condition,
            serial=boost.serial,kind=kind,result=result,interval=row.interval,
            previous_gauge=previous and previous.gauge,activation_id=row.activation_id,
            decided=row.decided,executed=row.executed,trigger=row.trigger}
        mod.status_dirty=true
    end

    function frame.begin(now)
        frame.index=frame.index+1
        frame.time=now
        frame.continuous=false
        current=nil
        reason="not_sampled"
    end
    function boost.invalidate(why)
        if why=="disabled" or why=="paused" or why=="menu" or why=="tent" then
            mod.hotkey.release_required=true
        end
        if current or previous or stats.state~=why then mod.status_dirty=true end
        previous,current,owner=nil,nil,nil
        frame.continuous=false
        boost.serial=nil
        reason=why
        stats.state=why
        stats.serial=nil
        -- Keep historical diagnostics visible while the settings window is open.
        if why=="weapon_clear" or why=="no_player" then
            stats.last_request=nil
            stats.last_activation=nil
        end
    end
    local function blocked()
        if not mod.alive or not mod.cfg.enabled then return "disabled" end
        if not mod.active_plugin then return "unbound" end
        if boost.in_tent then return "tent" end
        if boost.paused then return "paused" end
        if mod.input.is_ui_open() or mod.hotkey.capture then return "menu" end
    end
    local function copy(row)
        local out={}
        for k,v in pairs(row) do
            if type(v)~="table" then out[k]=v end
        end
        if row.parameters then
            out.parameters={}
            for k,v in pairs(row.parameters) do out.parameters[k]=v end
        end
        return out
    end
    local function valid_owner()
        return current and owner==mod.active_plugin and current.frame_index==frame.index
            and mod.input_weapon_is_current(mod.cache.hunter)
    end
    function boost.current()
        local stop=blocked()
        if stop then return nil,stop end
        if not valid_owner() then return nil,reason or "stale" end
        return copy(current)
    end
    function boost.is_active()
        return not blocked() and valid_owner() and current.active or false
    end

    -- Private L0 extension point. No adapter is installed by this package.
    -- A native activation ID must increase exactly once per accepted activation,
    -- including reactivation while active. An input or a cost delta is not a receipt.
    function native.register_boost_adapter(id,adapter)
        assert(type(id)=="string" and id:match("^wp%d%d$") and id~="wp03","reserved boost owner")
        local p=mod.weapons[tonumber(id:sub(3))]
        assert(p and p.id==id and not adapters[id],"unknown or duplicate boost owner")
        assert(type(adapter)=="table" and type(adapter.submit)=="function"
            and type(adapter.activation_id)=="function","missing native boost contract")
        adapters[id]=adapter
    end
    local function activation_id(adapter,row)
        if not adapter then return nil end
        local ok,value=pcall(adapter.activation_id,copy(row))
        if not (ok and mod.valid(value) and value>=0 and value%1==0) then return nil end
        -- Discard stale receipts. Returning to an already seen ID is not a restart.
        if highestReceipt and value<highestReceipt then return nil end
        highestReceipt=value
        return value
    end
    local function command()
        local e=mod.input.edge
        if e.driver or e.kbm_chord or e.pad_driver then return "driver" end
        if e.boost or e.pad_boost then return "boost" end
    end
    function boost.request(kind,index)
        if index~=frame.index then return false,"stale_frame" end
        local stop=blocked()
        if stop then return false,stop end
        if not valid_owner() then return false,reason or "stale" end
        if current.weapon=="wp03" then return false,"native_owner" end
        if kind~="boost" and kind~="driver" then return false,"invalid_intent" end
        if kind~=command() or mod.hotkey.release_required then return false,"no_edge" end
        if lastRequest==index then return false,"duplicate" end
        lastRequest=index
        stats.requests=stats.requests+1
        local adapter=adapters[current.weapon]
        local accepted,result=false,"unavailable"
        if adapter and current.activation_id~=nil and not current.awaiting_receipt and frame.continuous then
            local ok,value=pcall(adapter.submit,kind,copy(current))
            accepted=ok and value==true
            result=not ok and "adapter_error" or accepted and "submitted" or "rejected"
        elseif adapter then
            result="unconfirmed"
        end
        if accepted then stats.submitted=stats.submitted+1 end
        stats.last_request={frame=index,weapon=current.weapon,kind=kind,result=result}
        current.request=result
        log_event(kind,current,result)
        return accepted,result
    end

    local function adjacent(row)
        return previous and previous.frame_index+1==frame.index and owner==mod.active_plugin
            and previous.hunter==row.hunter and previous.status==row.status
            and previous.ability==row.ability and previous.weapon==row.weapon
            and frame.time>=previous.time and frame.time-previous.time<=.25
    end
    local function transition(row,adapter)
        if not frame.continuous then return row.active and "attached" or "idle" end
        if not row.active then return previous.active and "ended" or "idle" end
        if adapter then
            local old,new=previous.activation_id,row.activation_id
            -- A condition edge can precede its receipt. Wait for that ID before
            -- accepting another request or classifying a later ID as a restart.
            if old and new==old and (not previous.active or previous.awaiting_receipt) then
                row.awaiting_receipt=true
            end
            if not previous.active then return "activated" end
            if old and new and new==old+1 then
                return previous.awaiting_receipt and "active" or "restarted"
            end
            if old~=new or (new==nil and boost.serial~=nil) then return "uncertain" end
        elseif not previous.active then return "activated"
        elseif row.gauge<previous.gauge or (row.executed==true and previous.executed==false)
            or (mod.valid(row.decided) and mod.valid(previous.decided)
                and row.decided>0 and previous.decided<=0) then
            return "uncertain"
        end
        return "active"
    end
    function native.track(row)
        local stop=blocked()
        if stop then boost.invalidate(stop);return end
        if not row or row.state~="observed" then boost.invalidate(row and row.state or "unavailable");return end
        if not (row.ability and row.status and row.hunter) or row.weapon~=mod.active_plugin.id
            or (row.condition~=0 and row.condition~=1) then
            boost.invalidate("incomplete");return
        end
        frame.continuous=adjacent(row) or false
        if not frame.continuous then highestReceipt=nil end
        local adapter=adapters[row.weapon]
        row.frame_index=frame.index
        row.time=frame.time
        row.active=row.condition==1
        row.activation_id=activation_id(adapter,row)
        local event=transition(row,adapter)
        if event=="uncertain" then
            frame.continuous=false
            stats.uncertain=stats.uncertain+1
        end
        if not frame.continuous then frame.epoch=frame.epoch+1 end
        if event=="activated" or event=="restarted" then
            serialCounter=serialCounter+1
            boost.serial=serialCounter
            stats.last_activation=serialCounter
            stats.activations=stats.activations+1
            if event=="restarted" then stats.restarts=stats.restarts+1 end
        elseif not row.active or not frame.continuous then
            boost.serial=nil
        end
        row.serial=boost.serial
        row.epoch=frame.epoch
        row.continuous=frame.continuous
        row.transition=event
        stats.state=event
        stats.serial=boost.serial
        current,owner,reason=row,mod.active_plugin,nil
        if event~="active" and (event~="idle" or not frame.continuous) then log_event(event,row) end
        local kind=command()
        if kind and row.weapon~="wp03" then boost.request(kind,frame.index) end
        previous=row
    end
end
