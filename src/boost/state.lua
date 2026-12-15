-- MODULE boost/state
do
local initialize=(function()
-- Shared 14-weapon Boost Bracer resource state machine (reserve 0..300, 25s timer, skills, pauses, wound rewards).
return function(mod)
    local b={
        ready=false,paused=false,in_tent=false,hosted_view=nil,
        state={
            phase="inactive", -- "inactive" | "active"
            reserve=300,      -- 0..300 (3 stocks)
            remaining=0.0,
            duration=25.0,
            serial=0,
            reason="new session",
            action_hits=0,
            last_action=nil,
        },
    }
    mod.boost=b
    mod.stats.boost={activations=0,deactivations=0,refunds=0,hits=0,wound_rewards=0,counter_rewards=0}
    local st=mod.stats.boost
    local lastClock=nil

    local function max_reserve() return mod.DEV.boost_capacity or 300 end
    local function stock_cost() return mod.DEV.boost_cost or 100 end
    local function base_dur() return mod.DEV.boost_seconds or 25.0 end

    function b.skill_rates()
        local focusRate,prolongRate=1.0,1.0
        local h=mod.cache.hunter
        if h and mod.cfg.boost_focus~=false then
            local okS,hs=pcall(function() return h:call("get_HunterSkill") end)
            if okS and hs then
                local okLv,lv=pcall(function() return hs:call("getSkillLv",113) end) -- Focus (example safe lookup)
                if okLv and type(lv)=="number" and lv>0 then focusRate=1.0+0.05*math.min(3,lv) end
                if mod.cfg.boost_prolonger~=false then
                    local okP,plv=pcall(function() return hs:call("getSkillLv",115) end)
                    if okP and type(plv)=="number" and plv>0 then prolongRate=1.0+0.10*math.min(3,plv) end
                end
            end
        end
        return focusRate,prolongRate
    end

    local function hosted()
        local p=mod.active_plugin
        return p and p.hosted and p
    end
    function b.current()
        if hosted() then return b.hosted_view end
        return b.state
    end
    function b.is_active()
        if hosted() then
            local v=b.hosted_view
            return v~=nil and v.phase=="active" and v.remaining>0
        end
        return b.state.phase=="active" and b.state.remaining>0.0
    end

    function b.can_activate()
        local p=hosted()
        if p then return p.can_activate() end
        return mod.cfg.enabled and not b.is_active() and b.state.reserve>=stock_cost()
    end

    function b.activate(reason,refreshIfActive)
        local p=hosted();if p then return p.set_boost(true) end
        if not mod.cfg.enabled then return false,"disabled" end
        if b.is_active() and not refreshIfActive then return false,"already_active" end
        if b.state.reserve<stock_cost() then return false,"insufficient_reserve" end
        local _,prolongRate=b.skill_rates()
        b.state.reserve=math.max(0,b.state.reserve-stock_cost())
        b.state.duration=base_dur()*prolongRate
        b.state.remaining=b.state.duration
        b.state.phase="active"
        b.state.serial=b.state.serial+1
        b.state.reason=reason or "activated"
        st.activations=st.activations+1
        local plugin=mod.active_plugin
        if plugin and plugin.on_boost_start then pcall(plugin.on_boost_start,mod) end
        return true
    end

    function b.deactivate(refundProp,reason)
        local p=hosted();if p then return p.set_boost(false) end
        if not b.is_active() then return false end
        if refundProp and b.state.duration>0 then
            local frac=math.max(0.0,math.min(1.0,b.state.remaining/b.state.duration))
            local add=stock_cost()*frac
            b.state.reserve=math.min(max_reserve(),b.state.reserve+add)
            st.refunds=st.refunds+1
        end
        b.state.phase="inactive"
        b.state.remaining=0.0
        b.state.reason=reason or "ended"
        st.deactivations=st.deactivations+1
        local plugin=mod.active_plugin
        if plugin and plugin.on_boost_end then pcall(plugin.on_boost_end,mod,reason) end
        return true
    end

    function b.on_weapon_clear(reason)
        b.state.action_hits=0
        b.state.last_action=nil
        if b.is_active() then b.deactivate(false,reason or "weapon_clear") end
    end

    function b.add_reserve(points)
        local p=hosted();if p then return false end
        local focusRate=b.skill_rates()
        b.state.reserve=math.min(max_reserve(),b.state.reserve+(points or 0)*focusRate)
    end

    function b.record_hit(actionObj)
        local p=hosted();if p then return false end
        if not mod.cfg.enabled then return end
        if not mod.same(actionObj,b.state.last_action) then
            b.state.last_action=actionObj
            b.state.action_hits=0
        end
        local cap=mod.DEV.boost_hit_action_cap or 2
        if b.state.action_hits<cap then
            b.state.action_hits=b.state.action_hits+1
            mod.rules.reward(b.add_reserve,mod.DEV.boost_hit_points or 1)
            st.hits=st.hits+1
        end
    end

    function b.record_wound_break()
        local p=hosted();if p then return false end
        if not mod.cfg.enabled then return end
        st.wound_rewards=st.wound_rewards+1
        mod.rules.reward(b.add_reserve,stock_cost()*0.25)
    end

    function b.grant_counter(kind,points,extFrac)
        local p=hosted();if p then return false end
        if not mod.cfg.enabled then return false end
        local pts=tonumber(points) or 0
        if pts>0 then mod.rules.reward(b.add_reserve,pts) end
        st.counter_rewards=(st.counter_rewards or 0)+1
        b.state.last_counter_kind=kind
        return true
    end

    function b.step(now)
        local dt=lastClock and math.max(0.0,math.min(mod.DEV.passive_max_step_seconds or 0.25,now-lastClock)) or 0.0
        lastClock=now
        if hosted() then return end
        if not mod.cfg.enabled then return end
        local h=mod.cache and mod.cache.hunter
        if h then
            local okT,inTent=pcall(function() return h:call("get_IsInAllTent") end)
            if okT and type(inTent)=="boolean" then
                b.in_tent=inTent
            end
        end
        local plugin=mod.active_plugin
        local pauseActive=b.paused or b.in_tent
        if plugin and plugin.should_pause_boost then
            local okP,p=pcall(plugin.should_pause_boost,mod)
            if okP and p then pauseActive=true end
        end
        if b.is_active() then
            if not pauseActive then
                b.state.remaining=math.max(0.0,b.state.remaining-dt)
                if b.state.remaining<=0.0 then
                    local keep=(plugin and plugin.should_defer_boost_end and plugin.should_defer_boost_end(mod))
                    if keep then
                        b.state.remaining=0.01
                    else
                        b.deactivate(false,"expired")
                    end
                end
            end
        else
            if not b.in_tent then
                b.add_reserve((mod.DEV.boost_natural_per_second or 1.0)*dt)
            end
        end
    end

    function b.install()
        local htd=sdk.find_type_definition("app.HunterCharacter")
        if htd then
            local enterM=mod.try_bind_method("app.HunterCharacter","enterTent(app.mcHunterTentAction.TENT_TYPE)")
            if enterM then
                sdk.hook(enterM,function(args)
                    if mod.same(sdk.to_managed_object(args[2]),mod.cache.hunter) then b.in_tent=true end
                end,function(ret) return ret end)
            end
            local exitM=mod.try_bind_method("app.HunterCharacter","exitTent()") or mod.try_bind_method("app.HunterCharacter","exitTent")
            if exitM then
                sdk.hook(exitM,function(args)
                    if mod.same(sdk.to_managed_object(args[2]),mod.cache.hunter) then b.in_tent=false end
                end,function(ret) return ret end)
            end
        end
        b.ready=true
        return true
    end
end
end)()
initialize(mod)
end
