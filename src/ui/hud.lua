-- MODULE ui/hud
do
local initialize=(function()
-- Unified 652-sprite D2D Boost Gauge HUD (author visual style, default scale 0.75).
return function(mod)
    local hud={
        bank={},fonts={},
        ready=false,d2d_ok=false,registered=false,loading=nil,
        error="pending",images_loaded=0,calls=0,
        view={visible=false,main_visible=false,reserve=0,time=0,active=false,ending=false,core_lit=false,available=false},
        art={frames=24,slices=12,event_frames=8,tiles={
            {x=0,y=110,w=63,h=26},{x=0,y=85,w=69,h=36},{x=4,y=65,w=74,h=42},{x=19,y=49,w=70,h=46},
            {x=39,y=38,w=63,h=48},{x=61,y=30,w=54,h=50},{x=82,y=27,w=45,h=50},{x=103,y=26,w=36,h=52},
            {x=123,y=26,w=26,h=56},{x=141,y=26,w=19,h=59},{x=157,y=26,w=20,h=56},{x=169,y=27,w=26,h=38},
        }},
        motion={
            clock=0,pip_burst={0,0,0},ignite=0,refill=0,cooldown=0,
            fill=0,fill_from=0,reject=0,expiry=0,arrival=0,
            fire_frame=1,core_frame=1,pip_frame=1,fire_tiles=0,
            arrival_frame=1,expiry_frame=1,reject_frame=1,
        },
        shown_reserve=0,shown_time=0,
    }
    mod.hud=hud
    mod.stats.hud={renderer="hidden",ready=false,state="pending",resources=0,images_loaded=0,fonts_loaded=0,calls=0}

    local PREFIX="WB14_HUD/"
    local FILL_SECONDS,REJECT_SECONDS,EXPIRY_SECONDS=0.35,0.6,0.6
    local TIME_WARN_FRACTION=0.30
    local function clamp(v,a,b) return math.max(a,math.min(b,v)) end
    local function pad(i) return string.format("%03d",i) end
    local function step_idx(f,n) return math.max(1,math.min(n,math.floor(f*n+0.5))) end
    hud.clamp=clamp

    local art=hud.art
    local m=hud.motion
    local names={pip={},flame={},time_warning={}}
    for i=1,12 do names.time_warning[i]=string.format("fx_time_warning_%02d",i) end
    for i=1,64 do names.pip[i]="pip_"..pad(i) end
    for i=1,96 do names.flame[i]="flame_"..pad(i) end

    local fx={fire={},core_warm={},core_cool={},pip_warm={},pip_cool={},ignite={},ready={},cooldown={},reject={},expiry={},arrive_warm={},arrive_cool={}}
    for _,kind in ipairs({"arrive_warm","arrive_cool"}) do
        for f=1,18 do fx[kind][f]=string.format("fx_%s_%02d",kind,f) end
    end
    for f=1,12 do fx.reject[f]=string.format("fx_reject_%02d",f) end
    for f=1,18 do fx.expiry[f]=string.format("fx_expiry_%02d",f) end
    for i=1,art.slices do
        fx.fire[i]={}
        for f=1,art.frames do fx.fire[i][f]=string.format("fx_fire_%02d_%02d",i,f) end
    end
    for _,kind in ipairs({"core_warm","core_cool","pip_warm","pip_cool","ignite","ready","cooldown"}) do
        local n=(kind=="ignite" or kind=="ready" or kind=="cooldown") and art.event_frames or art.frames
        for f=1,n do fx[kind][f]=string.format("fx_%s_%02d",kind,f) end
    end

    local function clear_motion()
        m.ignite=0;m.refill=0;m.cooldown=0;m.fill=0;m.fill_from=0;m.reject=0;m.expiry=0;m.arrival=0
        for i=1,3 do m.pip_burst[i]=0 end
    end
    local function hide_motion()
        m.live=false;m.last_wall=nil;clear_motion()
    end
    local function reset_motion()
        hide_motion();m.clock=0;m.serial=nil
    end
    local function event_frame(left,duration)
        return math.min(8,1+math.floor((1-left/duration)*8))
    end

    -- A registered callback is not a usable surface. Require one completed
    -- frame before any consumer, including the managed prefab, may load.
    function hud.surface_ready()
        return mod.alive and hud.live==true and hud.api==d2d and not hud.d2d_failed
    end
    function hud.visible()
        if not hud.surface_ready() then return false end
        local p=mod.active_plugin
        if not (mod.alive and mod.cfg.enabled and mod.cfg.boost_hud~=false and p) then return false end
        if p.uses_hosted_hud then return false end
        if mod.native_hud and mod.native_hud.reserves_main() then return false end
        return true
    end

    function hud.step_snapshot()
        local v=hud.view
        v.visible=hud.visible()
        v.main_visible=v.visible
        if not v.visible then return v end
        local b=mod.boost.state
        local cost=mod.DEV.boost_cost or 100
        local dur=(b.duration and b.duration>0) and b.duration or (mod.DEV.boost_seconds or 25.0)
        mod.presentation.gauge(v,b,cost,dur)
        v.time_warning=v.active and v.time>0 and v.time<=TIME_WARN_FRACTION
        local depleted=clamp(1-v.time/TIME_WARN_FRACTION,0,1)
        local cycles=dur*TIME_WARN_FRACTION*(0.65*depleted+0.5*depleted^3)
        v.time_warning_glow=v.time_warning and (0.5-0.5*math.cos(2*math.pi*(cycles%1))) or 0
        v.available=mod.boost.can_activate and mod.boost.can_activate() or false
        v.core_lit=v.active or v.ending or v.available
        v.serial=b.serial or 0
        v.paused=mod.boost.paused or false
        v.key=mod.hotkey and mod.hotkey.name(mod.hotkey.get("boost_key",mod.active_plugin.id),mod.hotkey.defaults.boost_key) or "G"
        return v
    end

    local function update_motion(v,now)
        local continuous=m.live and v.visible and m.serial~=nil and v.serial>=m.serial
        local dt=continuous and not v.paused and math.min(0.1,math.max(0,now-(m.last_wall or now))) or 0
        m.last_wall=now
        if not continuous then clear_motion() end
        m.clock=(m.clock+dt)%120
        m.ignite=math.max(0,m.ignite-dt);m.refill=math.max(0,m.refill-dt)
        m.cooldown=math.max(0,m.cooldown-dt);m.expiry=math.max(0,m.expiry-dt)
        m.arrival=math.max(0,m.arrival-dt);m.fill=math.max(0,m.fill-dt);m.reject=math.max(0,m.reject-dt)
        for i=1,3 do m.pip_burst[i]=math.max(0,m.pip_burst[i]-dt) end

        local prior_reserve=hud.shown_reserve or v.reserve
        if not continuous or v.reserve<prior_reserve then hud.shown_reserve=v.reserve
        else hud.shown_reserve=math.min(v.reserve,prior_reserve+dt*6) end

        local activated=continuous and not v.paused and v.active and v.serial>m.serial
        if continuous and not v.paused then
            if activated then
                local from=m.active and (hud.shown_time or m.time or 0) or 0
                clear_motion();m.ignite=0.45;m.fill=FILL_SECONDS
                m.fill_from=clamp(from,0,1)
            elseif v.active and m.active and v.time>(m.time or 0)+0.035 then
                m.refill=0.3
            elseif not v.active and not v.ending and (m.active or m.ending) then
                m.cooldown=0.35;m.ignite=0;m.refill=0
            end
            if v.core_lit and not m.core_lit then m.arrival=0.45 end
            for i=1,3 do
                if prior_reserve<i and hud.shown_reserve>=i then m.pip_burst[i]=0.4 end
            end
        end

        if not continuous or not v.active then hud.shown_time=v.time;m.fill=0
        elseif m.fill>0 then
            local progress=1-m.fill/FILL_SECONDS
            hud.shown_time=math.min(v.time,m.fill_from+(1-m.fill_from)*(1-(1-progress)^2))
        elseif v.time<(hud.shown_time or 0) then hud.shown_time=v.time
        else hud.shown_time=math.min(v.time,(hud.shown_time or v.time)+dt*8) end

        if not v.active then m.ignite=0;m.refill=0 end
        if not v.core_lit then m.arrival=0 end
        m.core_lit=v.core_lit
        m.arrival_frame=math.min(18,1+math.floor((1-m.arrival/0.45)*18))
        m.serial=v.serial;m.time=v.time;m.active=v.active;m.ending=v.ending;m.live=v.visible
        m.expiry_frame=math.min(18,1+math.floor((1-m.expiry/EXPIRY_SECONDS)*18))
        m.reject_frame=math.min(12,1+math.floor((1-m.reject/REJECT_SECONDS)*12))
        m.fire_frame=math.floor(m.clock/1.5*24)%24+1
        m.core_frame=math.floor(m.clock/2.4*24)%24+1
        m.pip_frame=math.floor(m.clock/3*24)%24+1
        m.fire_tiles=math.floor(math.min(hud.shown_time,v.time)*art.slices+1e-8)
    end

    local function fail_d2d(err)
        hud.live=false;hud.initialized=false
        hud.loading=nil;hud.ready=false;hud.d2d_ok=false;hud.error=tostring(err)
        hud.bank={};hud.fonts={}
        mod.stats.hud.ready=false;mod.stats.hud.renderer="hidden";mod.stats.hud.state="failed";mod.stats.hud.error=hud.error
    end

    local function init_impl()
        hud.ready=false;hud.d2d_ok=false;hud.bank={};hud.fonts={}
        local st=mod.stats.hud
        st.ready=false;st.renderer="hidden";st.state="loading";st.images_loaded=0;st.fonts_loaded=0;st.resources=0
        local files={}
        local function load(n) files[#files+1]=n end
        for _,name in ipairs({"frame","core_cool","core_warm","core_dark","mouse_left","mouse_right"}) do load(name) end
        for i=1,64 do load(names.pip[i]) end
        for i=1,96 do load(names.flame[i]) end
        for i=1,12 do load(names.time_warning[i]) end
        for _,tiles in ipairs(fx.fire) do for _,name in ipairs(tiles) do load(name) end end
        for _,name in ipairs(fx.reject) do load(name) end
        for _,name in ipairs(fx.expiry) do load(name) end
        for _,kind in ipairs({"arrive_warm","arrive_cool"}) do for _,name in ipairs(fx[kind]) do load(name) end end
        for _,kind in ipairs({"core_warm","core_cool","pip_warm","pip_cool","ignite","ready","cooldown"}) do
            for _,name in ipairs(fx[kind]) do load(name) end
        end
        hud.loading={files=files,bank={},fonts={}}
        hud.initialized=true
    end

    local function load_step()
        local job=hud.loading
        if not job or not hud.visible() then return end
        local st=mod.stats.hud
        local start=os.clock()
        for _=1,16 do
            if st.images_loaded<#job.files then
                local name=job.files[st.images_loaded+1]
                local asset=assert(d2d.Image.new(PREFIX..name..".png"),"Missing HUD image: "..name)
                if asset.size then
                    local w,h=asset:size();assert(w and h and w>0 and h>0,"Invalid HUD image: "..name)
                end
                job.bank[name]=asset
                st.images_loaded=st.images_loaded+1
                hud.images_loaded=st.images_loaded
            elseif st.fonts_loaded<55 then
                local i=st.fonts_loaded+6
                local size=math.max(1,math.floor(21*i*0.05))
                job.fonts[i]=assert(d2d.Font.new("Segoe UI",size),"Missing HUD font: "..i)
                st.fonts_loaded=st.fonts_loaded+1
            else
                break
            end
            if not mod.alive or os.clock()-start>=0.002 then break end
        end
        if not mod.alive or st.fonts_loaded<55 then return end
        reset_motion()
        hud.bank=job.bank;hud.fonts=job.fonts;hud.loading=nil
        hud.ready=true;hud.d2d_ok=true;hud.error=nil
        st.ready=true;st.renderer="d2d";st.state="ready";st.error=nil;st.resources=st.images_loaded
    end

    local function image(name,x,y,w,h)
        d2d.image(assert(hud.bank[name],"Uncached HUD image: "..name),x,y,w,h)
        hud.calls=hud.calls+1
    end

    local function font_for(s)
        local idx=math.floor(clamp(s/0.05+0.5,6,60))
        return hud.fonts[idx] or hud.fonts[14]
    end

    local function layout(w,h)
        local sc=clamp(mod.cfg.hud_scale or 0.75,0.3,4.0)
        local hx=clamp(mod.cfg.hud_x or 0.5,0.0,1.0)
        local hy=clamp(mod.cfg.hud_y or 0.84,0.0,1.0)
        local s=math.min(sc*0.8*h/1080,(w-16)/404,(h-16)/158)
        return {s=s,x=clamp(w*hx-202*s,8,w-404*s-8),y=clamp(h*hy,8,h-158*s-8)}
    end

    local function paint_d2d()
        if not mod.alive then return end
        if not hud.visible() then
            hide_motion()
            return
        end
        if not hud.ready then
            if hud.loading then load_step() end
            return
        end
        local v=hud.step_snapshot()
        local now=os.clock()
        update_motion(v,now)
        local w,h=d2d.surface_size()
        if type(w)~="number" or type(h)~="number" or w<32 or h<32 then return end
        local p=layout(w,h)
        local x,y,s=p.x,p.y,p.s

        if v.time_warning and v.time_warning_glow>0.015 then
            image(names.time_warning[step_idx(v.time_warning_glow,12)],x,y,224*s,156*s)
        end
        if v.active and hud.shown_time>0 then
            image(names.flame[step_idx(hud.shown_time,96)],x,y,224*s,156*s)
        end
        if v.active then
            for i=1,m.fire_tiles do
                local t=art.tiles[i]
                image(fx.fire[i][m.fire_frame],x+t.x*s,y+t.y*s,t.w*s,t.h*s)
            end
        end
        if v.core_lit and m.arrival>0 then
            image("core_dark",x+66*s,y+74*s,92*s,62*s)
            image((v.active or v.ending) and fx.arrive_warm[m.arrival_frame] or fx.arrive_cool[m.arrival_frame],x+66*s,y+74*s,92*s,62*s)
        elseif v.core_lit then
            image((v.active or v.ending) and "core_warm" or "core_cool",x+66*s,y+74*s,92*s,62*s)
            if m.cooldown>0 then
                image(fx.cooldown[event_frame(m.cooldown,0.35)],x+66*s,y+74*s,92*s,62*s)
            else
                image((v.active or v.ending) and fx.core_warm[m.core_frame] or fx.core_cool[m.core_frame],x+66*s,y+74*s,92*s,62*s)
            end
            if m.ignite>0 or m.refill>0 then
                local f=m.ignite>0 and event_frame(m.ignite,0.45) or math.min(8,4+math.floor((1-m.refill/0.3)*5))
                image(fx.ignite[f],x+66*s,y+74*s,92*s,62*s)
            end
        else
            image("core_dark",x+66*s,y+74*s,92*s,62*s)
        end
        image("frame",x,y,404*s,158*s)
        for i=0,2 do
            local f=clamp(hud.shown_reserve-i,0,1)
            if f>0 then image(names.pip[step_idx(f,64)],x+(192+i*62)*s,y+12*s,66*s,76*s) end
            if f>=1 then
                local frame=(m.pip_frame-1+i*6)%art.frames+1
                image((v.active or v.ending) and fx.pip_warm[frame] or fx.pip_cool[frame],x+(192+i*62)*s,y+12*s,66*s,76*s)
                if m.pip_burst[i+1]>0 then
                    image(fx.ready[event_frame(m.pip_burst[i+1],0.4)],x+(192+i*62)*s,y+12*s,66*s,76*s)
                end
            end
        end

        local font=font_for(s)
        if font then
            if v.available and d2d.fill_rounded_rect and d2d.rounded_rect and d2d.text then
                local start=211
                d2d.fill_rounded_rect(x+start*s,y+105*s,34*s,30*s,4*s,4*s,0xAE101820)
                d2d.rounded_rect(x+start*s,y+105*s,34*s,30*s,4*s,4*s,1.2*s,0xFFE0C99E)
                d2d.text(font,v.key or "G",x+(start+10)*s,y+110*s,0xFFEBDDBF)
                d2d.text(font,"+",x+250*s,y+103*s,0xFFEBDDBF)
                d2d.text(font,"+",x+318*s,y+103*s,0xFFEBDDBF)
                image("mouse_left",x+273*s,y+101*s,32*s,42*s)
                image("mouse_right",x+342*s,y+101*s,32*s,42*s)
            end
            if mod.cfg.ui_show_hint~=false and mod.hotkey and d2d.text then
                local uName=mod.hotkey.name(mod.hotkey.get("ui_toggle_key"),mod.hotkey.defaults.ui_toggle_key)
                d2d.text(font,"["..uName.."] UI",x+412*s,y+12*s,0xFFB0BEC5)
            end
            if mod.active_plugin and mod.active_plugin.draw_hud_badge and d2d.text then
                pcall(mod.active_plugin.draw_hud_badge,mod,font,x+412*s,y+36*s,s)
            end
        end
        mod.stats.hud.calls=hud.calls
    end

    function hud.install()
        if hud.registered then return true end
        if d2d and d2d.register and d2d.Image and d2d.Image.new and d2d.Font and d2d.Font.new then
            hud.registered=true;hud.api=d2d
            local guard=mod.d2d_guard
            local ok,err=pcall(d2d.register,function()
                hud.live=false;hud.initialized=false;hud.warm=false
                if guard and guard.run then guard.run(hud,init_impl,fail_d2d)
                else local g,e=pcall(init_impl); if not g then fail_d2d(e) end end
            end,function()
                if not hud.initialized or not mod.alive or hud.api~=d2d then return end
                local valid,w,h=pcall(d2d.surface_size)
                if not valid or type(w)~="number" or type(h)~="number" or not(w>0 and h>0) then
                    hud.warm=false;hud.live=false;return
                end
                if not hud.warm then hud.warm=true;return end
                hud.live=true
                if guard and guard.run then guard.run(hud,paint_d2d,fail_d2d)
                else local g,e=pcall(paint_d2d); if not g then fail_d2d(e) end end
            end)
            if not ok then fail_d2d(err) end
        else
            hud.error="D2D unavailable"
            mod.stats.hud.state="missing_api"
        end
        return true
    end

    function hud.draw_fallback()
        if not hud.registered and d2d and d2d.register then hud.install() end
    end

    function hud.reset_position()
        mod.cfg.hud_x=0.5;mod.cfg.hud_y=0.84;mod.cfg.hud_scale=0.75
    end
end
end)()
initialize(mod)
end
