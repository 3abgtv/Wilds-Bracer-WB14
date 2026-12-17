-- MODULE combat/damage
do
local initialize=(function()
-- Shared safe attack parameter cloning & Boost modifier pipeline (never mutates original cAttackParamPl).
return function(mod)
    local d={installed=false,hits=0,modified=0}
    -- Managed copies are session-local. Never include their references in
    -- the diagnostic JSON, even if a hit is being prepared during a switch.
    local copies,recent,cursor={},{},0
    mod.damage=d
    mod.stats.damage=d
    function d.release()
        copies,recent,cursor={},{},0
    end
    local function live(o) return o and (not mod.live or mod.live(o)) end
    local function current(h)
        if mod.owns_glaive then return h and mod.owns_glaive(h) end
        return h and mod.same(h,mod.cache.hunter)
    end

    local function shallow_clone_attack(src)
        if not src then return nil end
        -- Preserve inherited fields including native impact feedback, without
        -- enumerating and rewriting every attack field on every contact.
        local ok,owned=pcall(function() return src:call("MemberwiseClone()") end)
        if ok and live(owned) and not mod.same(src,owned) then
            d.native_clones=(d.native_clones or 0)+1
            return owned:add_ref()
        end
        local okI,copy=pcall(function() return sdk.create_instance("app.cAttackParamPl") end)
        if not (okI and live(copy)) then return nil end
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
        local prev=atk and copies[mod.address(atk)]
        if prev and live(prev.copy) and live(prev.source) and mod.same(prev.copy,atk) then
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
                if not (current(h) and live(hit)) then return end
                local okA,atk=pcall(function() return hit:get_field("<AttackData>k__BackingField") end)
                if not (okA and live(atk) and current(h)) then return end
                atk=d.restore_if_cloned(hit,atk)
                local plugin=mod.active_plugin
                if not plugin or plugin.hosted then return end
                local boosted=mod.boost and mod.boost.is_active()
                local pmod=nil
                if plugin and plugin.get_damage_mod then
                    local okP,res=pcall(plugin.get_damage_mod,mod,hit,atk,boosted)
                    if okP then pmod=res end
                end
                if not (boosted or pmod) or not (current(h) and live(atk)) then return end
                local mvScale=pmod and pmod.mv_scale or 1
                if mvScale==1 and not (pmod and pmod.hitstop_map) then return end
                local copy=shallow_clone_attack(atk)
                if not (live(copy) and live(atk) and live(hit) and current(h)) then return end
                local okM,baseAtk=pcall(function() return atk:get_field("_Attack") end)
                if okM and mod.valid(baseAtk) then
                    pcall(function() copy:set_field("_Attack",mod.rules.physical(baseAtk,mvScale)) end)
                end
                local preset
                if pmod and pmod.hitstop_map then
                    local candidate=pmod.hitstop_map[baseAtk]
                    if candidate then
                        local read,original=pcall(atk.get_field,atk,"_HitStopTypeFixed")
                        if read and original==candidate.from then
                            local ok,changed=pcall(function()
                                copy:set_field("_HitStopTypeFixed",candidate.value)
                                copy:set_field("_HitStopIgnoreResponse",false)
                                copy:set_field("_IsDisableHitStop",candidate.disable)
                                return copy:get_field("_HitStopTypeFixed")==candidate.value
                            end)
                            if ok and changed then preset=candidate
                            else
                                d.stop_unmatched=(d.stop_unmatched or 0)+1
                                return
                            end
                        end
                    end
                end
                local primary,secondary="<AttackData>k__BackingField","<DamageAttackData>k__BackingField"
                local same=false
                pcall(function()
                    local other=hit:get_field(secondary)
                    same=live(other) and mod.same(other,atk)
                end)
                if not (current(h) and live(hit) and live(copy) and live(atk)) then return end
                local wrote=pcall(function()
                    hit:set_field(primary,copy)
                    if same then hit:set_field(secondary,copy) end
                end)
                if not wrote then
                    pcall(function() hit:set_field(primary,atk) end)
                    if same then pcall(function() hit:set_field(secondary,atk) end) end
                    return
                end
                if preset then
                    d.stop_applied=(d.stop_applied or 0)+1;d.stop_last=preset.name
                elseif pmod and pmod.hitstop_map then
                    d.stop_unmatched=(d.stop_unmatched or 0)+1
                end
                cursor=cursor%128+1
                local old=recent[cursor]
                if old and copies[old.addr]==old then copies[old.addr]=nil end
                local record={addr=mod.address(copy),copy=copy,source=atk}
                recent[cursor]=record
                copies[record.addr]=record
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
                if not (current(h) and live(hit)) then return end
                local plugin=mod.active_plugin
                if mod.diag.enabled and plugin then pcall(mod.diag.hit,hit) end
                if not plugin or plugin.hosted then return end
                local act=mod.current_action(h)
                if not current(h) then return end
                d.hits=d.hits+1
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
                st.wb14_cond=nil
                if mod.alive and mod.cfg.enabled and mod.cfg.boost_status~=false and plugin and not plugin.hosted
                    and mod.boost and mod.boost.is_active() and current(mod.cache.hunter) then
                    st.wb14_cond=mod.command_result.scope()
                end
            end,function(ret)
                local st=thread.get_hook_storage()
                local scope=st.wb14_cond
                st.wb14_cond=nil
                if scope and scope==mod.command_result.scope() and mod.cfg.boost_status~=false
                    and current(mod.cache.hunter) and mod.boost.is_active() then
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
