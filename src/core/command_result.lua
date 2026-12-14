-- MODULE core/command_result
do
local initialize=(function()
-- Native BTable command & cancel hook router. Short-circuits when no active plugin claims the weapon.
return function(mod)
    local cr={installed=false,calls=0,overrides=0}
    mod.command_result=cr
    mod.stats.command_result=cr

    local cancelHooked=false

    function cr.install()
        if cr.installed then return true end
        local ok1,m1=pcall(mod.bind_method,"app.PlayerUtil","checkCommandResult(app.cPlayerBTableCommandWork, app.HunterDef.BTABLE_COMMAND_OPTION, app.PlayerCommand.TYPE)")
        if not m1 then
            local td=sdk.find_type_definition("app.PlayerUtil")
            if td then
                for _,m in ipairs(td:get_methods()) do
                    if m:get_name()=="checkCommandResult" and m:get_num_params()==3 then m1=m;break end
                end
            end
        end
        if m1 then
            sdk.hook(m1,function(args)
                local st=thread.get_hook_storage()
                st.wb14_cmd=nil
                if not mod.alive or not mod.cfg.enabled then return end
                local plugin=mod.active_plugin
                if not plugin or not plugin.on_command_prepare then return end
                local work=sdk.to_managed_object(args[2])
                if not work then return end
                local okCh,hunter=pcall(function() return work:call("get_Character") end)
                if not (okCh and mod.input_weapon_is_current(hunter)) then return end
                local cmd=sdk.to_int64(args[4])
                local opt=sdk.to_int64(args[3])
                if plugin.interested_commands and not plugin.interested_commands[cmd] then return end
                cr.calls=cr.calls+1
                local okP,ticket=pcall(plugin.on_command_prepare,mod,work,hunter,cmd,opt)
                if okP and ticket then
                    st.wb14_cmd={plugin=plugin,hunter=hunter,cmd=cmd,opt=opt,ticket=ticket}
                elseif not okP then
                    mod.fail("cmd_prepare",ticket)
                end
            end,function(ret)
                local st=thread.get_hook_storage()
                local call=st.wb14_cmd
                st.wb14_cmd=nil
                if not call then return ret end
                local plugin=call.plugin
                if plugin~=mod.active_plugin or not plugin.on_command_apply then return ret end
                local cur=mod.hook_bool(ret)
                local okA,newVal=pcall(plugin.on_command_apply,mod,call.ticket,call.cmd,call.opt,cur)
                if okA and type(newVal)=="boolean" and newVal~=cur then
                    cr.overrides=cr.overrides+1
                    return newVal and sdk.to_ptr(1) or sdk.to_ptr(0)
                elseif not okA then
                    mod.fail("cmd_apply",newVal)
                end
                return ret
            end)
            cr.installed=true
        end

        if not cancelHooked then
            local m2=mod.try_bind_method("app.cPlayerCommandController","checkCancelMotion(System.Int32)")
            if m2 then
                sdk.hook(m2,function(args)
                    local st=thread.get_hook_storage()
                    st.wb14_cancel=nil
                    if not mod.alive or not mod.cfg.enabled then return end
                    local plugin=mod.active_plugin
                    if not plugin or not plugin.on_cancel_check then return end
                    local ctrl=sdk.to_managed_object(args[2])
                    if not ctrl then return end
                    local cancelIdx=sdk.to_int64(args[3])
                    local okP,ticket=pcall(plugin.on_cancel_check,mod,ctrl,cancelIdx)
                    if okP and ticket~=nil then
                        st.wb14_cancel=ticket
                    end
                end,function(ret)
                    local st=thread.get_hook_storage()
                    local t=st.wb14_cancel
                    st.wb14_cancel=nil
                    if type(t)=="boolean" then
                        cr.overrides=cr.overrides+1
                        return t and sdk.to_ptr(1) or sdk.to_ptr(0)
                    end
                    return ret
                end)
                cancelHooked=true
            end
        end
        return cr.installed
    end
end
end)()
initialize(mod)
end
