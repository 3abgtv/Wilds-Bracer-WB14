-- Inject only a hunter-owned native model. The integration harness still uses
-- the patched CB06 entry, native 1.15 observer and packaged wp09 on Lua 5.4.
local model,ms=mod.bracer_model,mod.stats.bracer_model
inTentFlag=false
local touched,stale,sets,swapped=0,0,0,false
local function item(id,name,data)
    local o=data or {}
    function o:get_address()
        if self.dead then stale=stale+1;error("stale identity") end
        return id
    end
    function o:get_type_definition()
        if self.dead then stale=stale+1;error("stale type") end
        return {get_full_name=function() return name end}
    end
    function o:get_field(k)
        if self.dead then stale=stale+1;error("stale field") end
        return self[k]
    end
    function o:call(k,v)
        if self.dead then stale=stale+1;error("stale object") end
        if k=="getComponent(System.Type)" then assert(v);return self[v] end
        local g=k:match("^get_(.*)$")
        if g then return self[g] end
        local prop=k:match("^set_(.*)$")
        assert((name=="via.GameObject" and prop=="DrawSelf") or
            (name=="via.render.Mesh" and (prop=="Enabled" or prop=="DrawDefault")),k)
        assert((wpType==10 or (wpType==9 and failure_case=="charge")) and isMasterFlag and type(v)=="boolean")
        sets=sets+1
        if self.fail and v then error("mock refusal") end
        self[prop]=v
        if self.race then self.dead=true;swapped=true end
    end
    return o
end
local mount=item(11,"via.GameObject",{Valid=true,Transform=item(12,"via.Transform")})
local owner=item(13,"app.HunterSlinger",{GameObject=mount,Hunter=hunterObj,Started=true})
mount["app.HunterSlinger"]=owner
local arm=item(14,"via.GameObject",{Valid=true,Name="Gauntlet",DrawSelf=true})
local mesh=item(15,"via.render.Mesh",{GameObject=arm,Enabled=false,DrawDefault=false})
arm.Transform=item(16,"via.Transform",{Parent=mount.Transform})
arm["via.render.Mesh"]=mesh
local ability=item(17,"app.AscendanceLongSword.cHunterBoostAbility",{_BoostCondition=0,
    _IsDisabled=false,_GauntletObject=arm,_GauntletSlinger=mount})
local status=item(18,"app.cHunterStatus",{_AscendanceBoostAbility=ability})
local previousCall,oldGo=hunterObj.call,goObj.call
function goObj:get_type_definition() return {get_full_name=function() return "via.GameObject" end} end
function goObj:call(k,...)
    if k=="get_Valid" then return true end
    return oldGo(self,k,...)
end
function hunterObj:call(k,...)
    if k=="get_HunterStatus" then touched=touched+1;return status end
    return previousCall(self,k,...)
