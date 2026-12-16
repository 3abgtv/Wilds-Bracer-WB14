-- MODULE ui/hud
-- D2D is a readiness signal only. GUI025000 owns every Boost gauge.
do
    local hud={registered=false,live=false}
    mod.hud=hud
    local stats={renderer="GUI025000",state="waiting_d2d"}
    mod.stats.hud=stats
    function hud.surface_ready()
        return mod.alive and hud.live and hud.api==d2d
    end
    function hud.visible() return false end -- compatibility: no overlay
    function hud.install()
        if hud.registered and hud.api==d2d then return true end
        hud.live=false
        local api=d2d
        if not api or not api.register or not api.surface_size then return true end
        local warm,initialized=false,false
        hud.api=api
        local ok,err=pcall(api.register,function()
            if hud.api~=api then return end
            initialized=true;warm=false;hud.live=false;stats.state="warming"
        end,function()
            if not initialized or not mod.alive or hud.api~=api or api~=d2d then return end
            local valid,w,h=pcall(api.surface_size)
            if not valid or not mod.valid(w) or not mod.valid(h) or w<=0 or h<=0 then
                warm=false;hud.live=false;stats.state="waiting_surface";return
            end
            hud.live=warm;warm=true
            if hud.live then stats.state="ready" end
        end)
        hud.registered=ok
        if not ok then stats.error=tostring(err);hud.retry=os.clock()+2 end
        return true
    end
    function hud.poll()
        if (not hud.registered or hud.api~=d2d) and os.clock()>=(hud.retry or 0) then hud.install() end
    end
    function hud.reset_position()
        mod.cfg.hud_x=.5;mod.cfg.hud_y=.875;mod.cfg.hud_scale=.85
    end
end
