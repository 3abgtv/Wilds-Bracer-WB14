-- Public read-only observers. The host owns registration, lifetime, GUI and input.
do
    local stats={}
    mod.stats.observers=stats
    local function live(o)
        return o and sdk.is_managed_object and sdk.is_managed_object(o)==true
    end
    local function index(n)
        return mod.valid(n) and n>=0 and n%1==0 and n<=2147483647
    end
    local function identity(o)
        if live(o) then
            local addr=mod.address(o)
            if mod.valid(addr) and addr>0 then return addr end
        end
    end
    -- These objects belong to this update. Never export a reference or retain a layer.
    local function read_pose(m,sample,diagnostic)
        local c=m.cache
        if not live(c.hunter) or not live(c.handling) or not m.input_weapon_is_current(c.hunter) then return end
        local drawn=c.hunter:call("get_IsWeaponOn")
        if type(drawn)~="boolean" then return end
        if not drawn then sample.weapon_drawn=false;return end
        local controller,component=identity(c.action_ctrl),identity(c.motion)
        if not controller or not component or identity(c.hunter:call("get_BaseActionController"))~=controller then return end
        local check_owner=diagnostic or type(c.motion)=="userdata"
        if check_owner and not m.native2.motion_attached() then return end
        local act,cat,idx,name=m.current_action(c.hunter)
        if type(name)~="string" or name=="" or not index(cat) or not index(idx) then return end
        -- Do not combine a new action with the sequence seen during input sampling.
        local addr=identity(act)
        if not addr or addr~=m.input.last_action_addr or name~=m.input.last_action_short then return end
        if identity(c.motion)~=component then return end
        local count=c.motion:call("getLayerCount")
        if not index(count) or count<1 or identity(c.motion)~=component then return end
        local layer=c.motion:call("getLayer",0)
        local layer_id=identity(layer)
        if not layer_id then return end
        local bank=layer:call("get_MotionBankID")
        if not index(bank) or not live(layer) then return end
        local motion=layer:call("get_MotionID")
        if not index(motion) or not live(layer) then return end
        local frame=layer:call("get_Frame")
        if not m.valid(frame) or frame<0 or identity(layer)~=layer_id then return end
        if check_owner and not m.native2.motion_attached() then return end
        if not live(c.hunter) or not live(c.handling) or not m.input_weapon_is_current(c.hunter)
            or not live(c.hunter) or identity(c.hunter:call("get_BaseActionController"))~=controller
            or identity(c.motion)~=component or identity(c.action_ctrl)~=controller then return end
        local fresh,current_cat,current_idx,current_name=m.current_action(c.hunter)
        if identity(fresh)~=addr or cat~=current_cat or idx~=current_idx or name~=current_name then return end
        if identity(c.motion)~=component or c.motion:call("getLayerCount")~=count
            or identity(c.motion)~=component or identity(c.motion:call("getLayer",0))~=layer_id
            or not live(c.hunter) or c.hunter:call("get_IsWeaponOn")~=true then return end
        sample.weapon_drawn=true
        sample.action_name,sample.action_category,sample.action_index=name,cat,idx
        sample.motion_bank,sample.motion_id,sample.motion_frame=bank,motion,frame
        return controller,component,layer_id
    end
    local function input_copy(m,id,now,pose)
        local edge=m.input.edge
        local sample={weapon=id,time=now,frame_index=m.frame.index,action_seq=m.input.action_seq,
            boost_pressed=edge.boost==true or edge.pad_boost==true,
            driver_pressed=edge.driver==true or edge.pad_driver==true or edge.kbm_chord==true,
            dodge_pressed=edge.dodge==true}
        if pose then for k,v in pairs(pose) do sample[k]=v end end
        return sample
    end
    function mod.native2.register_observer(id,version,own,observe,diagnose)
        assert(version==mod.SDK_VERSION and type(own)=="boolean","observer SDK mismatch")
        assert(type(observe)=="function","observer must return a function: "..id)
        local p={id=id,wp_type=tonumber(id:sub(3)),name=id,hosted=true,external_hud=true,
            bracer_animation=own,observer_sdk=version,ready=false}
        local stream=diagnose and mod.native2.diagnostic_stream(p,diagnose)
        local last_ctrl,last_motion,last_layer,last_serial
        local function clear()
            last_ctrl,last_motion,last_layer,last_serial=nil,nil,nil,nil
            p.observation=nil
            stats[id]=nil
            mod.status_dirty=true
        end
        function p.on_activate()
            clear()
            if stream then stream.start() end
            p.ready=true
        end
        function p.on_teardown()
            p.ready=false
            if stream then stream.clear() end
            clear()
        end
        function p.on_tick(m,now)
            if not p.ready or m.active_plugin~=p then return end
            local row=m.stats.native2.latest
            local tracked=row and row.frame_index==m.frame.index and row.weapon==id
            local trusted=tracked and row.active and row.serial and not row.awaiting_receipt
            local key=stream and stream.open(row)
            if not tracked and p.observation then clear() end
            local pose,ctrl,motion,layer
            if key or trusted then
                pose={}
                local ok
                ok,ctrl,motion,layer=pcall(read_pose,m,pose,key~=nil)
                if not ok then pose,ctrl,motion,layer=nil,nil,nil,nil end
            end
            if key and not stream.deliver(key,row,input_copy(m,id,now,pose),ctrl,motion,layer) then
                -- The actor or status changed while reading the layer. Neither
                -- callback can safely consume this frame.
                clear();m.boost.invalidate("stale");m.native2.clear()
                return
            end
            if not tracked then return end
            if not p.observation or not row.continuous then
                p.observation={}
                last_ctrl,last_motion,last_layer,last_serial=nil,nil,nil,nil
                stats[id]=p.observation
            end
            -- Do not pass the live host, its sample table, SDK objects or input queues.
            if not trusted then ctrl,motion,layer,pose=nil,nil,nil,nil end
            local sample=input_copy(m,id,now,pose)
            sample.gauge,sample.condition,sample.hud_mode=row.gauge,row.condition,row.hud_mode
            sample.epoch,sample.continuous=row.epoch,row.continuous
            sample.active,sample.serial,sample.transition,sample.request=row.active,row.serial,row.transition,row.request
            if trusted and sample.dodge_pressed then m.status_dirty=true end
            sample.motion_continuous=layer~=nil and row.serial==last_serial and ctrl==last_ctrl
                and motion==last_motion and layer==last_layer
            last_ctrl,last_motion,last_layer,last_serial=ctrl,motion,layer,row.serial
            local ok,err=pcall(observe,p.observation,sample)
            if not ok then
                p.on_teardown()
                m.fail("observer."..id,err)
            end
        end
        mod.register_weapon(p)
    end
end