end
function pmObj:get_field(k) if k=="_IsCurrentFramePause" then return false end end
sdk.is_managed_object=function(o)return type(o)=="table" and not o.dead end
-- MODEL CASES
do
    local function advance() tick(4,.1) end
    local function reset()
        mod.cfg.gauntlet_model=false;tick(1,.02)
        assert(not mesh.Enabled and not mesh.DrawDefault and arm.DrawSelf)
        mod.cfg.gauntlet_model=true
    end
    assert(ms.writes==2 and ms.restores==0 and ms.state=="enabled",ms.error or ms.state)
    assert(mesh.Enabled and mesh.DrawDefault and arm.DrawSelf and stale==0)
    reset()
    local start=sets
    local prior=touched
    local function reject(obj,key,value)
        local before=obj[key]
        obj[key]=value;advance();obj[key]=before
        assert(sets==start and stale==0 and not ms.error,ms.error or key)
    end
    -- Invalid references never reach a field, method, address or type lookup.
    for _,node in ipairs({status,ability,mount,owner,arm,arm.Transform,mount.Transform,mesh}) do
        reject(node,"dead",true)
    end
    reject(mount,"Valid",false)
    reject(ability,"_IsDisabled",true)
    reject(ability,"_BoostGauntletEffectContainer",{})
    reject(ability,"_GauntletObject",goObj)
    reject(ability,"_GauntletObject",mount)
    reject(arm,"via.render.Mesh",nil)
    reject(arm,"Transform",nil)
    reject(mount,"app.HunterSlinger",nil)
    reject(owner,"GameObject",goObj)
    reject(mesh,"Enabled",nil)
    reject(arm,"DrawSelf",nil)
    prior=touched
    assert(model.claim("wp10","ModA",true) and model.claim("wp10","ModB",true))
    advance();assert(ms.state=="external" and touched==prior)
    model.claim("wp10","ModA",false);advance();assert(touched==prior)
    model.claim("wp10","ModB",false)
    mod.weapons[10].bracer_model=true;advance();assert(touched==prior)
    mod.weapons[10].bracer_model=nil
    _G.WildsBracer_Wp10={};advance();assert(touched==prior);_G.WildsBracer_Wp10=nil
    ability._BoostCondition=1;advance();assert(ms.state=="native_owner")
    ability._BoostCondition=0;ability._GauntletObject=nil;advance();assert(ms.state=="no_model")
    ability._GauntletObject=arm;arm.Valid=false;advance();assert(ms.state=="no_model")
    arm.Valid=true;arm.Name="Other";advance();assert(ms.state=="foreign_model");arm.Name="Gauntlet"
    owner.Hunter=goObj;advance();assert(ms.state=="foreign_slinger");owner.Hunter=hunterObj
    owner.Started=false;advance();assert(ms.state=="foreign_slinger");owner.Started=true
    mesh.GameObject=mount;advance();assert(ms.state=="foreign_mesh");mesh.GameObject=arm
    arm.Transform.Parent=mesh;advance();assert(ms.state=="foreign_parent");arm.Transform.Parent=mount.Transform
    local valid=sdk.is_managed_object;sdk.is_managed_object=nil;advance()
    assert(ms.state=="no_validity_check");sdk.is_managed_object=valid
    assert(sets==start and stale==0)
    -- No writes to an already visible model, including on relinquish.
    mesh.Enabled=true;mesh.DrawDefault=true;advance();assert(ms.state=="already_enabled")
    model.release();assert(sets==start and mesh.Enabled and mesh.DrawDefault)
    mesh.Enabled=false;mesh.DrawDefault=false
    advance();assert(mesh.Enabled and mesh.DrawDefault)
    inTentFlag=true;tick(2,.05);assert(not mesh.Enabled and not mesh.DrawDefault)
    inTentFlag=false;advance();assert(mesh.Enabled and mesh.DrawDefault)
    arm.dead=true;advance();assert(ms.state=="no_model" and stale==0 and ms.lost>0)
    arm.dead=nil;mesh.Enabled=false;mesh.DrawDefault=false
    advance();assert(mesh.Enabled and mesh.DrawDefault)
    reset()
    if failure_case=="setter" then
        arm.DrawSelf=false;arm.fail=true;advance()
        assert(ms.state=="fault" and not mesh.Enabled and not mesh.DrawDefault and not arm.DrawSelf)
    elseif failure_case=="race" then
        mesh.race=true;advance()
        assert(swapped and ms.state=="write_rejected" and stale==0)
    elseif failure_case=="reload" then
        advance();assert(mesh.Enabled);mod.shutdown()
        assert(not mesh.Enabled and not mesh.DrawDefault and arm.DrawSelf and stale==0)
    elseif failure_case=="takeover" then
        advance();assert(mesh.Enabled and mesh.DrawDefault)
        mesh.Enabled=false;advance()
        assert(ms.state=="ownership_lost" and not mesh.Enabled and not mesh.DrawDefault)
    elseif failure_case=="draw" then
        arm.DrawSelf=false;mesh.Enabled=true;mesh.DrawDefault=true
        local before=sets
        advance();assert(arm.DrawSelf and sets==before+1)
        mod.shutdown()
        assert(not arm.DrawSelf and mesh.Enabled and mesh.DrawDefault and sets==before+2)
    elseif failure_case=="observer" then
        advance();assert(mesh.Enabled);local last=sets
        wpType=3;tick(3,.1)
        assert(ms.state=="weapon" and sets==last and stale==0)
        wpType=9;tick(3,.1)
        assert(ms.state=="inactive" and sets==last and stale==0,ms.state)
        assert(not ms.weapon and not ms.current and not ms.parent and not mod.gauntlet_model.stats.attempts)
    elseif failure_case=="charge" then
        s.reserve=353.5
        observer()
        o.initialized=false
        switch(9)
        near(o.state.reserve,176.75)
        assert(ms.state=="inactive" and not ms.weapon,ms.error or ms.state)
        local before=sets
        if o.restore then
            o.restore(nil,"local","field")
            o.ready=true;o.paused=false;o.area_blocked=function()return false end
            assert(o.pay({},"neutral"))
        else
            assert(b.activate("host"))
        end
        near(o.state.reserve,76.75)
        assert(o.state.duration==25 and nh.is_drawing() and nh.instance and nh.stats.binding=="catalog")
        cb.bracer_model=true
        advance();assert(ms.state=="external" and sets==before)
        cb.bracer_model=nil
        _G.WildsBracer_Wp09={}
        advance();assert(ms.state=="external" and sets==before)
        _G.WildsBracer_Wp09=nil
        mod.weapon_host.mounted.wp09=nil
        advance();assert(ms.state=="unregistered" and sets==before)
        mod.weapon_host.mounted.wp09=cb
        local snap=mod.presentation.active_state()
        assert(snap.active and snap.weapon_id=="wp09")
        snap.serial=snap.serial+1
        model.sync(os.clock(),snap)
        assert(ms.state=="inactive" and sets==before)
        snap.serial=o.state.serial
        local remaining=o.state.remaining
        o.state.remaining=0
        model.sync(os.clock(),snap)
        assert(ms.state=="inactive" and sets==before)
        o.state.remaining=remaining
        arm.dead=true
        advance();assert(ms.state=="no_model" and sets==before and stale==0,ms.error or ms.state)
        arm.dead=nil
        advance();assert(ms.state=="enabled" and ms.weapon=="wp09" and sets==before+2,ms.error or ms.state)
        assert(mesh.Enabled and mesh.DrawDefault and arm.DrawSelf and o.state.serial==ms.serial)
        assert(model.claim("wp09","Other",true))
        advance();assert(ms.state=="external" and sets==before+4 and not mesh.Enabled and not mesh.DrawDefault)
        assert(not mod.gauntlet_model.stats.attempts and not mod.weapons[9].external_gauntlet)
        assert(model.claim("wp09","Other",false))
        advance();assert(ms.state=="enabled" and sets==before+6)
        o.state.remaining=0;o.state.phase="inactive"
        advance();assert(ms.state=="inactive" and not mesh.Enabled and not mesh.DrawDefault and sets==before+8)
        o.state.reserve=25
        advance();assert(ms.state=="inactive" and not mod.gauntlet_model.stats.attempts and sets==before+8)
        observer();assert(ms.state=="weapon" and sets==before+8)
    else
        advance();assert(mesh.Enabled and mesh.DrawDefault)
        model.claim("wp10","Late",true);advance()
        assert(not mesh.Enabled and not mesh.DrawDefault and ms.state=="external")
    end
    local last=sets
    if mod.alive then advance();mod.shutdown() end
    assert(stale==0 and sets==last and not mod.gauntlet_model.instance and not mod.gauntlet_model.stats.attempts
        and mod.stats.errors==0,mod.stats.error)
end
