"""Comprehensive Lua 5.1 & Lua 5.4 offline test suite for WB14 L0 platform, Wp10 plugin, trim tool, and L1 motbank compiler."""
from __future__ import annotations

import json
import sys
import zipfile
from pathlib import Path

WB14_ROOT = Path(__file__).resolve().parent
PHASE2_ALL_WP = WB14_ROOT.parent / "phase2" / "all_weapons"
if str(WB14_ROOT) not in sys.path:
    sys.path.insert(0, str(WB14_ROOT))
if str(WB14_ROOT / "tools") not in sys.path:
    sys.path.insert(0, str(WB14_ROOT / "tools"))
if str(PHASE2_ALL_WP) not in sys.path:
    sys.path.insert(0, str(PHASE2_ALL_WP))

from build import DIST_DIR, VERSION, WEAPON_REGISTRY, assemble_lua, build_target
from build_motbank import parse_motbank_v4, stage_wp10
from test_all_weapons import _run_lua
from lupa.lua54 import LuaRuntime


MOCK_HEADER = r'''
local now=10.0
os.clock=function() return now end
log={info=function() end, error=function(s) end}
local savedFiles={}
local function deepcopy(v)
    if type(v)~="table" then return v end
    local out={}
    for k,val in pairs(v) do out[k]=deepcopy(val) end
    return out
end
json={
    dump_file=function(path,tbl) savedFiles[path]=deepcopy(tbl); return true end,
    load_file=function(path) return deepcopy(savedFiles[path]) end,
}

local menuOpen=false
local keyState={}
local padState={}
local mergedState={}
local nativeCmdState={}
local rootTransRate={x=1.0,y=1.0,z=1.0}
local deferCarrier=false
local staleFrameOnChange=false
local lastBlendArgs=nil
Vector3f={new=function(x,y,z) return {x=x,y=y,z=z} end}
local preUpdateCb, updateCb, drawUiCb, frameCb, resetCb
local d2dInitCb, d2dPaintCb
local d2dImages, d2dCalls=0, 0
local d2dTexts={}

local wpType=10
local weaponDrawn=true
local curActionShort="cIdle"
local curActionCat, curActionIdx=0, 0
local motionFrame=0.0
local motionSpeed=1.0
local curBankId, curMotId=20, 0
local bankCount=6
local dynamicBanks={}
for i=0,bankCount-1 do dynamicBanks[i]={bankId=i, resPath="vanilla_"..i..".motbank"} end
local parryState=0
local chargeLv, tripleTimer, kinsectCharge=0, 0.0, 0.0
local trippleExtraSet=false
local skillLevels={[113]=0,[115]=0}
local actionCtrlRequests=0
local playerMotionCount=0

local hooks={}
local threadStorage={}
thread={get_hook_storage=function() return threadStorage end}

local currActObj={addr=5001}
function currActObj:get_address() return self.addr end
function currActObj:get_type_definition()
    return {get_full_name=function() return "app.Wp"..wpType.."Action."..curActionShort end}
end

local actionIdObj={_Category=0,_Index=0}
local actionNames={
    "app.Wp10Action.cIdle",
    "app.Wp10Action.cMove",
    "app.Wp10Action.cHoldAttack",
    "app.Wp10Action.cHoldAttackSuper",
    "app.Wp10Action.cBatonUSlashSuper",
    "app.Wp10Action.cBatonSSlashSuper",
    "app.Wp10Action.cBatonSpinSlashSuper",
    "app.Wp10Action.cBatonFSlash",
    "app.Wp10Action.cBatonJDiveAttack",
    "app.Wp10Action.cSelfJump",
    "app.Wp10Action.cInsectAttackPenetrate",
}

local ctrlObj={addr=2001}
function ctrlObj:get_address() return self.addr end
function ctrlObj:call(k,a,b)
    if k=="get_CurrentAction" then return currActObj end
    if k=="get_CurrentActionID" then return {_Category=curActionCat,_Index=curActionIdx} end
    if k=="getActionNum" then return a==0 and #actionNames or 0 end
    if k=="getAction" and a==0 then
        local nm=actionNames[(b or 0)+1]
        if nm then return {get_type_definition=function() return {get_full_name=function() return nm end, get_name=function() return nm end} end} end
    end
    if k=="changeActionRequest" then
        actionCtrlRequests=actionCtrlRequests+1
        local nm=actionNames[(b or 0)+1]
        if nm then curActionShort=nm:match("([^.]+)$") end
        return true
    end
end

local layerObj={addr=3001}
function layerObj:call(k,b,i,f,bf,mode,curve)
    if k=="get_MotionBankID" then return curBankId end
    if k=="get_MotionID" then return curMotId end
    if k=="get_Frame" then return motionFrame end
    if k:match("^changeMotion") then
        curBankId=b; curMotId=i
        if not staleFrameOnChange then motionFrame=f or 0.0 end
        if bf~=nil then lastBlendArgs={b=b,i=i,f=f,bf=bf,mode=mode,curve=curve} end
        return true
    end
end

local motionObj={addr=4001}
function motionObj:call(k,a,b)
    if k=="getLayer" then return layerObj end
    if k=="getDynamicMotionBankCount" then return bankCount end
    if k=="setDynamicMotionBankCount" then bankCount=a end
    if k=="getDynamicMotionBank" then return dynamicBanks[a] end
    if k=="setDynamicMotionBank" then dynamicBanks[a]=b end
    if k=="setupMotionBank" then playerMotionCount=playerMotionCount+1 end
    if k=="findMotionBank" then
        for i=0,bankCount-1 do
            if dynamicBanks[i] and dynamicBanks[i].bankId==a then return dynamicBanks[i] end
        end
        return nil
    end
end

local insectObj={addr=6001, IsAimAttackTrippleExtraGet=false}
function insectObj:set_field(k,v) self[k]=v; if k=="IsAimAttackTrippleExtraGet" and v then trippleExtraSet=true end end

local handling3={addr=7003}
function handling3:get_address() return self.addr end
local handling10={addr=7010}
function handling10:get_address() return self.addr end
function handling10:get_field(k)
    if k=="TrippleUpTimer" then return tripleTimer end
    if k=="ChargeAttackLv" then return chargeLv end
    if k=="InsectChargeTimer" then return kinsectCharge end
    if k=="_Insect" then return insectObj end
end
function handling10:set_field(k,v) self[k]=v end
function handling10:call(k,v)
    if k=="get_Insect" then return insectObj end
    if k=="set_ParryState" then parryState=v end
end

local skillObj={addr=8001}
function skillObj:call(k,id)
    if k=="getSkillLv" then return skillLevels[id] or 0 end
end

local weaponObj={addr=1200,_WpType=10,stopInterpCalls=0}
function weaponObj:get_address() return self.addr end
function weaponObj:call(k)
    if k=="forceStopHandToOffInterpolation" then self.stopInterpCalls=self.stopInterpCalls+1 end
end

local hunterObj={addr=1001}
function hunterObj:get_address() return self.addr end
function hunterObj:call(k,a,b,c)
    if k=="get_IsMaster" then return true end
    if k=="get_IsUserControl" then return true end
    if k=="get_WeaponType" then return wpType end
    if k=="get_WeaponHandling" then return wpType==10 and handling10 or handling3 end
    if k=="get_Weapon" then weaponObj._WpType=wpType; return weaponObj end
    if k=="get_BaseActionController" then return ctrlObj end
    if k=="get_IsWeaponOn" then return weaponDrawn end
    if k=="get_HunterSkill" then return skillObj end
    if k=="set_ActionMotionSpeed" then motionSpeed=a end
    if k=="get_ActionRootTransRate" then return {x=rootTransRate.x,y=rootTransRate.y,z=rootTransRate.z} end
    if k=="set_ActionRootTransRate(via.vec3)" then rootTransRate={x=a.x,y=a.y,z=a.z}; return true end
    if k=="setBaseActionToIdle" then curBankId=20; curMotId=0; curActionShort="cIdle" end
    if k=="changeActionRequest" then
        actionCtrlRequests=actionCtrlRequests+1
        if not deferCarrier then
            local nm=actionNames[(b and b._Index or 0)+1]
            if nm then curActionShort=nm:match("([^.]+)$") end
        end
        return true
    end
end

local goObj={addr=9001}
function goObj:get_address() return self.addr end
function goObj:call(k) if k=="getComponent" then return motionObj end end

local function makeVirtualInput(stateTbl)
    return {
        get_field=function(_,k) if k=="_SealAll" then return false end end,
        call=function(_,k,idx)
            if k=="getKey" then
                return {call=function(__,m) if m=="get_On" then return stateTbl[idx]==true end end}
            end
        end,
    }
end
local mergedVInput=makeVirtualInput(mergedState)
local padVInput=makeVirtualInput(padState)
local cmdCtrlObj={call=function(_,k,arg)
    if k=="get_MergedVirtualInput" then return mergedVInput end
    if k=="get_VirtualInput" then return padVInput end
    if k=="checkCommand" then return nativeCmdState[arg]==true end
end}
local masterEntityObj={call=function(_,k) if k=="get_CommandController" then return cmdCtrlObj end end}
local holderObj={call=function(_,k) if k=="get_Master" then return masterEntityObj end end}
local playerCtrlObj={call=function(_,k) if k=="get_ControllerEntityHolder" then return holderObj end end}

local playerObj={addr=9501}
function playerObj:call(k)
    if k=="get_Character" then return hunterObj end
    if k=="get_Object" then return goObj end
    if k=="get_Controller" then return playerCtrlObj end
end

local pmObj={addr=9901}
function pmObj:call(k) if k=="getMasterPlayer" then return playerObj end end

local function makeMethod(tname, mname, np)
    local short=mname:match("^([^(]+)") or mname
    return {
        get_name=function() return short end,
        get_num_params=function() return np end,
        tname=tname,
        mname=mname,
    }
end

local mockMethods={
    ["app.PlayerUtil"]={makeMethod("app.PlayerUtil","checkCommandResult",3)},
    ["app.cPlayerCommandController"]={makeMethod("app.cPlayerCommandController","checkCancelMotion",1)},
    ["app.HunterCharacter"]={
        makeMethod("app.HunterCharacter","enterTent(app.mcHunterTentAction.TENT_TYPE)",1),
        makeMethod("app.HunterCharacter","exitTent",0),
        makeMethod("app.HunterCharacter","doBaseActionEnter(ace.ACTION_ID)",1),
        makeMethod("app.HunterCharacter","makeActualAttackParam(app.HitInfo, System.Boolean)",2),
        makeMethod("app.HunterCharacter","evHit_AttackPostProcess(app.HitInfo)",1),
    },
    ["app.cHunterAttackPower"]={makeMethod("app.cHunterAttackPower","checkCondAttackHit",0)},
    ["app.HitController"]={makeMethod("app.HitController","notifyHitProc",0)},
    ["app.Wp10Action.cInsectAttackPenetrate"]={makeMethod("app.Wp10Action.cInsectAttackPenetrate","doEnter",0)},
    ["app.Weapon"]={
        makeMethod("app.Weapon","doWeaponVisualTrack",0),
        makeMethod("app.Weapon","constraint(System.Boolean)",1),
    },
}

local enumVals={
    ["app.HunterDef.PARRY_STATE.SUCCESS"]=1,
    ["app.HunterDef.PARRY_STATE.HIT"]=2,
    ["via.motion.InterpolationMode.CrossFade"]=1,
    ["via.motion.InterpolationCurve.Smooth"]=2,
    ["app.PlayerKey.PAD.DASH_TOGGLE"]=28,
    ["app.PlayerKey.PAD.CAMERA_LOCK_CHANGE"]=12,
    ["app.PlayerKey.PAD.WEAPON_OFF"]=10,
    ["app.PlayerKey.PAD.DASH"]=11,
    ["app.PlayerKey.PAD.CAMERA_RESET"]=9,
    ["app.PlayerKey.PAD.ATTACK_00"]=0,
    ["app.PlayerKey.PAD.ATTACK_01"]=1,
    ["app.PlayerKey.PAD.ATTACK_SP"]=2,
    ["app.PlayerKey.PAD.DODGE"]=7,
    ["app.PlayerCommand.TYPE.ATTACK_00"]=100,
    ["app.PlayerCommand.TYPE.ATTACK_01"]=101,
    ["app.PlayerCommand.TYPE.ATTACK_SP"]=102,
    ["app.PlayerCommand.TYPE.DODGE"]=103,
    ["app.PlayerCommand.TYPE.DODGE_NEUTRAL"]=104,
    ["app.PlayerCommand.TYPE.DODGE_FRONT"]=105,
    ["app.PlayerCommand.TYPE.DODGE_BACK"]=106,
    ["app.PlayerCommand.TYPE.DODGE_LEFT"]=107,
    ["app.PlayerCommand.TYPE.DODGE_RIGHT"]=108,
    ["app.PlayerCommand.TYPE.KEEP_DODGE"]=109,
    ["app.PlayerCommand.TYPE.DODGE_ATTACK_03"]=110,
    ["app.PlayerCommand.TYPE.ATTACK_SP_02"]=111,
    ["app.PlayerCommand.TYPE.ATTACK_00_01"]=112,
}

local gameMkbBindings={
    {defId=20, defName="HUD_TOGGLE", keyId=80, keyName="F8", guid="11111111-1111-1111-1111-111111111111"},
    {defId=21, defName="CAMERA_RESET", keyId=81, keyName="F7", guid="22222222-2222-2222-2222-222222222222"},
}

local function makeStaticField(name, val)
    return {
        is_static=function() return true end,
        get_name=function() return name end,
        get_data=function() return val end,
    }
end

local staticFieldTables={
    ["app.PlayerKey.MKB"]={makeStaticField("ATTACK_00",1), makeStaticField("HUD_TOGGLE",20), makeStaticField("CAMERA_RESET",21)},
    ["ace.ACE_MKB_KEY.INDEX_Fixed"]={makeStaticField("F8",80), makeStaticField("F7",81)},
}

local gameInputMgr={
    call=function(_,k)
        if k=="get_RawKeyDefinitonMkb" then
            return {call=function(__,m)
                if m=="get_Values" then
                    return {
                        get_size=function() return #gameMkbBindings end,
                        get_element=function(___,idx)
                            local b=gameMkbBindings[idx+1]
                            return {call=function(____,f)
                                if f=="get_InstanceGuid" then return {call=function() return b.guid end} end
                                if f=="get_Key" then return b.keyId end
                            end}
                        end,
                    }
                end
            end}
        elseif k=="get_MkbPlayerGameKeyDefData" then
            return {call=function(__,m)
                if m=="get_Values" then
                    return {
                        call=function(___,fn,idx)
                            if fn=="get_Count" then return #gameMkbBindings end
                            if fn=="get_Item" then
                                local b=gameMkbBindings[idx+1]
                                return {call=function(____,f)
                                    if f=="get_Define" then return b.defId end
                                    if f=="get_Key" then
                                        return {
                                            get_size=function() return 1 end,
                                            get_element=function() return {call=function() return b.guid end} end,
                                        }
                                    end
                                end}
                            end
                        end,
                    }
                end
            end}
        end
    end,
}

sdk={
    PreHookResult={SKIP_ORIGINAL=1},
    get_managed_singleton=function(n)
        if n=="app.PlayerManager" then return pmObj end
        if n=="app.GameInputManager" then return gameInputMgr end
    end,
    typeof=function(n) return n end,
    to_managed_object=function(p) return p end,
    to_int64=function(v) return type(v)=="number" and v or 0 end,
    to_ptr=function(n) return n end,
    find_type_definition=function(name)
        if name=="app.cAttackParamPl" then
            return {get_fields=function() return {{get_name=function() return "_Attack" end},{get_name=function() return "_PartsRate" end},{get_name=function() return "_TearRate" end},{get_name=function() return "_Stun" end}} end}
        end
        return {
            get_fields=function() return staticFieldTables[name] or {} end,
            get_methods=function() return mockMethods[name] or {} end,
            get_method=function(_,mname)
                for _,m in ipairs(mockMethods[name] or {}) do
                    if m.mname==mname or m:get_name()==mname:match("^([^(]+)") then return m end
                end
                return nil
            end,
            get_field=function(_,fname)
                local k=name.."."..fname
                if enumVals[k]~=nil then return {get_data=function() return enumVals[k] end} end
                return nil
            end,
        }
    end,
    hook=function(m, pre, post)
        hooks[m.tname.."::"..m:get_name()]={pre=pre, post=post}
    end,
    create_resource=function(rtype, path)
        return {
            path=path,
            create_holder=function(self, htype)
                return {
                    path=path,
                    add_ref=function(h) return h end,
                    call=function(h,k) if k=="get_ResourcePath" then return h.path end end,
                }
            end,
        }
    end,
    create_instance=function(tname)
        if tname=="via.motion.DynamicMotionBank" then
            local obj={holder=nil, bankId=nil}
            function obj:add_ref() return self end
            function obj:get_address() return 4500 end
            function obj:call(k,v)
                if k=="set_MotionBank" then self.holder=v end
                if k=="get_MotionBank" then return self.holder end
            end
            return obj
        elseif tname=="app.cAttackParamPl" then
            local obj={_Attack=0,_PartsRate=1.0,_TearRate=1.0,_Stun=0.0, addr=8800}
            function obj:add_ref() return self end
            function obj:get_address() return self.addr end
            function obj:call() end
            function obj:get_field(k) return self[k] end
            function obj:set_field(k,v) self[k]=v end
            return obj
        end
        return {add_ref=function(s) return s end, call=function() end}
    end,
    set_native_field=function(o,td,k,v) if o then o[k]=v end end,
    get_native_field=function(o,td,k) return o and o[k] end,
}

ValueType={new=function(td) return {_Category=0,_Index=0} end}

reframework={
    is_drawing_ui=function() return menuOpen end,
    is_key_down=function(_,vk) return keyState[vk]==true end,
}

re={
    on_pre_application_entry=function(e,fn) preUpdateCb=fn end,
    on_application_entry=function(e,fn) updateCb=fn end,
    on_draw_ui=function(fn) drawUiCb=fn end,
    on_frame=function(fn) frameCb=fn end,
    on_script_reset=function(fn) resetCb=fn end,
}

d2d={
    register=function(i,p) d2dInitCb=i; d2dPaintCb=p end,
    Image={new=function(name) d2dImages=d2dImages+1; return {name=name} end},
    Font={new=function() return {} end},
    surface_size=function() return 1920,1080 end,
    image=function() d2dCalls=d2dCalls+1 end,
    text=function(_,s) d2dTexts[#d2dTexts+1]=s end,
}

local winBeginCount, winEndCount = 0, 0
imgui={
    tree_node=function() return false end,
    tree_pop=function() end,
    set_next_window_size=function() end,
    begin_window=function() winBeginCount=winBeginCount+1; return true end,
    end_window=function() winEndCount=winEndCount+1 end,
    button=function() return false end,
    same_line=function() end,
    separator=function() end,
    checkbox=function(_,v) return false, v end,
    combo=function(_,v) return false, v end,
    slider_float=function(_,v) return false, v end,
    text=function() end,
    text_colored=function() end,
}
draw={filled_rect=function() end, text=function() end}
'''


