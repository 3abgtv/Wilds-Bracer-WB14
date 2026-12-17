-- MODULE core/command_result
do
local initialize=(function()
-- Native BTable command & cancel hook router supporting both L0 shared handlers and active L2 weapon plugins.
return function(mod)
    local cr={installed=false,calls=0,overrides=0,handlers={}}
    mod.command_result=cr
    mod.stats.command_result=cr

    local cancelHooked=false
    -- One generation per local action. A switch away and back can reuse both
    -- the same plugin table and the same managed character.
    local generation=0
    function cr.invalidate()
        generation=generation+1
    end
    function cr.scope() return generation end
    function cr.current(scope,plugin,hunter)
        return mod.alive and mod.cfg.enabled and scope==generation
            and plugin==mod.active_plugin and mod.input_weapon_is_current(hunter)
    end

    function cr.add_handler(label,prepare,apply,interested)
        cr.handlers[#cr.handlers+1]={
            label=label,
            prepare=prepare,
            apply=apply,
            interested=interested,
        }
    end

    local function matches(interested,cmd)
        if interested==nil then return true end
        local t=type(interested)
        if t=="table" then return interested[cmd]==true end
        if t=="function" then return interested(cmd)==true end
        return false
    end

    function cr.install()
        if cr.installed then return true end
        local ok1,m1=pcall(mod.bind_method,"app.PlayerUtil","checkCommandResult(app.cPlayerBTableCommandWork, app.HunterDef.BTABLE_COMMAND_OPTION, app.PlayerCommand.TYPE)")
        if not ok1 then m1=nil end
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
                local hasL0=(#cr.handlers>0)
                if not hasL0 and not (plugin and plugin.on_command_prepare) then return end

                -- Most commands never participate in a chord. In particular
                -- the default 1.15 path should not acquire any command work.
                local cmd=sdk.to_int64(args[4])
                if mod.bracer_profiles and not (plugin and plugin.on_command_prepare)
                    and #cr.handlers==1 and cr.handlers[1].label=="dodge_delay" then
                    if not mod.dodge_delay.state or not mod.dodge_delay.interested[cmd] then return end
                end
                local work=sdk.to_managed_object(args[2])
                if not work or (mod.live and not mod.live(work)) then return end
                local okCh,hunter=pcall(function() return work:call("get_Character") end)
                if not (okCh and mod.input_weapon_is_current(hunter)) then return end

                local opt=sdk.to_int64(args[3])

                local scope=generation
                local l0={}
                for _,h in ipairs(cr.handlers) do
                    if matches(h.interested,cmd) and h.prepare then
                        local okP,ticket=pcall(h.prepare,mod,work,hunter,cmd,opt)
                        if okP and ticket~=nil then
                            l0[#l0+1]={handler=h,ticket=ticket}
                        elseif not okP then
                            mod.fail("cmd_l0["..tostring(h.label).."]",ticket)
                        end
                    end
                end

                local pluginTicket=nil
                if plugin and plugin.on_command_prepare and matches(plugin.interested_commands,cmd) then
                    local okP,ticket=pcall(plugin.on_command_prepare,mod,work,hunter,cmd,opt)
                    if okP and ticket~=nil then
                        pluginTicket=ticket
                    elseif not okP then
                        mod.fail("cmd_prepare",ticket)
                    end
                end

                if #l0>0 or pluginTicket~=nil then
                    cr.calls=cr.calls+1
                    st.wb14_cmd={
                        scope=scope,l0=l0,
                        plugin=plugin,
                        plugin_ticket=pluginTicket,
                        hunter=hunter,
                        cmd=cmd,
                        opt=opt,
                    }
                end
            end,function(ret)
                local st=thread.get_hook_storage()
                local call=st.wb14_cmd
                st.wb14_cmd=nil
                if not call or not cr.current(call.scope,call.plugin,call.hunter) then return ret end

                local orig=mod.hook_bool(ret)
                local val=orig

                for _,entry in ipairs(call.l0 or {}) do
                    if entry.handler and entry.handler.apply then
                        local okA,newVal=pcall(entry.handler.apply,entry.ticket,call.cmd,call.opt,val)
                        if not cr.current(call.scope,call.plugin,call.hunter) then return ret end
                        if okA and type(newVal)=="boolean" then
                            val=newVal
                        elseif not okA then
                            mod.fail("cmd_l0_apply["..tostring(entry.handler.label).."]",newVal)
                        end
                    end
                end

                local plugin=call.plugin
                if plugin and plugin==mod.active_plugin and call.plugin_ticket~=nil and plugin.on_command_apply then
                    local okA,newVal=pcall(plugin.on_command_apply,mod,call.plugin_ticket,call.cmd,call.opt,val)
                    if okA and type(newVal)=="boolean" then
                        val=newVal
                    elseif not okA then
                        mod.fail("cmd_apply",newVal)
                    end
                end

                if val~=orig and cr.current(call.scope,call.plugin,call.hunter) then
                    cr.overrides=cr.overrides+1
                    return val and sdk.to_ptr(1) or sdk.to_ptr(0)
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
                    if not ctrl or (mod.live and not mod.live(ctrl)) then return end
                    local cancelIdx=sdk.to_int64(args[3])
                    local scope,hunter=generation,mod.cache.hunter
                    if not hunter or not cr.current(scope,plugin,hunter) then return end
                    local okP,ticket=pcall(plugin.on_cancel_check,mod,ctrl,cancelIdx)
                    if okP and type(ticket)=="boolean" then
                        st.wb14_cancel={scope=scope,hunter=hunter,plugin=plugin,value=ticket}
                    end
                end,function(ret)
                    local st=thread.get_hook_storage()
                    local t=st.wb14_cancel
                    st.wb14_cancel=nil
                    if t and cr.current(t.scope,t.plugin,t.hunter) then
                        cr.overrides=cr.overrides+1
                        return t.value and sdk.to_ptr(1) or sdk.to_ptr(0)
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
