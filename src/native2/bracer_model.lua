-- Model only. The 1.15 hunter owns the object and its equipment attachment.
-- No engine object, component or transform survives the current call.
do
    local api={}
    mod.bracer_model=api
    local st={state="idle",writes=0,restores=0,lost=0,checks=0}
    mod.stats.bracer_model=st
    local claims={}
    local lease,candidate,blocked,nextSample
    local flags={{"mesh","Enabled"},{"mesh","DrawDefault"},{"object","DrawSelf"}}
    local function report(name)
        if st.state~=name then st.state=name;mod.status_dirty=true end
    end
    -- A weapon can declare bracer_model=true. Other providers can register
    -- independently; unregistering one does not clear another owner's claim.
    function api.claim(id,owner,on)
        if type(id)~="string" or not id:match("^wp%d%d$") or type(owner)~="string"
            or owner=="" or type(on)~="boolean" then return false end
        claims[id]=claims[id] or {}
        claims[id][owner]=on or nil
        return true
    end
    local function owner(p)
        if not p then return "idle" end
        if p.id=="wp03" then return "weapon" end
        if p.bracer_model or p.gauntlet_model or (claims[p.id] and next(claims[p.id])) then return "external" end
        if mod.gauntlet_model and mod.gauntlet_model.instance then return "external" end
        if _G.WildsBracer_L0Native2 or (p.bracer and p.bracer.external) then return "external" end
        -- The bundled wp09 engine owns combat and HUD. Its baseline arm is
        -- the old shared renderer, not a weapon-provided model.
        if p.id=="wp09" then
            local host,e=mod.weapon_host,p.engine
            if _G.WildsBracer_Wp09 or p.external_gauntlet or p.external_hud then return "external" end
            if not (p==mod.weapons[9] and p.wp_type==9 and p.hosted and p.uses_hosted_hud
                and p.bracer and p.bracer==mod.bracer_profiles.wp09 and p.bracer.owner=="WB14"
                and p.bracer.arm=="baseline" and p.engine_module=="wb14.wp09_engine"
                and type(e)=="table" and host and host.plugins.wp09==p and host.mounted.wp09==e)
                then return "unregistered" end
            if e.bracer_model or e.gauntlet_model then return "external" end
            if e.alive==false or not e.boost or not e.boost.state then return "unavailable" end
            return
        end
        -- HUD02 marks wp10 external_gauntlet to keep its legacy renderer off.
        if _G.WildsBracer_Wp10 or p.engine then return "external" end
        if not (p==mod.weapons[10] and p.id=="wp10" and p.wp_type==10 and p.external_gauntlet
            and p.bracer and p.bracer==mod.bracer_profiles.wp10 and p.bracer.owner=="L0-115"
            and p.bracer.arm=="off") then return "unregistered" end
    end
    local function live(o,typ)
        if not o or sdk.is_managed_object(o)~=true then return false end
        if typ and mod.typename(o)~=typ then return false end
        return true
    end
    local function go(o)
        return live(o,"via.GameObject") and o:call("get_Valid")==true
    end
    local function same(o,other)
        return live(o) and live(other) and mod.same(o,other)
    end
    local function optional(o,k)
        local ok,v=pcall(o.call,o,k)
        if ok then return v end
    end
    local function component(o,kind)
        local typ=sdk.typeof(kind)
        if typ then return o:call("getComponent(System.Type)",typ) end
    end
    local function inspect()
        local methods={}
        for _,name in ipairs({"via.render.Mesh","via.GameObject","via.Transform","app.HunterSlinger"}) do
            local typ=sdk.find_type_definition(name)
            local names={}
            for _,m in ipairs(typ and typ:get_methods() or {}) do
                local n=m:get_name()
                if n:find("Valid") or n:find("Visible") or n:find("Visibility") or n:find("Draw")
                    or n:find("Enable") or n:find("Parent") or n:find("Hunter") or n:find("Started") then
                    names[#names+1]=n
                end
            end
            methods[name]=names
        end
        st.methods=methods
    end
    local function identify(...)
        local parts={}
        for i=1,select("#",...) do
            local obj=select(i,...)
            if not live(obj) then return end
            local key=mod.address(obj)
            if not mod.valid(key) or key<=0 then return end
            parts[i]=tostring(key)
        end
        return table.concat(parts,"/")
    end
    local function resolve(releasing,wp)
        if wp~=9 and wp~=10 then return nil,"unregistered" end
        if not sdk.is_managed_object then return nil,"no_validity_check" end
        local pm=sdk.get_managed_singleton("app.PlayerManager")
        local player=live(pm) and pm:call("getMasterPlayer")
        if not live(player) then return nil,"no_player" end
        local h=player:call("get_Character")
        if not same(h,mod.cache.hunter) or h:call("get_IsMaster")~=true
            or h:call("get_IsUserControl")~=true or h:call("get_WeaponType")~=wp then
            return nil,"not_current"
        end
        local body=player:call("get_Object")
        if not go(body) or not same(body,mod.cache.go) then return nil,"changed_player" end
        local handling=h:call("get_WeaponHandling")
        if not same(handling,mod.cache.handling) then return nil,"changed_equipment" end
        if not releasing and (h:call("get_IsInAllTent")~=false or
            pm:get_field("_IsCurrentFramePause")~=false) then return nil,"paused" end
        local status=h:call("get_HunterStatus")
        local a=live(status) and status:get_field("_AscendanceBoostAbility")
        if not live(a,"app.AscendanceLongSword.cHunterBoostAbility") then return nil,"no_ability" end
        if a:get_field("_BoostCondition")~=0 or a:get_field("_IsDisabled")~=false
            or a:get_field("_BoostGauntletEffectContainer") then return nil,"native_owner" end
        local mount=a:get_field("_GauntletSlinger")
        local arm=a:get_field("_GauntletObject")
        if not go(mount) then return nil,"no_slinger" end
        if not go(arm) or same(arm,body) or same(arm,mount) or same(body,mount) then return nil,"no_model" end
        local slinger=component(mount,"app.HunterSlinger")
        if not live(slinger,"app.HunterSlinger") or slinger:call("get_Started")~=true
            or not same(slinger:call("get_Hunter"),h) or not same(slinger:call("get_GameObject"),mount)
            then return nil,"foreign_slinger" end
        local name=arm:call("get_Name")
        if type(name)=="string" then st.name=name end
        if name~="Gauntlet" then return nil,"foreign_model" end
        local tr=arm:call("get_Transform")
        if not live(tr,"via.Transform") then return nil,"no_transform" end
        local parent=tr:call("get_Parent")
        if same(parent,mount:call("get_Transform")) then st.parent="slinger"
        elseif same(parent,body:call("get_Transform")) then st.parent="hunter"
        else return nil,"foreign_parent" end
        local mesh=component(arm,"via.render.Mesh")
        if not live(mesh,"via.render.Mesh") or not same(mesh:call("get_GameObject"),arm) then
            return nil,"foreign_mesh"
        end
        local key=identify(h,body,handling,status,a,mount,slinger,arm,tr,parent,mesh)
        if not key then return nil,"no_identity" end
        local b={key=tostring(wp).."/"..key,object=arm,mesh=mesh,values={}}
        for _,f in ipairs(flags) do
            local v=optional(b[f[1]],"get_"..f[2])
            if type(v)=="boolean" then b.values[f[2]]=v
            elseif f[2]~="DrawDefault" then return nil,"unreadable_"..f[2] end
        end
        return b
    end
    local function change(key,f,value,wp)
        -- Re-resolve after every setter. Never consult a previous frame's handle.
        local b=resolve(not value,wp)
        if not b or b.key~=key then return false end
        local prop=f[2]
        if b.values[prop]==value then return not value end
        if b.values[prop]~=(not value) then return false end
        if value and (owner(mod.active_plugin) or mod.active_plugin.wp_type~=wp) then return false end
        if value then lease[prop]=true end
        if b[f[1]]:call("set_"..prop,value)==false then return false end
        if value then st.writes=st.writes+1 else st.restores=st.restores+1 end
        local read=resolve(not value,wp)
        return read and read.key==key and read.values[prop]==value
    end
    local function release()
        candidate=nil
        local old=lease
        lease=nil
        if not old then return end
        for i=#flags,1,-1 do
            local f=flags[i]
            if old[f[2]] then
                local ok,restored=pcall(change,old.key,f,false,old.wp)
                if not ok or not restored then st.lost=st.lost+1;break end
            end
        end
        mod.status_dirty=true
    end
    local function stop(reason)
        release()
        report(reason)
    end
    local function update(now,s)
        if blocked then return end
        local p=mod.active_plugin
        local other=owner(p)
        if other then stop(other);return end
        if not mod.alive or mod.cfg.enabled~=true or mod.cfg.gauntlet_model~=true then
            stop("disabled");return
        end
        if not s or s.weapon_id~=p.id or not s.visible or s.paused or s.in_tent
            or not s.active or not mod.valid(s.serial) or s.serial<=0 then
            stop("inactive");return
        end
        if not sdk.is_managed_object then stop("no_validity_check");return end
        if not same(s.hunter,mod.cache.hunter) or not same(s.go,mod.cache.go) then stop("inactive");return end
        local wp=p.wp_type
        if wp==9 then
            local boost=p.engine.boost
            local cb=boost.state
            if boost.paused or cb.phase~="active" or cb.serial~=s.serial
                or not mod.valid(cb.remaining) or cb.remaining<=0 then stop("inactive");return end
        end
        if nextSample and now<nextSample then return end
        nextSample=nil
        st.checks=st.checks+1
        if st.checks==1 then pcall(inspect) end
        local b,reason=resolve(false,wp)
        if not b then
            stop(reason);nextSample=now+.25;return
        end
        st.current=b.values
        if lease and lease.key~=b.key then
            -- Equipment changed underneath us. Do not write to either object.
            lease=nil;candidate=nil;st.lost=st.lost+1;report("replaced");return
        end
        if lease then
            for _,f in ipairs(flags) do
                if b.values[f[2]]==false then
                    stop("ownership_lost");blocked=true;return
                end
            end
            nextSample=now+.1
            return
        end
        if candidate~=b.key then candidate=b.key;report("checking");return end
        st.initial=b.values
        st.serial=s.serial
        st.weapon=p.id
        local pending={key=b.key,wp=wp}
        lease=pending
        for _,f in ipairs(flags) do
            if b.values[f[2]]==false then
                if not change(b.key,f,true,wp) then
                    stop("write_rejected");blocked=true;return
                end
            end
        end
        local after=resolve(false,wp)
        if not after or after.key~=b.key then stop("identity_lost");blocked=true;return end
        st.current=after.values
        report((pending.Enabled or pending.DrawSelf or pending.DrawDefault) and "enabled" or "already_enabled")
        nextSample=now+.1
    end
    function api.sync(now,s)
        local ok,err=pcall(update,now,s)
        if not ok then
            blocked=true
            st.error=tostring(err);stop("fault")
        end
    end
    function api.release()
        release();nextSample=nil
        st.initial=nil;st.current=nil;st.name=nil;st.parent=nil;st.weapon=nil;st.serial=nil
        if not blocked then report("released") end
    end
end