TESTS = r'''
local function tick(n, dt)
    dt=dt or 0.12
    for i=1,n do
        now=now+dt
        if preUpdateCb then preUpdateCb() end
        if updateCb then updateCb() end
        if frameCb then frameCb() end
        if mod.active_plugin and curBankId==mod.active_plugin.bank_id then motionFrame=motionFrame+1.0 end
    end
end

-- 1. Bootstrap reaches ready after >=1.5s and >=10 samples
assert(mod.startup.phase=="waiting_player" and not mod.alive)
tick(16, 0.12)
assert(mod.startup.phase=="ready" and mod.alive and mod.stats.ready, "bootstrap failed")
assert(mod.active_plugin and mod.active_plugin.wp_type==10 and mod.active_plugin.ready, "Wp10 not active")
assert(bankCount==7 and dynamicBanks[6].holder.path=="wb_boost/wp10/wb10_ex.motbank", "Wp10 bank not attached")

-- 2. D2D HUD initializes 75 sprites & paints Wp10 badge
d2dInitCb()
assert(d2dImages==75, "expected 75 D2D images, got "..tostring(d2dImages))
d2dPaintCb()
assert(d2dCalls==5, "expected 5 D2D image draws, got "..tostring(d2dCalls))

-- 3. Neutral Boost (G) activates Boost + plays wpEX10_00_000 (slot 0)
keyState[0x47]=true; tick(1, 0.016); keyState[0x47]=false; tick(1, 0.016)
assert(mod.boost.is_active(), "Boost did not activate on G")
assert(mod.boost.state.reserve==200, "Boost reserve did not decrement to 200")
assert(curBankId==9600 and curMotId==0 and mod.active_plugin.stats.gestures==1, "standing gesture did not play")

-- 4. Mid-combo seamless Boost during Tornado Slash (does NOT interrupt move!)
mod.boost.deactivate(false, "test_reset")
curBankId=20; curMotId=99; curActionShort="cBatonSpinSlashSuper"
keyState[0x47]=true; tick(1, 0.016); keyState[0x47]=false; tick(1, 0.016)
assert(mod.boost.is_active(), "Seamless Tornado Boost failed")
assert(curBankId==20, "Seamless Boost must NOT override Tornado Slash motion")

-- 5. Boosted Offset Spiral (Z) -> Offset Window + Damage Clone & Restore -> Kinsect Slash Combo (LMB)
curActionShort="cIdle"; motionFrame=0
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false; tick(1, 0.016)
assert(curBankId==9600 and curMotId==8 and mod.active_plugin.state.stage=="spiral", "Offset Spiral failed")
assert(mod.active_plugin.stats.spirals==1)
for _=1,12 do tick(1, 0.016) end -- advance into frames 10..48 offset window
local notifyHook=hooks["app.HitController::notifyHitProc"]
assert(notifyHook)
notifyHook.pre({})
assert(parryState==1 and mod.offset.triggers==1 and mod.active_plugin.stats.offsets==1, "Offset failed inside Spiral window")

-- Verify makeActualAttackParam clones without mutating base attack data
local baseAtk={_Attack=100,_PartsRate=1.0,_TearRate=1.0,_Stun=10.0, addr=8899}
function baseAtk:get_field(k) return self[k] end
function baseAtk:set_field(k,v) self[k]=v end
local hitObj={addr=8898, ["<AttackData>k__BackingField"]=baseAtk, ["<DamageAttackData>k__BackingField"]=baseAtk}
function hitObj:get_field(k) return self[k] end
function hitObj:set_field(k,v) self[k]=v end
local dmgHook=hooks["app.HunterCharacter::makeActualAttackParam"]
dmgHook.pre({[2]=hunterObj,[3]=hitObj})
assert(hitObj["<AttackData>k__BackingField"]~=baseAtk, "expected cloned attack param")
assert(hitObj["<AttackData>k__BackingField"]._Attack==135, "expected 1.35x Spiral MV -> 135, got "..tostring(hitObj["<AttackData>k__BackingField"]._Attack))
assert(baseAtk._Attack==100, "base AttackData must NOT be mutated!")

-- Chain LMB at frame >= 48 into Kinsect Slash Combo (ID 24) -> triggers multi-extract
motionFrame=50.0; keyState[0x01]=true; tick(1, 0.016); keyState[0x01]=false; tick(1, 0.016)
assert(curBankId==9600 and curMotId==24 and mod.active_plugin.state.stage=="kinsect_slash", "Kinsect Slash Combo chain failed")
assert(trippleExtraSet and mod.active_plugin.stats.multi_extracts>=1)

-- 6. 3-Extract + Boost Aerial Attack Speedup & Clean Reset
curBankId=20; curMotId=120; mod.active_plugin.state.stage=nil
tripleTimer=25.0; curActionShort="cSelfJump"; tick(1, 0.016)
assert(math.abs(motionSpeed-1.20)<0.001, "Expected 1.20x aerial speed with 3-Extract + Boost")
curActionShort="cIdle"; tick(1, 0.016)
assert(math.abs(motionSpeed-1.0)<0.001, "Expected motionSpeed restored to 1.0")

-- 7. Hot-swap to Wp03 cleanly detaches Wp10 Bank 9600 and short-circuits, then swap back reattaches
wpType=3; curActionShort="cIdle"; tick(1, 0.016)
assert(mod.active_plugin==nil, "expected nil plugin for unregistered Wp03")
assert(bankCount==6, "expected Wp10 Bank detached cleanly on weapon swap, got "..tostring(bankCount))
wpType=10; tick(1, 0.016)
assert(mod.active_plugin and mod.active_plugin.wp_type==10 and bankCount==7, "expected Wp10 reattached on swap back")

-- 8. Config save/load persistence & invalid key sanitization
mod.boost.deactivate(false, "cfg_test")
mod.boost.state.reserve=300
mod.cfg.boost_key=0x56 -- V
assert(mod.save_config(), "save_config failed")
mod.cfg.boost_key=0x47
assert(mod.load_config(), "load_config failed")
assert(mod.cfg.boost_key==0x56, "load_config did not restore boost_key=0x56")
savedFiles[mod.CONFIG_FILE].boost_key=9999
mod.load_config()
assert(mod.cfg.boost_key==0x47, "invalid key 9999 was not sanitized to 0x47")

-- 9. Interactive key capture (Esc cancel, capture V, release_required anti-leak latch)
menuOpen=true
mod.hotkey.begin("boost_key")
keyState[0x1B]=true -- Esc cancels without changing key
assert(not mod.hotkey.poll() and mod.hotkey.capture==nil and mod.cfg.boost_key==0x47, "Esc cancel failed")
keyState[0x1B]=false

mod.hotkey.begin("boost_key")
keyState[0x56]=true -- hold V while menu is open
assert(mod.hotkey.poll()==true, "hotkey.poll did not bind V")
assert(mod.cfg.boost_key==0x56 and mod.hotkey.release_required==true, "V bind or release_required latch missing")
menuOpen=false
tick(1, 0.016) -- closing menu while still holding V must NOT trigger Boost!
assert(not mod.boost.is_active(), "Held bound key leaked Boost trigger after closing menu!")
keyState[0x56]=false; tick(1, 0.016) -- releasing clears latch
assert(mod.hotkey.release_required==false, "release_required latch did not clear on release")
keyState[0x56]=true; tick(1, 0.016); keyState[0x56]=false; tick(1, 0.016)
assert(mod.boost.is_active(), "Rebound V key did not activate Boost")

-- 10. Internal conflict detection (driver_key == boost_key suppresses single-key Driver)
mod.boost.deactivate(false, "conflict_test")
mod.boost.state.reserve=300
curBankId=20; curMotId=0; curActionShort="cIdle"
mod.cfg.driver_key=0x56
assert(mod.hotkey.conflict("driver_key")=="boost_key", "expected driver_key conflict with boost_key")
keyState[0x56]=true; tick(1, 0.016); keyState[0x56]=false; tick(1, 0.016)
assert(mod.boost.is_active() and mod.active_plugin.state.stage=="gesture", "conflicting key should trigger Boost, not Driver")
mod.hotkey.reset_all()
assert(mod.cfg.boost_key==0x47 and mod.cfg.driver_key==0x5A, "reset_all failed")
tick(1, 0.016)
assert(mod.hotkey.release_required==false, "release_required should clear once keys are up")

-- 11. Beta KBM Driver chord: G + LMB + RMB triggers Offset Spiral (ID 8), NOT Boost gesture
mod.boost.deactivate(false, "chord_test")
mod.boost.state.reserve=300
curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
keyState[0x47]=true; keyState[0x01]=true; keyState[0x02]=true
tick(1, 0.016)
keyState[0x47]=false; keyState[0x01]=false; keyState[0x02]=false
tick(1, 0.016)
assert(mod.boost.is_active(), "Beta KBM chord did not activate Boost")
assert(curBankId==9600 and curMotId==8 and mod.active_plugin.state.stage=="spiral", "Beta KBM G+LMB+RMB chord failed to trigger Offset Spiral")

-- 12. Beta Gamepad chords: L3+R3 Boost -> RB+Y+B Offset Spiral -> Y Kinsect Slash Combo
mod.boost.deactivate(false, "pad_test")
mod.boost.state.reserve=300
curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
padState[28]=true; padState[12]=true -- L3 + R3
tick(1, 0.016)
padState[28]=false; padState[12]=false
tick(1, 0.016)
assert(mod.boost.is_active() and curBankId==9600 and curMotId==0, "Gamepad L3+R3 failed to trigger Neutral Boost")

curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
padState[10]=true; padState[0]=true; padState[1]=true -- RB + Y + B
tick(1, 0.016)
padState[10]=false; padState[0]=false; padState[1]=false
tick(1, 0.016)
assert(curBankId==9600 and curMotId==8 and mod.active_plugin.state.stage=="spiral", "Gamepad RB+Y+B failed to trigger Offset Spiral")

motionFrame=50.0; padState[0]=true; tick(1, 0.016); padState[0]=false; tick(1, 0.016)
assert(curBankId==9600 and curMotId==24 and mod.active_plugin.state.stage=="kinsect_slash", "Gamepad Y follow-up to Kinsect Slash Combo failed")

-- 14. Spiral Early Pre-Input (tap LMB at f=30 < 48, release, advance to f=48 -> fires Kinsect Slash)
mod.boost.state.reserve=300
curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false; tick(1, 0.016)
assert(curBankId==9600 and mod.active_plugin.state.stage=="spiral")
motionFrame=30.0
keyState[0x01]=true; tick(1, 0.016); keyState[0x01]=false
assert(mod.active_plugin.state.stage=="spiral", "Kinsect Slash must wait until f>=48")
motionFrame=48.0; tick(1, 0.016)
assert(curBankId==9600 and curMotId==24 and mod.active_plugin.state.stage=="kinsect_slash", "Early Spiral LMB pre-input failed to chain at f=48")

-- 15. Held-Key Anti-Leak: trigger Spiral via G+LMB+RMB and keep LMB+RMB held past f=52 -> must NOT leak!
curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
keyState[0x47]=true; keyState[0x01]=true; keyState[0x02]=true; tick(1, 0.016)
keyState[0x47]=false -- keep LMB+RMB held!
motionFrame=52.0; tick(1, 0.016)
assert(curBankId==9600 and curMotId==8 and mod.active_plugin.state.stage=="spiral", "Held activation chord leaked into Spiral follow-up!")
keyState[0x01]=false; keyState[0x02]=false; tick(1, 0.016) -- release clears held guard
keyState[0x01]=true; tick(1, 0.016); keyState[0x01]=false; tick(1, 0.016)
assert(curBankId==9600 and curMotId==24 and mod.active_plugin.state.stage=="kinsect_slash", "Fresh LMB after releasing chord did not chain")

-- 16. Latest-Input-Wins (LMB then RMB before f=48 -> Secondary follow-up) & Competing Dodge Override
curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false; tick(1, 0.016)
motionFrame=30.0; keyState[0x01]=true; tick(1, 0.016); keyState[0x01]=false
motionFrame=38.0; keyState[0x02]=true; tick(1, 0.016); keyState[0x02]=false
motionFrame=48.0; tick(1, 0.016)
assert(mod.active_plugin.state.stage==nil and (curActionShort=="cBatonSpinSlashSuper" or curActionShort=="cBatonFSlash"), "Latest RMB pre-input did not override earlier LMB")

-- Competing Dodge (Space) cancels earlier buffered Driver
curBankId=20; curActionShort="cSelfJump"; motionFrame=10.0
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false
assert(mod.input.peek()=="driver")
keyState[0x20]=true; tick(1, 0.016); keyState[0x20]=false
assert(mod.input.peek()==nil, "Competing Dodge (Space) did not cancel earlier Driver pre-input")

-- 17. Mid-Combo Cancel-Frame Gate: Tornado Slash (cBatonSpinSlashSuper) f=10 -> Z buffers until f>=26
curBankId=20; curActionShort="cBatonSpinSlashSuper"; motionFrame=10.0; tick(1, 0.016)
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false; tick(1, 0.016)
assert(curBankId==20 and mod.input.peek()=="driver", "Driver fired too early before Tornado Slash cancel frame 26")
motionFrame=26.0; tick(1, 0.016)
assert(curBankId==9600 and curMotId==8 and mod.active_plugin.state.stage=="spiral", "Buffered Driver did not fire at Tornado Slash cancel frame 26")

-- 18. Action-Enter Invalidation (damage cat=3) + Game-Native checkCommand Pre-Input
tick(1, 0.25) -- let self_request_until expire cleanly
curBankId=20; curActionShort="cSelfJump"; motionFrame=5.0; tick(1, 0.016)
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false
assert(mod.input.peek()=="driver")
local enterHook=hooks["app.HunterCharacter::doBaseActionEnter"]
assert(enterHook, "doBaseActionEnter hook missing")
enterHook.pre({[2]=hunterObj, [3]={_Category=3, _Index=5}})
assert(mod.input.peek()==nil, "doBaseActionEnter (damage cat=3) did not invalidate buffered Driver")

curActionShort="cIdle"; motionFrame=0; tick(1, 0.016)
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false; tick(1, 0.016)
assert(curBankId==9600 and mod.active_plugin.state.stage=="spiral")
motionFrame=50.0
nativeCmdState[100]=true -- native ATTACK_00 command buffered in CommandController
tick(1, 0.016)
nativeCmdState[100]=false
assert(curBankId==9600 and curMotId==24 and mod.stats.input.native_hits>=1, "Native checkCommand pre-input did not trigger Spiral follow-up")

-- 19. Smooth CrossFade + Smooth Curve Blending verified
assert(lastBlendArgs and lastBlendArgs.bf>=4.0 and lastBlendArgs.mode==1 and lastBlendArgs.curve==2, "Expected 6-arg CrossFade+Smooth blend")
assert(mod.stats.motion_player.blends>=1)

-- 20. Two-Phase Deferred Carrier Commit (no same-tick premature changeMotion before doEnter)
mod.motion_player.stop("test_reset", false)
curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
deferCarrier=true
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false
assert(curBankId==20 and mod.motion_player.pending~=nil and mod.stats.motion_player.deferred>=1, "Expected deferred carrier commit before doEnter")
curActionShort="cHoldAttackSuper"
enterHook.pre({[2]=hunterObj, [3]={_Category=0, _Index=3}})
assert(curBankId==9600 and curMotId==8 and mod.active_plugin.state.stage=="spiral" and mod.motion_player.pending==nil, "Deferred carrier did not commit on doBaseActionEnter")
deferCarrier=false
tick(1, 0.016)

-- 21. ActionRootTransRate Snapshot / Normalize / Exact Restore on completion
mod.motion_player.stop("test_reset", false)
mod.boost.state.reserve=300
curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
rootTransRate={x=1.6, y=1.0, z=1.8}
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false; tick(1, 0.016)
assert(math.abs(rootTransRate.x-1.0)<1e-4 and math.abs(rootTransRate.z-1.0)<1e-4, "ActionRootTransRate was not normalized during Spiral")
motionFrame=273.0; tick(1, 0.016)
assert(mod.active_plugin.state.stage==nil and math.abs(rootTransRate.x-1.6)<1e-4 and math.abs(rootTransRate.z-1.8)<1e-4, "ActionRootTransRate was not restored on completion")
assert(mod.stats.motion_player.root_restores>=1)

-- 22. 1-Frame Stale-Frame Guard blocks previous clip high frame after changeMotion
curBankId=20; curMotId=99; curActionShort="cIdle"; motionFrame=149.0
staleFrameOnChange=true
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false
assert(curBankId==9600 and mod.active_plugin.state.stage=="spiral", "Stale frame 149 prematurely ended Spiral")
assert(mod.stats.motion_player.stale_blocked>=1, "Expected stale frame counter > 0")
staleFrameOnChange=false; motionFrame=1.0; tick(1, 0.016)
assert(mod.active_plugin.state.stage=="spiral")

-- 23. External Damage Interruption restores ActionRootTransRate & Stowed Weapon Constraint Guard
mod.motion_player.stop("test_reset", false)
curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
rootTransRate={x=1.6, y=1.0, z=1.8}
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false; tick(1, 0.30)
assert(math.abs(rootTransRate.z-1.0)<1e-4)
enterHook.pre({[2]=hunterObj, [3]={_Category=3, _Index=5}}) -- damage hit interruption
assert(mod.active_plugin.state.stage==nil and math.abs(rootTransRate.x-1.6)<1e-4 and math.abs(rootTransRate.z-1.8)<1e-4, "Damage interrupt did not restore root rate")

mod.boost.deactivate(false, "stowed_test")
mod.boost.state.reserve=300
weaponDrawn=false; curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
keyState[0x47]=true; tick(1, 0.016); keyState[0x47]=false; tick(1, 0.016)
assert(curBankId==9600 and curMotId==4 and weaponObj.stopInterpCalls>=1, "Expected stowed gesture + forceStopHandToOffInterpolation")
local wvHook=hooks["app.Weapon::doWeaponVisualTrack"]
assert(wvHook and wvHook.pre({[2]=weaponObj})==sdk.PreHookResult.SKIP_ORIGINAL and mod.stats.motion_player.weapon_guards>=1, "Weapon visual track guard did not engage")

-- 24. Automatic Unused-Key Detection against GameInputManager & WB14 slots
assert(mod.hotkey.auto_detect_info and mod.hotkey.auto_detect_info.scanned_game==true, "Expected boot scan of GameInputManager")
mod.cfg.reset_key=0x75 -- occupy F6 with WB14 slot (while F8 & F7 are occupied by GameInputManager)
local picked,info=mod.hotkey.auto_detect_ui_key(true)
assert(picked==0x78 and mod.cfg.ui_toggle_key==0x78, "Expected auto-detect to skip game F8/F7 & WB14 F6 -> F9 (0x78), got "..tostring(picked))
assert(info.scanned_game and info.game_keys_count==2)

-- 25. Standalone Tabbed ImGui Settings Window Open/Render/Combat-Suspend/Esc-Close
mod.boost.deactivate(false, "ui_test")
mod.boost.state.reserve=300
assert(not mod.ui.window_open)
keyState[0x78]=true; tick(1, 0.016); keyState[0x78]=false; tick(1, 0.016) -- press auto-detected F9
assert(mod.ui.window_open==true, "Pressing auto-detected F9 did not open standalone settings UI")

-- While standalone UI is open, combat key G must NOT activate Boost
keyState[0x47]=true; tick(1, 0.016); keyState[0x47]=false; tick(1, 0.016)
assert(not mod.boost.is_active(), "Combat hotkey G leaked while standalone settings UI was open")

-- Render all 5 tabs and verify begin_window == end_window balance
for tabIdx=1,5 do
    mod.ui.tab=tabIdx
    mod.draw_standalone_ui()
end
assert(winBeginCount==winEndCount and winBeginCount>=5, "ImGui begin_window/end_window mismatch")

-- Esc closes standalone window cleanly
keyState[0x1B]=true; tick(1, 0.016); keyState[0x1B]=false; tick(1, 0.016)
assert(mod.ui.window_open==false, "Esc did not close standalone settings UI")

-- 26. Interactive rebinding of ui_toggle_key to F10 (0x79) inside open window without closing mid-capture
keyState[0x78]=true; tick(1, 0.016); keyState[0x78]=false; tick(1, 0.016)
assert(mod.ui.window_open==true)
mod.hotkey.begin("ui_toggle_key")
keyState[0x79]=true
assert(mod.hotkey.poll()==true and mod.cfg.ui_toggle_key==0x79 and mod.cfg.ui_key_auto==false, "ui_toggle_key rebind to F10 failed")
assert(mod.ui.window_open==true)
tick(1, 0.016) -- still holding F10 right after capture must NOT immediately toggle window closed!
assert(mod.ui.window_open==true, "Held F10 closed standalone UI immediately after capture")
keyState[0x79]=false; tick(1, 0.016)
assert(mod.ui.window_open==true)
keyState[0x79]=true; tick(1, 0.016); keyState[0x79]=false; tick(1, 0.016)
assert(mod.ui.window_open==false, "Rebound F10 did not toggle standalone window closed")

-- 27. Beta Space / Dodge Chord Delay Tests (28-31)
local function evalCmd(cmdId, nativeBool)
    local cmdHook=hooks["app.PlayerUtil::checkCommandResult"]
    assert(cmdHook, "checkCommandResult hook missing")
    local workObj={call=function(_,k) if k=="get_Character" then return hunterObj end end}
    cmdHook.pre({[2]=workObj, [3]=0, [4]=cmdId})
    local r=cmdHook.post(nativeBool and 1 or 0)
    return r==1 or r==true
end

-- 28. Space -> 30ms late R (ATTACK_SP) upgrades to DODGE_ATTACK_03 / ATTACK_SP_02 and blocks early dodge
weaponDrawn=true; wpType=10; mod.dodge_delay.clear(); tick(1, 0.016)
keyState[0x20]=true; tick(1, 0.016)
assert(mod.dodge_delay.state and mod.dodge_delay.state.mode=="delaying", "Expected Space delay window to start")
assert(evalCmd(103, true)==false and mod.stats.dodge_delay.blocked_early_dodge>=1, "Expected early DODGE suppressed during delay")
padState[2]=true; tick(1, 0.030) -- 30ms later press ATTACK_SP (< 60ms)
assert(mod.dodge_delay.state and mod.dodge_delay.state.mode=="chord" and mod.dodge_delay.state.partner=="special", "Expected upgrade to special chord")
assert(evalCmd(103, true)==false and evalCmd(110, false)==true and evalCmd(111, false)==true, "Expected DODGE_ATTACK_03 & ATTACK_SP_02 forced true")
assert(mod.stats.dodge_delay.chord_upgraded>=1)
enterHook.pre({[2]=hunterObj, [3]={_Category=2, _Index=1}})
assert(mod.dodge_delay.state==nil, "Expected chord state cleared on action entry")
keyState[0x20]=false; padState[2]=false; tick(1, 0.016)

-- 29. Quick Space Tap -> Delay Expires -> Fallback Dodge executes even after release
keyState[0x20]=true; tick(1, 0.016); keyState[0x20]=false
tick(1, 0.016) -- 16ms elapsed (< 60ms)
assert(mod.dodge_delay.state and mod.dodge_delay.state.mode=="delaying" and evalCmd(103, true)==false, "Should still delay before 60ms")
tick(1, 0.045) -- 61ms elapsed (>= 60ms)
assert(mod.dodge_delay.state and mod.dodge_delay.state.mode=="fallback_dodge", "Expected fallback_dodge after 60ms")
assert(evalCmd(103, false)==true and mod.stats.dodge_delay.fallback_dodges>=1, "Expected fallback DODGE command true")
enterHook.pre({[2]=hunterObj, [3]={_Category=2, _Index=1}})
assert(mod.dodge_delay.state==nil and evalCmd(103, false)==false, "Fallback dodge did not clear cleanly on enter")

-- 30. ATTACK_SP already held before Space -> zero delay
padState[2]=true; tick(1, 0.016)
keyState[0x20]=true; tick(1, 0.016)
assert(mod.dodge_delay.state==nil, "Should not delay Space when ATTACK_SP is already held")
keyState[0x20]=false; padState[2]=false; tick(1, 0.016)

-- 31. Scope Filtering: Wp10 & Wp03 enabled in Scope 1, Wp04 disabled in Scope 1, enabled in Scope 2
wpType=3; curActionShort="cIdle"; tick(1, 0.016) -- Long Sword (unregistered plugin)
assert(mod.active_plugin==nil and mod.dodge_delay.is_active_for_weapon()==true, "Expected Space delay active on Wp03")
keyState[0x20]=true; tick(1, 0.016); keyState[0x20]=false
assert(mod.dodge_delay.state and mod.dodge_delay.state.mode=="delaying" and evalCmd(103, true)==false, "Expected L0 dodge delay active on Wp03 without plugin")
wpType=4; tick(1, 0.016) -- Hammer
assert(mod.dodge_delay.is_active_for_weapon()==false and mod.dodge_delay.state==nil, "Hammer should be excluded in Scope 1")
mod.cfg.dodge_delay_scope=2
assert(mod.dodge_delay.is_active_for_weapon()==true, "Hammer should be enabled in All Weapons Scope 2")
mod.cfg.dodge_delay_scope=1; wpType=10; tick(1, 0.016)

-- 32. Clean shutdown closes UI, unregisters instance, and detaches all banks
mod.ui.open()
mod.shutdown()
assert(not mod.alive and not mod.ui.window_open and bankCount==6)
assert(_G.WildsBracer_Instances==nil or _G.WildsBracer_Instances[mod.GLOBAL_KEY]==nil)
'''


