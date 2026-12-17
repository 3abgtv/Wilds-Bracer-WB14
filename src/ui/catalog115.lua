-- Private GUI025000 catalog only. A display stock always occupies 200 points.
-- The engine still decides the cost, active state and remaining time.
do
    local fields={"Gauge_Max","Gauge_Threshold","Gauge_Current","Gauge_Timer"}
    local base="/RootWindow/PNL_All/PNL_Scale/PNL_Pat00/"
    local function variable(gui,name,kind)
        local v=assert(gui:call("findParameterVariable(System.String)",name),"missing "..name)
        assert(v:call("IsValid")==true and v:call("get_Name")==name and
            v:call("get_ParameterType")==kind and mod.same(gui,v:call("get_Component")),"invalid "..name)
        return v
    end
    local function apply_mode(nh,mode)
        local selector=variable(nh.gui_comp,"State_GaugeMode",20)
        if selector:call("get_ValueState")~=mode then selector:call("set_ValueState",mode) end
        nh.stats.selector=selector:call("get_ValueState")
        return nh.stats.selector==mode
    end
    local function panel_mode(panel,mode)
        if panel:call("get_PlayState")~=mode then panel:call("set_PlayState",mode) end
        return panel:call("get_PlayState")
    end
    function mod.drive_hud115(nh,s,lookup)
        local p=mod.active_plugin
        assert(nh==mod.native_hud and nh.instance and p and p.bracer.hud=="catalog" and s.weapon_id==p.id)
        assert(mod.valid(s.reserve) and mod.valid(s.time) and mod.valid(s.remaining))
        local active=s.active and s.remaining>0
        local stocks=math.min(3,math.max(0,s.reserve))
        local mode=active and "BOOST" or (stocks+1e-6>=1 and "ACTIVE" or "CHARGE")
        local timer=active and math.min(100,math.max(0,s.time*100)) or 0
        local request={Gauge_Max=600,Gauge_Threshold=200,Gauge_Current=stocks*200,Gauge_Timer=timer}
        local cache=nh.parameters
        if not cache then
            local initial={}
            for _,name in ipairs(fields) do
                initial[name]=variable(nh.gui_comp,name,4):call("get_ValueFloat")
                assert(mod.valid(initial[name]),"invalid "..name)
            end
            cache={id=mod.address(nh.gui_comp),weapon=p.id}
            assert(mod.valid(cache.id) and cache.id>0,"missing catalog identity")
            nh.parameters=cache
            nh.stats.parameters={initial=initial}
        end
        assert(cache.id==mod.address(nh.gui_comp) and cache.weapon==p.id,"HUD owner changed")
        local edge=not nh.drawing or mode~=cache.mode or s.serial~=cache.serial
        local verify=edge or nh.stats.syncs%30==0
        local info=nh.stats.parameters
        if verify then
            local ok,selected=pcall(apply_mode,nh,mode)
            nh.stats.selector_ok=ok and selected==true
            -- The authored timer has a separate state machine. Setting Visible
            -- alone leaves its ACTIVE pose at frame zero during Boost.
            nh.stats.main_mode=panel_mode(nh.panels.gauge_main,mode)
            nh.stats.timer_mode=panel_mode(nh.panels.timer,mode)
            local parent=lookup(nh.view,base.."PNL_Symbol/PNL_TimerHeal")
            if parent then parent:call("set_Visible",true) end
            nh.stats.timer_parent=parent~=nil
            local guide=assert(lookup(nh.view,base.."PNL_Guide"))
            guide:call("set_Visible",false)
            info.guide_visible=guide:call("get_Visible")
            assert(info.guide_visible==false,"guide still visible")
        end
        for _,name in ipairs(fields) do
            local value=request[name]
            if verify or cache[name]~=value then
                local v=variable(nh.gui_comp,name,4)
                if cache[name]~=value or math.abs(v:call("get_ValueFloat")-value)>.001 then
                    v:call("set_ValueFloat",value+0.0)
                end
                local read=v:call("get_ValueFloat")
                assert(mod.valid(read) and math.abs(read-value)<.01,"write mismatch "..name)
                cache[name]=value
                info.actual=info.actual or {}
                info.actual[name]=read
            end
        end
        nh.panels.timer:call("set_Visible",active)
        nh.panels.time_few:call("set_Visible",active and timer<=30)
        info.requested=request
        info.stocks=math.min(3,math.floor(stocks+1e-6))
        info.mode=mode;info.serial=s.serial
        info.seconds=active and math.ceil(s.remaining*10)/10 or 0
        cache.mode=mode;cache.serial=s.serial
    end

    -- Only numbers, never the legacy bar. Use the same snapshot as the GUI
    -- and the existing surface callback. Keep all engine calls out of paint.
    function mod.draw_catalog_numbers(hud)
        local p,nh=mod.active_plugin,mod.native_hud
        if not (p and p.bracer and p.bracer.hud=="catalog" and nh and nh.drawing
            and nh.parameters and nh.parameters.weapon==p.id and mod.cfg.boost_hud and mod.cfg.native_hud
            and mod.cfg.enabled and not mod.boost.in_tent and d2d and d2d.text) then
            if nh then nh.stats.numbers=nil end
            return
        end
        local a=nh.stats.parameters
        if not a or not a.mode then return end
        local w,h=d2d.surface_size()
        if not (mod.valid(w) and mod.valid(h) and w>64 and h>64) then return end
        local s=math.max(.6,math.min(2.5,(mod.cfg.hud_scale or .85)*h/1080))
        local size=math.floor(19*s+.5)
        if not hud.catalog_font or hud.catalog_size~=size then
            hud.catalog_font=assert(d2d.Font.new("Segoe UI",size))
            hud.catalog_size=size
        end
        local value=string.format("%d/3",a.stocks)
        if a.seconds>0 then value=value..string.format("   %.1fs",a.seconds) end
        local x=math.max(6,math.min(w-130*s,w*(mod.cfg.hud_x or .5)+148*s))
        local y=math.max(6,math.min(h-32*s,h*(mod.cfg.hud_y or .875)))
        local color=a.seconds>0 and a.seconds<=5 and 0xFFFFA156 or 0xFFFFE6AF
        d2d.text(hud.catalog_font,value,x+1,y+1,0xE0000000)
        d2d.text(hud.catalog_font,value,x,y,color)
        nh.stats.numbers=value
    end
end
