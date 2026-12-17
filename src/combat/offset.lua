-- MODULE combat/offset
do
local initialize=(function()
-- Shared Offset (parry/counter clash) engine polling active_plugin.is_offset_window(mod, action, frame).
return function(mod)
    local off={installed=false,triggers=0,blocked=0,last_clock=-1}
    mod.offset=off
    mod.stats.offset=off

    local PARRY_SUCCESS,PARRY_HIT=nil,nil

    function off.install()
        if off.installed then return true end
        pcall(function() PARRY_SUCCESS=mod.bind_enum("app.HunterDef.PARRY_STATE","SUCCESS") end)
        pcall(function() PARRY_HIT=mod.bind_enum("app.HunterDef.PARRY_STATE","HIT") end)

        local mNotify=mod.try_bind_method("app.HitController","notifyHitProc")
        if mNotify then
            sdk.hook(mNotify,function(args)
                if not mod.alive or not mod.cfg.enabled then return end
                local plugin=mod.active_plugin
                if not (plugin and plugin.is_offset_window and mod.cache.hunter and mod.cache.layer) then return end
                if mod.owns_glaive and (not mod.owns_glaive() or not mod.live(mod.cache.layer)) then return end
                local act,cat,idx,short=mod.current_action(mod.cache.hunter)
                local okF,f=pcall(function() return mod.cache.layer:call("get_Frame") end)
                if not okF or not mod.valid(f) then return end
                local frame=f
                local okW,active=pcall(plugin.is_offset_window,mod,act,cat,idx,short,frame)
                if not (okW and active) then return end
                local now=os.clock()
                if now-off.last_clock<0.25 then return end
                local hnd=mod.cache.handling
                if mod.owns_glaive and not mod.owns_glaive() then return end
                if hnd and PARRY_SUCCESS~=nil then
                    local okS=pcall(function() hnd:call("set_ParryState",PARRY_SUCCESS) end)
                    if okS then
                        off.triggers=off.triggers+1
                        off.last_clock=now
                        if plugin.on_offset_success then pcall(plugin.on_offset_success,mod,act,frame) end
                    end
                end
            end,function(ret) return ret end)
        end

        off.installed=true
        return true
    end
end
end)()
initialize(mod)
end