def main():
    stage_wp10()
    res = build_target(None, True, True)
    targets = list(sorted(WEAPON_REGISTRY.keys())) + ["all"]

    for key in targets:
        weapons = list(sorted(WEAPON_REGISTRY.keys())) if key == "all" else [key]
        src = assemble_lua(weapons, key, f"WildsBracer_Test_{key}")
        assert f"VERSION='{VERSION}'" in src
        chunk = MOCK_HEADER + "\nlocal mod=(function()\n" + src + "\nend)()\n" + TESTS
        _run_lua(chunk, f"wb14-{key}-lua51")
        LuaRuntime().execute(chunk)
        print(f"PASS {key}: Lua 5.1 & Lua 5.4 full L0+{weapons}+D2D+UI v{VERSION} test suite OK")

        zpath = Path(res[key]["zip"])
        with zipfile.ZipFile(zpath, "r") as z:
            assert z.testzip() is None
            names = set(z.namelist())
            assert "natives/stm/wb_boost/wp10/wb10_ex.motbank.4" in names
            assert "natives/stm/wb_boost/wp10/wb10_ex.motlist.992" in names
            assert "reframework/images/WB14/cap.png" in names
            parsed = parse_motbank_v4(z.read("natives/stm/wb_boost/wp10/wb10_ex.motbank.4"))
            assert parsed["entries"][0]["bank_id"] == 9600

    # Verify trimmed reference mods
    trim_rep = json.loads((DIST_DIR / "trim_report.json").read_text(encoding="utf-8"))
    for mod_key in ("long_sword", "charge_blade"):
        zp = Path(trim_rep[mod_key]["output"])
        assert zp.is_file()
        with zipfile.ZipFile(zp, "r") as z:
            assert z.testzip() is None
            if mod_key == "long_sword":
                for n in z.namelist():
                    assert "ls_radiance_v23" not in n and "ls_radiance_v37" not in n and "ls_gesture_v1" not in n
    print("ALL WB14 BUILDS, TRIMMED REF ZIPS, AND LUA 5.1/5.4 TESTS PASSED!")


if __name__ == "__main__":
    main()
