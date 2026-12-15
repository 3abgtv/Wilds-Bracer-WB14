-- MODULE combat/damage
do
local initialize=(function()
-- Shared safe attack parameter cloning & Boost modifier pipeline (never mutates original cAttackParamPl).
return function(mod)
    local d={installed=false,copies={},pending={},hits=0,modified=0}
    mod.damage=d
    mod.stats.damage=d

    local function shallow_clone_attack(src)
        if not src then return nil end
        local okI,copy=pcall(function() return sdk.create_instance("app.cAttackParamPl") end)
        if not (okI and copy) then return nil end
        pcall(function() copy:call(".ctor") end)
        local td=sdk.find_type_definition("app.cAttackParamPl")
        if td then
            local okF,fs=pcall(function() return td:get_fields() end)
            if okF and fs then
                for _,f in ipairs(fs) do
                    local fn=f:get_name()
                    pcall(function() copy:set_field(fn,src:get_field(fn)) end)
                end
            end
        end
        return copy:add_ref()
    end

    function d.restore_if_cloned(hit,atk)
        local prev=atk and d.copies[mod.address(atk)]
        if prev and mod.same(prev.copy,atk) then
            pcall(function() hit:set_field("<AttackData>k__BackingField",prev.source) end)
            pcall(function()
                if mod.same(hit:get_field("<DamageAttackData>k__BackingField"),atk) then
                    hit:set_field("<DamageAttackData>k__BackingField",prev.source)
                end
            end)
            return prev.source
        end
        return atk
    end

    function d.install()
        if d.installed then return true end
        local mMake=mod.try_bind_method("app.HunterCharacter","makeActualAttackParam(app.HitInfo, System.Boolean)")
        if mMake then
            sdk.hook(mMake,function(args)
                local st=thread.get_hook_storage()
                st.wb14_dmg=nil
                if not mod.alive or not mod.cfg.enabled then return end
                local h=sdk.to_managed_object(args[2])
                local hit=sdk.to_managed_object(args[3])
                if not (h and hit and mod.same(h,mod.cache.hunter)) then return end
                local okA,atk=pcall(function() return hit:get_field("<AttackData>k__BackingField") end)
                if not (okA and atk) then return end
                atk=d.restore_if_cloned(hit,atk)
                local plugin=mod.active_plugin
                if not plugin or plugin.hosted then return end
                local boosted=mod.boost and mod.boost.is_active()
                local pmod=nil
                if plugin and plugin.get_damage_mod then
                    local okP,res=pcall(plugin.get_damage_mod,mod,hit,atk,boosted)
                    if okP then pmod=res end
                end
                if not (boosted or pmod) then return end
                local mvScale=(pmod and pmod.mv_scale or 1.0)*(boosted and (pmod and pmod.skip_base_boost and 1.0 or (mod.DEV.boost_damage_multiplier or 1.05)) or 1.0)
                if math.abs(mvScale-1.0)<0.001 and not (pmod and pmod.stun_scale) and not boosted then return end
                local copy=shallow_clone_attack(atk)
                if not copy then return end
                local okM,baseAtk=pcall(function() return atk:get_field("_Attack") end)
                if okM and mod.valid(baseAtk) then
                    pcall(function() copy:set_field("_Attack",math.floor(mod.rules.physical(baseAtk,mvScale)+0.5)) end)
                end
                if boosted then
                    for _,fld in ipairs({{"_PartsRate",mod.DEV.boost_parts_rate or 1.2},{"_TearRate",mod.DEV.boost_wound_rate or 1.2},{"_Stun",mod.DEV.boost_stun_rate or 1.2}}) do
                        local okF,fv=pcall(function() return atk:get_field(fld[1]) end)
                        if okF and mod.valid(fv) then pcall(function() copy:set_field(fld[1],fv*fld[2]) end) end
                    end
                end
                d.copies[mod.address(copy)]={copy=copy,source=atk,hunter=h}
                pcall(function() hit:set_field("<AttackData>k__BackingField",copy) end)
                d.modified=d.modified+1
                st.wb14_dmg={hit=hit,copy=copy,source=atk}
            end,function(ret)
                local st=thread.get_hook_storage()
                st.wb14_dmg=nil
                return ret
            end)
        end

        local mPost=mod.try_bind_method("app.HunterCharacter","evHit_AttackPostProcess(app.HitInfo)")
        if mPost then
            sdk.hook(mPost,function(args)
                if not mod.alive or not mod.cfg.enabled then return end
                local h=sdk.to_managed_object(args[2])
                local hit=sdk.to_managed_object(args[3])
                if not (h and hit and mod.same(h,mod.cache.hunter)) then return end
                local plugin=mod.active_plugin
                if not plugin or plugin.hosted then return end
                d.hits=d.hits+1
                local act=mod.current_action(h)
                if mod.boost then mod.boost.record_hit(act) end
                local plugin=mod.active_plugin
                if plugin and plugin.on_attack_hit then
                    pcall(plugin.on_attack_hit,mod,hit,act)
                end
            end,function(ret) return ret end)
        end

        local mCond=mod.try_bind_method("app.cHunterAttackPower","checkCondAttackHit")
        if mCond then
            sdk.hook(mCond,function(args)
                local st=thread.get_hook_storage()
                local plugin=mod.active_plugin
                st.wb14_cond=(mod.alive and mod.cfg.enabled and mod.cfg.boost_status~=false and (plugin and not plugin.hosted) and mod.boost and mod.boost.is_active()) or false
            end,function(ret)
                local st=thread.get_hook_storage()
                if st.wb14_cond then
                    st.wb14_cond=false
                    return sdk.to_ptr(1)
                end
                return ret
            end)
        end

        d.installed=true
        return true
    end
end
end)()
initialize(mod)
end
