-- MODULE ui/native_hud
do
local initialize=(function()
-- Pure-Lua L0 GUI025000 native Boost HUD adapter with a single renderer and bounded native startup.
return function(mod)
    local PFB_PATH="wb_boost/hud/wb14_hud_gui025000.pfb"
    local PANEL_PATHS={
        all="/RootWindow/PNL_All",
        scale="/RootWindow/PNL_All/PNL_Scale",
        pat00="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00",
        gauge_all="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_GaugeAll",
        gauge_main="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_GaugeAll/PNL_GaugeMain",
        timer="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_GaugeAll/PNL_GaugeMain/PNL_Timer",
        mini_gauge="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_GaugeAll/PNL_MiniBoostGauge",
        state_all="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_StateAll",
        time_few="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/PNL_GaugeAll/PNL_GaugeMain/PNL_TimeFew",
    }

    local nh={
        ready=false,drawing=false,
        pfb_res=nil,pfb_holder=nil,pfb_obj=nil,next_retry=0,
        owner_go=nil,instance=nil,gui_comp=nil,view=nil,
        panels={},
        prev_stocks=nil,prev_active=false,prev_warn=false,prev_serial=nil,
        stats={
            state="idle",ready=false,drawing=false,controls=0,
            syncs=0,retries=0,error=nil,
        },
    }
    mod.native_hud=nh
    mod.stats.native_hud=nh.stats

    local function wanted()
        if not mod.hud or not mod.hud.surface_ready() then return false end
        return mod.alive==true and mod.cfg and mod.cfg.enabled~=false
            and mod.cfg.boost_hud~=false
            and mod.active_plugin~=nil
            and mod.cache and mod.cache.hunter~=nil and mod.cache.go~=nil
    end

    local function count_panels()
        local c=0
        for _,v in pairs(nh.panels) do if v~=nil then c=c+1 end end
        nh.stats.controls=c
        return c
    end

    local panel_states={}
    function nh.reserves_main()
        return wanted() and not nh.no_snapshot
    end

    local function destroy_instance(reason)
        if nh.instance then
            pcall(function()
                if nh.view then pcall(function() nh.view:call("set_Visible",false) end) end
                if nh.gui_comp then pcall(function() nh.gui_comp:call("set_Enabled",false) end) end
                nh.instance:call("destroy",nh.instance)
            end)
        end
        panel_states={}
        nh.stats.state_error=nil;nh.stats.frame_error=nil
        nh.instance=nil;nh.gui_comp=nil;nh.view=nil;nh.panels={}
        nh.ready=false;nh.drawing=false
        nh.stats.ready=false;nh.stats.drawing=false;nh.stats.controls=0
        if reason then nh.stats.state=reason end
    end

    function nh.hide()
        nh.drawing=false
        nh.stats.drawing=false
        if nh.view then pcall(function() nh.view:call("set_Visible",false) end) end
        if nh.gui_comp then pcall(function() nh.gui_comp:call("set_Enabled",false) end) end
    end

    function nh.stop()
        nh.pending=nil;nh.no_snapshot=nil;nh.next_retry=0
        nh.hide()
        nh.prev_stocks=nil;nh.prev_active=false;nh.prev_warn=false;nh.prev_serial=nil
    end

    function nh.on_weapon_switch()
        nh.stop()
    end

    function nh.release()
        nh.pending=nil;nh.next_retry=0;nh.no_snapshot=nil
        destroy_instance("released")
        nh.owner_go=nil
        nh.loaded_method=nil
        nh.pfb_res=nil;nh.pfb_holder=nil;nh.pfb_obj=nil;nh.next_retry=0
        nh.prev_stocks=nil;nh.prev_active=false;nh.prev_warn=false;nh.prev_serial=nil
    end

    function nh.is_drawing()
        if not wanted() then return false end
        return nh.ready==true and nh.drawing==true
            and nh.instance~=nil and nh.view~=nil
            and nh.panels.gauge_all~=nil and nh.panels.gauge_main~=nil
    end

    local function lookup_panel(view,fullPath)
        if nh.gui_comp and sdk.typeof then
            local ok,obj=pcall(function()
                return nh.gui_comp:call("getObject(System.String, System.Type)",fullPath,sdk.typeof("via.gui.Panel"))
            end)
            if ok and obj then return obj end
        end
        local short=fullPath:match("([^/]+)$")
        for _,m in ipairs({"getObject","getPanelByPath","findPanel"}) do
            local ok,obj=pcall(function() return view:call(m,fullPath) end)
            if ok and obj then return obj end
        end
        local okR,root=pcall(function() return view:call("get_RootWindow") end)
        if okR and root then
            local rel=fullPath:gsub("^/RootWindow/","")
            for _,p in ipairs({rel,fullPath,short}) do
                if p then
                    local okO,obj=pcall(function() return root:call("getObject",p) end)
                    if okO and obj then return obj end
                end
            end
        end
        if short then
            local okS,objS=pcall(function() return view:call("findPanel",short) end)
            if okS and objS then return objS end
        end
        return nil
    end

    local function cache_controls()
        nh.panels={}
        if not nh.view then return false end
        for key,path in pairs(PANEL_PATHS) do
            nh.panels[key]=lookup_panel(nh.view,path)
        end
        count_panels()
        return nh.panels.gauge_all~=nil and nh.panels.gauge_main~=nil
            and nh.panels.timer~=nil and nh.panels.mini_gauge~=nil
    end

    function nh.prepare()
        if not wanted() then return false end
        local go=mod.cache.go
        if nh.owner_go and not mod.same(nh.owner_go,go) then
            destroy_instance("owner_changed")
        end
        nh.owner_go=go
        if nh.ready and nh.instance and nh.view then return true end
        if nh.next_retry and os.clock()<nh.next_retry then return false end
        if not (sdk and sdk.create_resource) then
            nh.stats.state="missing_sdk"
            return false
        end
        if not nh.pfb_res then
            local okR,res=pcall(sdk.create_resource,"via.PrefabResource",PFB_PATH)
            if not (okR and res) then
                nh.stats.state="missing_prefab"
                return false
            end
            nh.pfb_res=res
            if res.create_holder then
                pcall(function() nh.pfb_holder=res:create_holder("via.PrefabResourceHolder"):add_ref() end)
            end
        end

        if not nh.instance then
            local pos=Vector3f and Vector3f.new and Vector3f.new(0,0,0) or {x=0,y=0,z=0}
            local inst=nil
            -- Standby is asynchronous. Keep one prefab across retries.
            if not nh.pfb_obj then
                local obj=sdk.create_instance("via.Prefab")
                if not obj then nh.stats.state="prefab_unavailable";return false end
                nh.pfb_obj=obj:add_ref()
                local td=obj.get_type_definition and obj:get_type_definition()
                local pathSetter=td and (td:get_method("set_Path(System.String)") or td:get_method("set_Path"))
                if pathSetter then
                    pathSetter:call(obj,PFB_PATH)
                    nh.stats.binding="path"
                elseif nh.pfb_holder then
                    obj:call("set_Resource",nh.pfb_holder)
                    nh.stats.binding="holder"
                else
                    nh.stats.state="no_resource_binding"
                    nh.pfb_obj=nil
                    return false
                end
                obj:call("set_Standby",true)
                nh.loaded_method=td and (td:get_method("get_Ready") or td:get_method("get_IsLoaded"))
                nh.route=1;nh.route_tries=0
                local bound,path=pcall(obj.call,obj,"get_Path")
                nh.stats.path=bound and type(path)=="string" and path or nil
            end
            local obj=nh.pfb_obj
            if nh.loaded_method then
                local loaded=nh.loaded_method:call(obj)
                nh.stats.resource_ready=loaded==true
                if loaded==false then
                    nh.stats.state="waiting_resource"
                    return false
                end
            end
            -- Use at most one creation request per retry. Support the same
            -- overloads as the L0 gauntlet loader without creating sibling views.
            nh.stats.attempts=(nh.stats.attempts or 0)+1
            local route=nh.route
            local ok
            if route==3 then
                nh.stats.factory="resource"
                ok,inst=pcall(function()return nh.pfb_res:instantiate(pos)end)
            else
                local method=route==2 and "instantiate" or "instantiate(via.vec3)"
                nh.stats.factory=method
                ok,inst=pcall(obj.call,obj,method,pos)
            end
            if not ok or not inst then
                if not ok then nh.stats.error=tostring(inst) end
                nh.route_tries=nh.route_tries+1
                if not ok or nh.route_tries>=3 then
                    nh.route=route%3+1;nh.route_tries=0
                end
                nh.stats.state="instantiate_pending"
                return false
            end
            nh.instance=inst
            if inst.add_ref then pcall(function() inst:add_ref() end) end
        end

        if not nh.gui_comp and sdk.typeof then
            pcall(function()
                nh.gui_comp=nh.instance:call("getComponent(System.Type)",sdk.typeof("via.gui.GUI"))
            end)
        end
        if not nh.gui_comp then
            nh.stats.state="waiting_gui_component"
            return false
        end

        local okV,view=pcall(function() return nh.gui_comp:call("get_View") end)
        if not (okV and view) then
            nh.stats.state="waiting_gui_view"
            return false
        end
        nh.view=view
        view:call("set_Visible",false)

        if not cache_controls() then
            nh.stats.missing=""
            for k in pairs(PANEL_PATHS) do if not nh.panels[k] then nh.stats.missing=nh.stats.missing.." "..k end end
            nh.stats.state="controls_unresolved"
            nh.next_retry=os.clock()+0.5
            return false
        end

        nh.next_retry=0
        nh.ready=true
        nh.stats.ready=true
        nh.stats.error=nil;nh.stats.missing=nil;nh.stats.state="ready"
        return true
    end

    local function set_panel_state(panel,stateName,frame)
        if not panel then return end
        pcall(function() panel:call("set_Visible",true) end)
        if stateName and panel_states[panel]~=stateName then
            local ok,err=pcall(function() panel:call("set_PlayState",stateName) end)
            panel_states[panel]=stateName
            if not ok then nh.stats.state_error=tostring(err) end
        end
        if frame~=nil then
            local ok,err=pcall(function() panel:call("set_PlayFrame",frame+0.0) end)
            if not ok then nh.stats.frame_error=tostring(err) end
        end
    end

    local function drive_controls(s)
        local p=nh.panels
        local scale=math.max(0.3,math.min(4.0,mod.cfg.hud_scale or 0.85))
        local hx=math.max(0.0,math.min(1.0,mod.cfg.hud_x or 0.5))
        local hy=math.max(0.0,math.min(1.0,mod.cfg.hud_y or 0.875))



        if p.scale and Vector3f and Vector3f.new then
            pcall(function() p.scale:call("set_Scale",Vector3f.new(scale,scale,1.0)) end)
            pcall(function()
                p.scale:call("set_Position",Vector3f.new((hx-0.5)*1920.0,(hy-0.875)*1080.0,0.0))
            end)
        end

        set_panel_state(p.all,"DEFAULT")
        set_panel_state(p.pat00,"DEFAULT")
        set_panel_state(p.gauge_all,"DEFAULT")
        set_panel_state(p.gauge_main,s.active and "ACTIVE" or "DEFAULT")

        if p.mini_gauge then
            -- Map 0..3 reserve gauge onto 0..300 frames
            set_panel_state(p.mini_gauge,s.active and "ACTIVE" or "DEFAULT",math.floor(s.reserve*100+0.5))
        end
        if p.timer then
            if s.active and s.time>0 then
                set_panel_state(p.timer,"ACTIVE",s.time*100)
            else
                pcall(function() p.timer:call("set_Visible",false) end)
            end
        end
        if p.time_few then
            local warn=s.active and s.time>0 and s.time<=0.30
            pcall(function() p.time_few:call("set_Visible",warn) end)
        end
        if p.state_all then
            set_panel_state(p.state_all,s.active and "ACTIVE" or "DEFAULT")
        end
    end

    local function emit_hud_audio(s)
        local ba=mod.boost_audio
        if not ba then return end
        local stocks=s.ready_stocks or 0
        local warn=s.active and s.time>0 and s.time<=0.30
        if nh.prev_stocks~=nil and stocks>nh.prev_stocks then
            ba.trigger("hud_stock")
        end
        if s.active and nh.prev_serial~=nil and s.serial>nh.prev_serial then
            ba.trigger("hud_active")
        elseif nh.prev_active and not s.active and not s.ending then
            ba.trigger("hud_end")
        elseif warn and not nh.prev_warn then
            ba.trigger("hud_warn")
        end
        nh.prev_stocks=stocks
        nh.prev_active=s.active or (nh.prev_active and s.ending)
        nh.prev_warn=warn
        nh.prev_serial=s.serial
    end

    local function sync(now,snap)
        local s=snap or (mod.presentation and mod.presentation.active_state())
        if s and s.visible and not s.paused then emit_hud_audio(s)
        elseif not s or not s.visible then nh.prev_stocks=nil;nh.prev_serial=nil;nh.prev_warn=false;nh.prev_active=false end
        if not wanted() then
            nh.pending=nil;nh.no_snapshot=nil;nh.next_retry=0
            if nh.instance or nh.drawing then destroy_instance("disabled") end
            nh.pfb_obj=nil;nh.loaded_method=nil
            nh.stats.state=mod.cfg.boost_hud==false and "hidden" or "waiting_surface_or_owner"
            return
        end
        nh.no_snapshot=not s or not s.visible
        if nh.no_snapshot then
            nh.pending=nil
            nh.hide()
            return
        end
        local ok,err=pcall(function()
            if now<nh.next_retry then return end
            if not nh.prepare() then
                nh.pending=nh.pending or now
                nh.stats.reason=nh.stats.state
                nh.drawing=false;nh.stats.drawing=false
                -- Retain one asynchronous request. A slow load must not restart
                -- the standby cycle, nor unlock another renderer.
                nh.next_retry=now+((now-nh.pending>=2) and 1 or .1)
                nh.stats.retries=nh.stats.retries+1
                return
            end
            nh.pending=nil
            drive_controls(s)
            if not nh.drawing then
                nh.gui_comp:call("set_Enabled",true)
                nh.view:call("set_Visible",true)
            end
            if not nh.drawing or nh.stats.syncs%60==0 then
                local function check(o,method)
                    local ok,val=pcall(function() return o:call(method) end)
                    if ok and val==false then return false end
                    return true
                end
                if not check(nh.gui_comp,"get_Enabled") or not check(nh.view,"get_Visible")
                    or not check(nh.panels.gauge_main,"get_Visible") then
                    nh.stats.reason="hidden_after_enable"
                    nh.stats.retries=nh.stats.retries+1
                    destroy_instance("hidden_after_enable")
                    nh.next_retry=now+1
                    return
                end
            end
            nh.drawing=true
            nh.stats.ready=true
            nh.stats.drawing=true
            nh.stats.state=(nh.stats.state_error or nh.stats.frame_error) and "control_error" or "drawing"
            nh.stats.syncs=nh.stats.syncs+1
        end)
        if not ok then
            nh.stats.error=tostring(err)
            nh.stats.retries=nh.stats.retries+1
            destroy_instance("retry_after_error")
            nh.pfb_obj=nil;nh.loaded_method=nil;nh.next_retry=now+2
            if mod.fail then mod.fail("native_hud",err) end
        end
    end
    function nh.sync(now,snap)
        sync(now,snap)
        local state=nh.stats.state
        local weapon=snap and snap.weapon_id
        if (nh.reported~=state or nh.stats.weapon~=weapon) and
            (state=="drawing" or state=="control_error" or now>=(nh.report_after or 0)) then
            nh.reported=state;nh.stats.weapon=weapon;nh.report_after=now+3
            if log and log.info then
                log.info(string.format("[WB14 GUI025000] %s %s controls=%d binding=%s factory=%s reason=%s",
                    tostring(weapon),state,nh.stats.controls,tostring(nh.stats.binding),tostring(nh.stats.factory),
                    tostring(nh.stats.frame_error or nh.stats.state_error or nh.stats.error or nh.stats.missing or "-")))
            end
        end
    end
end
end)()
initialize(mod)
end
