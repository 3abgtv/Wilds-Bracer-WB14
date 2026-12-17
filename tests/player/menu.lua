local current=mod.cache.wp_type
local seen,missing={},{}
local function inspect(label)
    local key=label:match("###([%w_]+)")
    if not key then return end
    if key=="Wp10Preview" or key=="Wp10Slot" or key=="Wp10KCombo" or key=="Wp10Spiral"
        or key=="WB14_ST_Fill" or key=="WB14_ST_Toggle" or key=="WB14_Camera" or key=="WB14_DoubleCost" then
        missing[#missing+1]=key
    end
    seen[key]=(seen[key] or 0)+1
end
local function checkbox(label,v)
    inspect(label)
    return false,v
end
imgui.button=function(label)inspect(label);return false end
imgui.checkbox=checkbox;imgui.combo=checkbox;imgui.slider_float=checkbox
local before=actionCtrlRequests
if current==10 then mod.weapons[10].bracer_animation=true;tick(2,.02) end
mod.ui.open()
for _,lang in ipairs({"zh","en"}) do
    mod.cfg.language=lang
    for tab=1,5 do
        seen={}
        mod.ui.tab=tab
        mod.draw_standalone_ui()
        assert(mod.stats.errors==0,mod.stats.error)
        if tab==2 then assert(seen.WB14_DodgeScope==1 and not seen.WB14_DodgeMs) end
        if tab==4 then
            assert(seen.WB14_ST_HudShow==1 and not seen.WB14_ST_NativeHud)
            assert(seen.WB14_ST_GauntletModel==1 and not seen.WB14_ST_UIHint)
            if current==10 then assert(seen.WB14_ArmSource_wp10==1) end
            if current==3 then assert(not seen.WB14_ArmSource_wp03) end
        end
    end
end
assert(not missing[1],table.concat(missing,","))
mod.ui.close()
assert(not mod.ui.window_open and before==actionCtrlRequests and not b.is_active())
