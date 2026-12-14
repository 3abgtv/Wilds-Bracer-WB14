-- MODULE ui/hud
do
local initialize=(function()
-- Shared Boost Bracer D2D HUD (75 WB14 sprites) with automatic draw/text fallback when D2D is absent.
return function(mod)
    local hud={ready=false,d2d_ok=false,error="pending",images_loaded=0,calls=0}
    mod.hud=hud
    mod.stats.hud=hud

    local stocks,timers,pulse,cap,font={},{},{},nil,nil

    local function idx32(v)
        return math.max(0,math.min(32,math.floor(32*v)))
    end

    local function init_d2d()
        hud.ready=false;hud.images_loaded=0
        for j=0,32 do
            stocks[j]=assert(d2d.Image.new("WB14/stock"..j..".png"))
            timers[j]=assert(d2d.Image.new("WB14/time"..j..".png"))
            hud.images_loaded=hud.images_loaded+2
        end
        for j=0,7 do
            pulse[j]=assert(d2d.Image.new("WB14/pulse"..j..".png"))
            hud.images_loaded=hud.images_loaded+1
        end
        cap=assert(d2d.Image.new("WB14/cap.png"))
        hud.images_loaded=hud.images_loaded+1
        if d2d.Font then font=d2d.Font.new("Tahoma",14) end
        hud.ready=true;hud.d2d_ok=true;hud.error=nil
    end

    local function paint_d2d()
        if not (mod.alive and mod.cfg.enabled and mod.cfg.boost_hud~=false and mod.active_plugin) then return end
        local b=mod.boost.state
        local cost=mod.DEV.boost_cost or 100
        local maxBars=3
        local w,h=d2d.surface_size()
        local sc=math.min(w/1920,h/1080)*(mod.cfg.hud_scale or 1.0)
        local x=w/2+(mod.cfg.hud_x or 0)*sc
        local y=h-(64+(mod.cfg.hud_y or 0))*sc
        local timerIdx=idx32((b.duration>0) and (b.remaining/b.duration) or 0)
        if b.remaining>0 and timerIdx==0 then timerIdx=1 end
        local phase=math.floor(os.clock()*4)%4
        d2d.image(timers[timerIdx],x-88*sc,y-58*sc,176*sc,104*sc)
        d2d.image(cap,x+(70+30*(maxBars-1))*sc,y-18*sc,52*sc,24*sc)
        for j=0,maxBars-1 do
            local fill=idx32(b.reserve/cost-j)
            local img=fill==32 and pulse[(phase+j)%4+(timerIdx>0 and 4 or 0)] or stocks[fill]
            d2d.image(img,x+(70+30*j-22)*sc,y-50*sc,44*sc,56*sc)
            hud.calls=hud.calls+1
        end
        hud.calls=hud.calls+2
        if font then
            local wpLabel=mod.active_plugin.short_tag or ("Wp"..tostring(mod.active_plugin.wp_type))
            d2d.text(font,wpLabel,x-76*sc,y-22*sc,0xFFEADFC7)
            if mod.cfg.ui_show_hint~=false and mod.hotkey then
                local uName=mod.hotkey.name(mod.hotkey.get("ui_toggle_key"),mod.hotkey.defaults.ui_toggle_key)
                d2d.text(font,"["..uName.."] UI",x+138*sc,y-14*sc,0xFFB0BEC5)
            end
            if mod.active_plugin.draw_hud_badge then
                pcall(mod.active_plugin.draw_hud_badge,mod,font,x,y,sc)
            end
        end
    end

    function hud.install()
        if d2d and d2d.register then
            local ok,err=pcall(d2d.register,function()
                local good,e=pcall(init_d2d)
                if not good then hud.error=tostring(e);hud.ready=false end
            end,function()
                local good,e=pcall(paint_d2d)
                if not good then hud.ready=false;hud.error=tostring(e) end
            end)
            if not ok then hud.error=tostring(err) end
        else
            hud.error="D2D unavailable"
        end
        return true
    end

    function hud.draw_fallback()
        if not (mod.alive and mod.cfg.enabled and mod.cfg.boost_hud~=false and mod.active_plugin) then return end
        if hud.d2d_ok and hud.ready then return end
        if not (draw and draw.filled_rect and draw.text) then return end
        local b=mod.boost.state
        local tag=mod.active_plugin.short_tag or "WB14"
        draw.filled_rect(24,220,240,56,0xAA161618)
        draw.text(string.format("[%s] Reserve: %.0f/300",tag,b.reserve or 0),34,230,0xFFFFFFFF)
        local bName=mod.hotkey and mod.hotkey.name(mod.hotkey.get("boost_key",mod.active_plugin.id),mod.hotkey.defaults.boost_key) or "G"
        local uName=mod.hotkey and mod.hotkey.name(mod.hotkey.get("ui_toggle_key"),mod.hotkey.defaults.ui_toggle_key) or "F8"
        local statusTxt=b.phase=="active" and string.format("BOOST: %.1fs",b.remaining) or ("INACTIVE ("..bName..")")
        if mod.cfg.ui_show_hint~=false then statusTxt=statusTxt.." | ["..uName.."] UI" end
        draw.text(statusTxt,34,250,b.phase=="active" and 0xFF66FFAA or 0xFFCCCCCC)
    end

    function hud.reset_position()
        mod.cfg.hud_x=0;mod.cfg.hud_y=0;mod.cfg.hud_scale=1.0
    end
end
end)()
initialize(mod)
end
