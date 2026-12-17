-- The native catalog draws the gauge. D2D draws only its stock/time label
-- and the weapon's own overlays. No bitmap resource loading or second bar.
do
    local h={images_loaded=0}
    mod.hud=h
    mod.stats.hud={renderer="GUI025000",images_loaded=0}
    function h.visible() return false end
    function h.surface_ready()
        return h.live==true and h.api==d2d and not h.d2d_failed
    end
    function h.reset_position()
        mod.cfg.hud_x=.5;mod.cfg.hud_y=.875;mod.cfg.hud_scale=.85
    end
    local function init()
        h.catalog_font=nil;h.catalog_size=nil;h.live=false;h.initialized=true
        h.d2d_failed=nil;mod.stats.hud.number_error=nil
    end
    local function failed(err)
        h.live=false;mod.stats.hud.number_error=tostring(err)
        mod.status_dirty=true
    end
    local function paint()
        local w,height=d2d.surface_size()
        h.live=mod.valid(w) and mod.valid(height) and w>64 and height>64
        if h.live then mod.draw_catalog_numbers(h) end
    end
    function h.install()
        if h.registered and h.api==d2d then return true end
        if not (d2d and d2d.register and d2d.surface_size and d2d.text and d2d.Font and d2d.Font.new) then
            mod.stats.hud.numbers="unavailable"
            return true
        end
        local api=d2d
        h.api=api;h.registered=true;h.live=false;h.initialized=false
        local ok,err=pcall(api.register,function()
            if h.api==api then init() end
        end,function()
            if mod.alive and h.api==api and api==d2d and h.initialized then
                mod.d2d_guard.run(h,paint,failed)
            end
        end)
        if not ok then failed(err) end
        mod.stats.hud.numbers=ok and "registered" or "failed"
        return true
    end
    function h.draw_fallback()
        if d2d and d2d.register and (not h.registered or h.api~=d2d) then h.install() end
    end
end
