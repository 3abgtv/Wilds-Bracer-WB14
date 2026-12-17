-- MODULE core/vfx_sfx
do
local initialize=(function()
-- Shared L0 VFX/SFX runtime service for native WB14 weapon plugins (EFX, soundlib, D2D overlays).
return function(mod)
    local vs={
        efx_cache={},
        sound_banks={},
        overlays={},
        stats={efx_loaded=0,efx_plays=0,sfx_loaded=0,sfx_plays=0,overlays=0},
    }
    mod.vfx_sfx=vs
    mod.stats.vfx_sfx=vs.stats

    -- Ignore stale entries in mixed native sound containers. A genuine API
    -- error still reaches the original weapon-specific error handler.
    local function bank_matches(list,i,matches,path)
        local bank
        if mod.checked_item then
            bank=mod.checked_item(list,i,"get_Count")
            if not mod.live(bank) then return false end
        else
            bank=list:call("get_Item",i)
        end
        return bank and matches(bank,path)
    end
    function vs.matches_bank(list,i,matches,path)
        local ok,value=pcall(bank_matches,list,i,matches,path)
        if ok then return value end
        if not tostring(value):find("not a managed object",1,true) then error(value,0) end
        vs.stats.invalid_bank_entries=(vs.stats.invalid_bank_entries or 0)+1
        return false
    end

    local function normalize_efx_path(path)
        if type(path)~="string" then return nil end
        return path:lower():gsub("\\","/"):gsub("^natives/stm/",""):gsub("%.efx%.%d+$",".efx")
    end

    function vs.load_efx(path)
        local key=normalize_efx_path(path)
        if not key then return nil end
        if vs.efx_cache[key] then return vs.efx_cache[key] end
        if not (sdk and sdk.create_resource) then return nil end
        local ok,res=pcall(sdk.create_resource,"via.effect.EffectResource",key)
        if not (ok and res) then
            ok,res=pcall(sdk.create_resource,"via.effect.EffectResource",key..".5571972")
        end
        if not (ok and res) then return nil end
        local okH,holder=pcall(function() return res:create_holder("via.effect.EffectResourceHolder"):add_ref() end)
        if okH and holder then
            vs.efx_cache[key]={resource=res,holder=holder}
            vs.stats.efx_loaded=vs.stats.efx_loaded+1
            return vs.efx_cache[key]
        end
        return nil
    end

    local function create_player(entry)
        if not (entry and entry.holder and sdk and sdk.create_instance) then return nil end
        local ok,pl=pcall(function() return sdk.create_instance("via.effect.EffectPlayer"):add_ref() end)
        if not (ok and pl) then return nil end
        pcall(function() pl:call("set_EffectResource",entry.holder) end)
        return pl
    end

    function vs.play_efx_joint(path,go,jointName,followers)
        local entry=vs.load_efx(path)
        local obj=go or (mod.cache and mod.cache.go)
        if not (entry and obj) then return false end
        local pos,joint
        pcall(function()
            local tr=obj:call("get_Transform")
            if tr and type(jointName)=="string" and jointName~="" then
                local j=tr:call("getJointByName(System.String)",jointName)
                if j then joint=j;pos=j:call("get_Position") end
            end
        end)
        if not pos then return false end
        local pl=create_player(entry)
        if not pl then return false end
        local okP=pcall(function()
            pl:call("set_Position",pos)
            if pl:call("play")==false then error("effect rejected") end
            if followers then followers[#followers+1]={joint=joint,player=pl} end
        end)
        if okP then
            vs.stats.efx_plays=vs.stats.efx_plays+1
            return true
        end
        return false
    end

    local function update_joint(e)
        local pos=e.joint:call("get_Position")
        if pos then e.player:call("set_Position",pos) end
    end
    function vs.follow_joints(entries)
        for i=#entries,1,-1 do
            if not pcall(update_joint,entries[i]) then table.remove(entries,i) end
        end
    end

    function vs.play_efx_pos(path,pos)
        local entry=vs.load_efx(path)
        if not (entry and pos) then return false end
        local pl=create_player(entry)
        if not pl then return false end
        local okP=pcall(function()
            pl:call("set_Position",pos)
            pl:call("play")
        end)
        if okP then
            vs.stats.efx_plays=vs.stats.efx_plays+1
            return true
        end
        return false
    end

    function vs.load_sound_bank(userPath)
        if type(userPath)~="string" or userPath=="" then return false end
        if vs.sound_banks[userPath] then return true end
        local key=userPath:lower():gsub("\\","/"):gsub("^natives/stm/",""):gsub("%.user%.3$",".user")
        local loaded=false
        pcall(function()
            local mgr=sdk.get_managed_singleton("app.SoundManager") or sdk.get_managed_singleton("soundlib.SoundManager")
            if mgr and mgr.call then
                loaded=mgr:call("loadBank",key)~=false
            end
        end)
        vs.sound_banks[userPath]={path=key,loaded=loaded}
        vs.stats.sfx_loaded=vs.stats.sfx_loaded+1
        return true
    end

    function vs.trigger_sound(triggerId,go)
        if triggerId==nil then return false end
        local obj=go or (mod.cache and mod.cache.go)
        local ok=false
        pcall(function()
            local container=obj and obj:call("getComponent",sdk.typeof("soundlib.SoundContainer")) or nil
            if container then
                container:call("trigger",triggerId)
                ok=true
            end
        end)
        if not ok then
            pcall(function()
                local mgr=sdk.get_managed_singleton("app.SoundManager") or sdk.get_managed_singleton("soundlib.SoundManager")
                if mgr and mgr.call then
                    mgr:call("trigger",triggerId,obj)
                    ok=true
                end
            end)
        end
        if ok then vs.stats.sfx_plays=vs.stats.sfx_plays+1 end
        return ok
    end

    function vs.register_d2d_overlay(name,initFn,drawFn)
        if type(name)~="string" or type(drawFn)~="function" then return false end
        if vs.overlays[name] then return true end
        local entry={name=name,ready=false,error=nil}
        vs.overlays[name]=entry
        if d2d and d2d.register then
            local guard=mod.d2d_guard
            local ok,err=pcall(d2d.register,function()
                if type(initFn)=="function" then
                    if guard and guard.run then
                        entry.ready=guard.run(entry,initFn,function(e) entry.error=tostring(e) end)
                    else
                        local oi,ei=pcall(initFn,entry)
                        entry.ready=oi==true
                        if not oi then entry.error=tostring(ei) end
                    end
                else
                    entry.ready=true
                end
            end,function()
                if not (mod.alive and mod.cfg and mod.cfg.enabled) then return end
                if guard and guard.run then
                    guard.run(entry,drawFn,function(e) entry.error=tostring(e) end)
                else
                    pcall(drawFn,entry)
                end
            end)
            if ok then
                vs.stats.overlays=vs.stats.overlays+1
                return true
            end
            entry.error=tostring(err)
        end
        return false
    end

    function vs.reset()
        vs.efx_cache={}
        vs.sound_banks={}
        vs.overlays={}
    end
end
end)()
initialize(mod)
end
