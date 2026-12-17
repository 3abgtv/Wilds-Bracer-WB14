-- Read-only session diagnostics. Never hold a hit object or write telemetry.
do
    local d={enabled=false}
    mod.diag=d
    function d.reset()
        d.fields=nil;d.values=nil;d.held="-"
        d.hits=0;d.attack=nil;d.owner=nil;d.input="-";d.next_sample=0
        d.bank=nil;d.motion=nil;d.frame=nil;d.action=nil;d.last_edge=0
    end
    d.reset()
    function d.hit(hit)
        local atk=hit:get_field("<AttackData>k__BackingField")
        local mv=atk and atk:get_field("_Attack")
        d.attack=mod.valid(mv) and mv or nil
        d.hits=d.hits+1
        -- Only read members advertised by this runtime. Do not guess damage fields.
        if d.fields then
            local data=hit:get_field("<DamageData>k__BackingField")
            local values={}
            if data and mod.typename(data)=="app.cDamageParamEm" then
                for _,name in ipairs(d.fields) do
                    local ok,v=pcall(data.get_field,data,name)
                    if ok and mod.valid(v) then values[#values+1]=name.." = "..tostring(v) end
                end
            end
            d.values=values
        end
    end
    function d.sample(now)
        local p=mod.active_plugin
        if d.owner~=p then d.reset();d.owner=p end
        if not p or not mod.cache.hunter then return end
        local keys=""
        for k,on in pairs(mod.input.edge) do if on then keys=keys.." "..k end end
        if keys~="" then d.input=keys;d.last_edge=now end
        if now<d.next_sample then return end
        d.next_sample=now+.05
        local held=""
        for k,on in pairs(mod.input.down) do if on then held=held.." "..k end end
        d.held=held~="" and held or "-"
        local _,cat,id,action=mod.current_action()
        d.action=string.format("%s [%s/%s]",action or "-",tostring(cat),tostring(id))
        local layer=mod.cache.layer
        d.bank=layer and layer:call("get_MotionBankID")
        d.motion=layer and layer:call("get_MotionID")
        d.frame=layer and layer:call("get_Frame")
        if now-d.last_edge>1.5 then d.input="-" end
    end
    function d.draw_controls()
        local label=mod.cfg.language=="en" and "Developer monitor" or "开发者实时面板"
        local changed,value=imgui.checkbox(label.."###WB14_Diagnostics",d.enabled)
        if changed then d.reset();d.enabled=value end
        if d.enabled and imgui.button("Probe damage fields###WB14_Probe") then
            d.fields={};d.values=nil
            pcall(function()
                local td=sdk.find_type_definition("app.cDamageParamEm")
                for _,field in ipairs(td:get_fields()) do
                    local name=field:get_name()
                    if not field:is_static() and name:lower():find("damage",1,true) then
                        d.fields[#d.fields+1]=name
                        if #d.fields>=10 then break end
                    end
                end
            end)
        end
    end
    local function details()
        local b=mod.boost.current() or {}
        local perf=mod.stats.perf or {}
        imgui.text((d.owner and d.owner.id or "-").." | "..(d.action or "-"))
        imgui.text(string.format("Bank %s  Motion %s  Frame %.1f",tostring(d.bank),tostring(d.motion),d.frame or 0))
        imgui.text("Held "..d.held)
        imgui.text("Input edge "..d.input)
        if d.fields then
            imgui.text("Raw damage fields / unverified")
            if not d.values or #d.values==0 then imgui.text("No numeric damage samples") end
            for _,line in ipairs(d.values or {}) do imgui.text(line) end
        end
        if b.phase then
            imgui.text(string.format("Boost %s  %.1f / %.0f   %.2f s",b.phase,b.reserve or 0,(mod.boost.profile and mod.boost.profile() or mod.DEV).boost_capacity,b.remaining or 0))
        end
        imgui.text(string.format("Post hits %d  Attack MV %s (not final damage)",d.hits,tostring(d.attack or "-")))
        imgui.text(string.format("Lua tick %.3f ms  max %.3f ms",perf.last_ms or 0,perf.max_ms or 0))
    end
    function d.overlay()
        if not imgui or not imgui.begin_window or not imgui.end_window then return end
        local open=imgui.begin_window("WB14 SDK "..mod.SDK_VERSION.."###WB14_Monitor",true,0)
        local ok=pcall(details)
        imgui.end_window()
        if open==false or not ok then d.enabled=false;d.reset() end
    end
end
