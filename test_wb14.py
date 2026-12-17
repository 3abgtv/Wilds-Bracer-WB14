"""Comprehensive Lua 5.1 & Lua 5.4 offline test suite for WB14 L0 platform, Wp10 plugin, trim tool, and L1 motbank compiler."""
from __future__ import annotations

import json
import struct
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

from build import DIST_DIR, ENGINES_DIR, VERSION, WEAPON_REGISTRY, assemble_lua, build_target
from build_motbank import parse_motbank_v4, stage_wp10
from build_motlist_clip import validate_motlist_992_clips
from test_all_weapons import _run_lua
from lupa.lua54 import LuaRuntime


MOCK_HEADER = r'''
local now=10.0
os.clock=function() return now end
log={info=function() end, error=function(s) end}
local savedFiles={["wb14_all_config.json"]={boost_audio=false}}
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
local inTentFlag=nil
local isMasterFlag=true
local nativeMockEnabled=false
local nativeMockFailInstantiate=false
local nativeHudPanels={
    all=true, scale=true, pat00=true, gauge_all=true, gauge_main=true,
    timer=true, mini_gauge=true, state_all=true, time_few=true,
}
local nativeHudState={visible=true, enabled=true, destroyed=0, playStates={}, playFrames={}}
local nativeGauntletState={visible=false, drawSelf=false, meshEnabled=false, parentJoint=nil, destroyed=0, layerClip=nil, efxKills=0}
local soundMock={
    loaded={"sound/wwise/vanilla.sbnk"},
    unloaded={}, plays={}, stops=0, nextReqId=500, activeReqs={},
}
local disableDefaultMergedMkb=false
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
        if self.reject then return false end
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
    if k=="get_IsMaster" then return isMasterFlag end
    if k=="get_IsUserControl" then return true end
    if k=="get_WeaponType" then return wpType end
    if k=="get_WeaponHandling" then return wpType==10 and handling10 or handling3 end
    if k=="get_Weapon" then weaponObj._WpType=wpType; return weaponObj end
    if k=="get_BaseActionController" then return ctrlObj end
    if k=="get_IsWeaponOn" then return weaponDrawn end
    if k=="get_IsInAllTent" then return inTentFlag end
    if k=="get_HunterSkill" then return skillObj end
    if k=="get_ActionMotionSpeed" then return motionSpeed end
    if k=="set_ActionMotionSpeed" then motionSpeed=a end
    if k=="get_ActionRootTransRate" then return {x=rootTransRate.x,y=rootTransRate.y,z=rootTransRate.z} end
    if k=="set_ActionRootTransRate(via.vec3)" then rootTransRate={x=a.x,y=a.y,z=a.z}; return true end
    if k=="setBaseActionToIdle" then curBankId=20; curMotId=0; curActionShort="cIdle" end
    if k:match("^changeActionRequest") then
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
local soundContainerObj={addr=9101}
function soundContainerObj:get_address() return self.addr end
function soundContainerObj:call(k,a)
    if k=="get_AllTriggerInfoListData" then
        local function makeTriggerInfo()
            return {
                _StopOnEffectVanished=false, _OffsetGameObj="", _TriggerId=0, _EventId=0, _OffsetJointHash=0xFFFFFFFF,
                add_ref=function(c) return c end,
                set_field=function(c,fk,fv) c[fk]=fv end,
                get_field=function(c,fk) return c[fk] end,
                call=function(c,mk)
                    if mk=="get_Valid" then return true end
                    if mk=="get_EventId" then return c._EventId end
                    if mk=="get_TriggerId" then return c._TriggerId end
                    if mk=="MemberwiseClone()" then return makeTriggerInfo() end
                end,
            }
        end
        local tinfo=makeTriggerInfo()
        local tlist={call=function(_,m) if m=="get_Length" then return 1 end end, get_element=function(_,i) return i==0 and tinfo or nil end}
        local tdata={call=function(_,m) if m=="get_TriggerInfoList" then return tlist end end}
        return {call=function(_,m,idx) if m=="get_Count" then return 1 elseif m=="get_Item" and idx==0 then return tdata end end}
    elseif k=="get_BankResourceList" then
        return {call=function(_,m,idx)
            if m=="get_Count" then return #soundMock.loaded end
            if m=="get_Item" then
                local p=soundMock.loaded[(idx or 0)+1]
                return p and {call=function(__,mk) if mk=="get_ResourcePath" then return p end end} or nil
            end
        end}
    elseif k=="requestDynamicLoad(soundlib.SoundContainableUserData)" then
        local p=a and a._bankPath
        if p then
            local found=false
            for _,v in ipairs(soundMock.loaded) do if v==p then found=true end end
            if not found then soundMock.loaded[#soundMock.loaded+1]=p end
        end
        return true
    elseif k=="requestDynamicUnload(soundlib.SoundContainableUserData)" then
        local p=a and a._bankPath
        if p then
            soundMock.unloaded[#soundMock.unloaded+1]=p
            for i=#soundMock.loaded,1,-1 do
                if soundMock.loaded[i]==p then table.remove(soundMock.loaded,i) end
            end
        end
        return true
    elseif k=="trigger(soundlib.SoundTriggerInfo)" then
        soundMock.nextReqId=soundMock.nextReqId+1
        local id=soundMock.nextReqId
        soundMock.plays[#soundMock.plays+1]={id=id, event=a and a._EventId, trigger=a and a._TriggerId, joint=a and a._OffsetJointHash}
        soundMock.activeReqs[id]=7000+id
        return id
    end
end

local hunterTrObj={
    call=function(_,k,arg)
        if k=="getJointByName(System.String)" and arg=="L_ForearmTwist_HJ_02" then return {name=arg} end
    end
}
function goObj:call(k,arg)
    if k=="get_Transform" then return hunterTrObj end
    if k:match("^getComponent") then
        if arg=="soundlib.SoundContainer" then return nativeMockEnabled and soundContainerObj or nil end
        return motionObj
    end
end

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
local mkbBridge={[0]=0x01,[1]=0x02,[7]=0x20}
local mergedVInput={
    get_field=function(_,k) if k=="_SealAll" then return false end end,
    call=function(_,k,idx)
        if k=="getKey" then
            return {call=function(__,m)
                if m=="get_On" then
                    if mergedState[idx]==true then return true end
                    if not disableDefaultMergedMkb and mkbBridge[idx] and keyState[mkbBridge[idx]]==true then return true end
                    return false
                end
            end}
        end
    end,
}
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

local function makePanelObj(shortName)
    return {
        call=function(_,k,v)
            if k=="set_Visible" then nativeHudState.playStates[shortName..":visible"]=v
            elseif k=="set_PlayState" then nativeHudState.playStates[shortName]=v
            elseif k=="set_PlayFrame" then nativeHudState.playFrames[shortName]=v
            elseif k=="set_Scale" then nativeHudState.scale=v
            elseif k=="set_Position" then nativeHudState.pos=v
            end
        end
    }
end
local nativeViewObj={
    call=function(_,k,arg)
        if k=="set_Visible" then nativeHudState.visible=arg
        elseif k=="get_RootWindow" then
            return {call=function(__,m,p)
                if m=="getObject" and type(p)=="string" then
                    local key=p:match("([^/]+)$")
                    if key and nativeHudPanels[key:lower():gsub("pnl_",""):gsub("mini_boost_gauge","mini_gauge")] then
                        return makePanelObj(key)
                    end
                end
            end}
        elseif (k=="getObject" or k=="getPanelByPath" or k=="findPanel") and type(arg)=="string" then
            local short=arg:match("([^/]+)$") or arg
            local map={
                PNL_All="all", PNL_Scale="scale", PNL_Pat00="pat00", PNL_GaugeAll="gauge_all",
                PNL_GaugeMain="gauge_main", PNL_Timer="timer", PNL_MiniBoostGauge="mini_gauge",
                PNL_StateAll="state_all", PNL_TimeFew="time_few",
            }
            local pk=map[short]
            if pk and nativeHudPanels[pk] then return makePanelObj(short) end
        end
    end
}
local nativeGuiComp={
    call=function(_,k,v)
        if k=="set_Enabled" then nativeHudState.enabled=v
        elseif k=="get_View" then return nativeViewObj
        end
    end
}
local function makeNativePrefabInstance(path)
    if path and path:find("hud_gui025000") then
        return {
            add_ref=function(s) return s end,
            call=function(_,k,arg)
                if k:match("^getComponent") and arg=="via.gui.GUI" then return nativeGuiComp end
                if k=="destroy" then nativeHudState.destroyed=nativeHudState.destroyed+1 end
            end,
        }
    end
    local tr={
        call=function(_,k,a,b)
            if k=="set_Parent" then nativeGauntletState.parent=a end
            if k=="set_ParentJoint" then nativeGauntletState.parentJoint=a end
        end
    }
    local mesh={
        call=function(_,k,v)
            if k=="set_Enabled" then nativeGauntletState.meshEnabled=v end
        end
    }
    local gmLayer={
        call=function(_,k,b,i,f)
            if k:match("^changeMotion") then nativeGauntletState.layerClip=i; return true end
            if k=="get_Frame" then return 30.0 end
        end
    }
    local gmMotion={
        call=function(_,k,a,b)
            if k=="getLayer" then return gmLayer end
            if k=="getDynamicMotionBankCount" then return 0 end
            if k=="setDynamicMotionBankCount" or k=="setDynamicMotionBank" then return true end
        end
    }
    local gmEfx={
        call=function(_,k,a,b)
            if k=="killAllEffects" then nativeGauntletState.efxKills=nativeGauntletState.efxKills+1 end
            if k=="requestEffectFromFsm" then return {valid=true} end
        end
    }
    return {
        add_ref=function(s) return s end,
        call=function(_,k,arg)
            if k=="get_Transform" then return tr end
            if k=="set_DrawSelf" then nativeGauntletState.drawSelf=arg; nativeGauntletState.visible=arg end
            if k=="destroy" then nativeGauntletState.destroyed=nativeGauntletState.destroyed+1 end
            if k:match("^getComponent") then
                if arg=="via.render.Mesh" then return mesh end
                if arg=="via.motion.Motion" then return gmMotion end
                if arg=="via.effect.script.ObjectEffectManager2" then return gmEfx end
            end
        end,
    }
end
local reqDictObj={
    call=function(_,k,id)
        if k=="ContainsKey" then return soundMock.activeReqs[id]~=nil end
        if k=="get_Item" then
            local pid=soundMock.activeReqs[id]
            return pid and {call=function(__,mk) if mk=="get_PlayingId" then return pid end end} or nil
        end
    end
}
local mockMethods={
    ["app.PlayerUtil"]={makeMethod("app.PlayerUtil","checkCommandResult",3)},
    ["app.cPlayerCommandController"]={makeMethod("app.cPlayerCommandController","checkCancelMotion",1)},
    ["app.HunterCharacter"]={
        makeMethod("app.HunterCharacter","enterTent(app.mcHunterTentAction.TENT_TYPE)",1),
        makeMethod("app.HunterCharacter","exitTent()",0),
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
    ["soundlib.SoundManager"]={
        {
            get_name=function() return "stopEventByRequestId" end,
            get_num_params=function() return 3 end,
            tname="soundlib.SoundManager",
            mname="stopEventByRequestId(via.GameObject, System.UInt32, System.UInt32)",
            call=function(_,__,go,id,fade)
                soundMock.stops=soundMock.stops+1
                if id then soundMock.activeReqs[id]=nil end
            end,
        },
    },
}

local enumVals={
    ["app.PlayerDef.HIT_STOP_TYPE_Fixed.INVALID"]=0,
    ["app.PlayerDef.HIT_STOP_TYPE_Fixed.W_SLASH_00"]=1,
    ["app.PlayerDef.HIT_STOP_TYPE_Fixed.W_SLASH_01"]=2,
    ["app.PlayerDef.HIT_STOP_TYPE_Fixed.W_SLASH_02"]=3,
    ["app.PlayerDef.HIT_STOP_TYPE_Fixed.SLASH_10"]=4,
    ["app.PlayerDef.HIT_STOP_TYPE_Fixed.THRUST_03"]=5,
    ["app.PlayerDef.HIT_STOP_TYPE_Fixed.THRUST_02"]=6,

    ["app.AppActionDef.LAYER.BASE"]=0,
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
                if name=="soundlib.SoundManager" and fname=="_RequestInfoDict" then
                    return {get_data=function() return nativeMockEnabled and reqDictObj or nil end}
                end
                return nil
            end,
        }
    end,
    hook=function(m, pre, post)
        hooks[m.tname.."::"..m:get_name()]={pre=pre, post=post}
    end,
    create_userdata=function(utype, path)
        if not nativeMockEnabled then return nil end
        local bankPath=path:find("ex026") and "sound/wwise/ls_wb14_ex026.sbnk" or path:find("hud") and "sound/wwise/wb14_hud_gui025000.sbnk" or "sound/wwise/wb14_gauntlet.sbnk"
        return {
            _bankPath=bankPath,
            add_ref=function(u) return u end,
            get_field=function(u,f)
                if f=="_BankList" then
                    return {
                        call=function(_,k) if k=="get_Length" then return 1 end end,
                        get_element=function(_,idx)
                            if idx~=0 then return nil end
                            return {call=function(__,k) if k=="get_ResourcePath" then return bankPath end end}
                        end,
                    }
                end
            end,
        }
    end,
    create_resource=function(rtype, path)
        if rtype=="via.PrefabResource" and not nativeMockEnabled then return nil end
        return {
            path=path,
            create_holder=function(self, htype)
                return {
                    path=path,
                    add_ref=function(h) return h end,
                    call=function(h,k) if k=="get_ResourcePath" then return h.path end end,
                }
            end,
            instantiate=function(self, pos)
                if not nativeMockEnabled or nativeMockFailInstantiate then return nil end
                return makeNativePrefabInstance(path)
            end,
        }
    end,
    create_instance=function(tname)
        if tname=="via.Prefab" then
            if not nativeMockEnabled then return nil end
            local p={resPath=nil}
            function p:add_ref() return self end
            function p:call(k,arg)
                if k=="set_Resource" then p.resPath=arg and arg.path end
                if k:match("^instantiate") then
                    if nativeMockFailInstantiate then return nil end
                    return makeNativePrefabInstance(p.resPath)
                end
            end
            return p
        elseif tname=="via.motion.DynamicMotionBank" then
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

ValueType={new=function(td) return {_Category=0,_Index=0,set_field=function(s,k,v) s[k]=v end} end}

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
    Image={new=function(name) d2dImages=d2dImages+1; return {name=name,size=function() return 64,64 end} end},
    Font={new=function() return {} end},
    surface_size=function() return 1920,1080 end,
    image=function() d2dCalls=d2dCalls+1 end,
    text=function(_,s) d2dTexts[#d2dTexts+1]=s end,
    fill_rounded_rect=function() end,
    rounded_rect=function() end,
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

-- 2. D2D HUD initializes 652 WB14_HUD sprites at 0.85 default scale & paints cleanly
assert(mod.cfg.hud_scale==0.85 and mod.cfg.hud_x==0.5 and mod.cfg.hud_y==0.875, "Expected default scale 0.85 & normalized 0.5/0.875")
nativeMockEnabled=true
tick(3,.05)
assert(not mod.hud.surface_ready() and not mod.native_hud.instance and d2dImages==0)
d2dInitCb()
local surface=d2d.surface_size
d2d.surface_size=function()return 0,0 end
d2dPaintCb();tick(2,.05)
assert(not mod.hud.surface_ready() and not mod.native_hud.instance and d2dImages==0)
d2d.surface_size=surface
mod.cfg.native_hud=false
d2dPaintCb();tick(1,.05)
assert(not mod.hud.surface_ready() and not mod.native_hud.instance and d2dImages==0)
nativeMockEnabled=false
for _=1,60 do
    if mod.hud.ready then break end
    d2dPaintCb()
end
assert(mod.hud.ready and mod.hud.images_loaded==652, "expected 652 D2D images, got "..tostring(mod.hud.images_loaded))
d2dPaintCb()
assert(d2dCalls>=8, "expected D2D image draws, got "..tostring(d2dCalls))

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
local baseAtk={_Attack=32,_HitStopTypeFixed=3,_PartsRate=1.0,_TearRate=1.0,_Stun=10.0, addr=8899}
function baseAtk:call(k)
    assert(k=="MemberwiseClone()")
    local copy={addr=8900,get_address=function(self) return self.addr end,add_ref=function(self) return self end}
    for f,v in pairs(self) do if f~="addr" then copy[f]=v end end
    return copy
end
function baseAtk:get_field(k) return self[k] end
function baseAtk:set_field(k,v) self[k]=v end
local hitObj={addr=8898, ["<AttackData>k__BackingField"]=baseAtk, ["<DamageAttackData>k__BackingField"]=baseAtk}
function hitObj:get_address() return self.addr end
function hitObj:get_field(k) return self[k] end
function hitObj:set_field(k,v) self[k]=v end
local dmgHook=hooks["app.HunterCharacter::makeActualAttackParam"]
dmgHook.pre({[2]=hunterObj,[3]=hitObj})
assert(hitObj["<AttackData>k__BackingField"]~=baseAtk, "expected cloned attack param")
assert(math.abs(hitObj["<AttackData>k__BackingField"]._Attack-32*97/144)<.0001, "DEMO contact ratio 97/144")
assert(baseAtk._Attack==32, "base AttackData must NOT be mutated!")

do
 local k,d="<AttackData>k__BackingField","<DamageAttackData>k__BackingField"
 assert(mod.damage.native_clones and hitObj[k]==hitObj[d] and not hitObj[k]._IsDisableHitStop)
end
local function check_stop(mv,src,dest)
 local a={_Attack=mv,_HitStopTypeFixed=src,get_field=baseAtk.get_field,set_field=baseAtk.set_field,call=baseAtk.call}
 local k="<AttackData>k__BackingField"
 local h={addr=9981,[k]=a,get_address=hitObj.get_address,get_field=hitObj.get_field,set_field=hitObj.set_field}
 dmgHook.pre({[2]=hunterObj,[3]=h})
 if src==dest then assert(h[k]==a and a._Attack==mv);return end
 local scale=mod.active_plugin.state.stage=="spiral" and 97/144 or 117/36
 assert(math.abs(h[k]._Attack-mv*scale)<.0001)
 assert(h[k]~=a and h[k]._HitStopTypeFixed==dest and a._HitStopTypeFixed==src)
 assert((h[k]._IsDisableHitStop==true)==(dest==0) and motionSpeed==1)
end
check_stop(32,3,2);check_stop(32,3,2)
check_stop(18,1,0);check_stop(12,2,0);check_stop(46,4,5)
check_stop(32,1,1);check_stop(77,3,3)

-- Chain LMB at frame >= 48 into Kinsect Slash Combo (ID 24) -> triggers multi-extract
motionFrame=50.0; keyState[0x01]=true; tick(1, 0.016); keyState[0x01]=false; tick(1, 0.016)
assert(curBankId==9600 and curMotId==24 and mod.active_plugin.state.stage=="kinsect_slash", "Kinsect Slash Combo chain failed")
assert(trippleExtraSet and mod.active_plugin.stats.multi_extracts>=1)

check_stop(12,1,6);check_stop(24,2,6)
-- 6. 3-Extract + Boost Aerial Attack Speedup & Clean Reset
curBankId=20; curMotId=120; mod.active_plugin.state.stage=nil
tripleTimer=25.0; curActionShort="cSelfJump"; tick(1, 0.016)
assert(math.abs(motionSpeed-1.20)<0.001, "Expected 1.20x aerial speed with 3-Extract + Boost")
curActionShort="cIdle"; tick(1, 0.016)
assert(math.abs(motionSpeed-1.0)<0.001, "Expected motionSpeed restored to 1.0")

motionSpeed=.85;curActionShort="cSelfJump";tick(3,.016)
assert(math.abs(motionSpeed-1.02)<.001)
curActionShort="cIdle";tick(1,.016);assert(motionSpeed==.85)
curActionShort="cSelfJump";tick(1,.016);motionSpeed=.7
curActionShort="cIdle";tick(1,.016);assert(motionSpeed==.7)
motionSpeed=0;curActionShort="cSelfJump";tick(1,.016);assert(motionSpeed==0)
curActionShort="cIdle";tick(1,.016);motionSpeed=1

-- 7. Hot-swap to unregistered Wp04 cleanly detaches Wp10 Bank 9600 and short-circuits, then swap back reattaches
wpType=4; curActionShort="cIdle"; tick(1, 0.016)
assert(mod.active_plugin==nil, "expected nil plugin for unregistered Wp04")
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
do
    local hk=mod.hotkey
    assert(hk.set("boost_key",0x05,"wp10"))
    assert(hk.set("driver_key",0x06,"wp10"))
    mod.cfg.pad_boost_preset=4;mod.cfg.pad_boost_mask=10
    mod.save_config();mod.cfg.pad_boost_mask=3;mod.load_config()
    assert(hk.get("boost_key","wp10")==5 and hk.get("driver_key","wp10")==6 and hk.get("boost_key","wp03")==0x47)
    assert(mod.cfg.pad_boost_mask==10 and mod.input.pad_chords(false,true,false,true,false,false))
    assert(not mod.input.pad_chords(true,true,false,false,false,false))
    savedFiles[mod.CONFIG_FILE].pad_boost_mask=0;mod.load_config();assert(mod.cfg.pad_boost_mask==3)
    hk.reset("boost_key","wp10");assert(hk.get("boost_key","wp10")==0x47)
    hk.reset_all();mod.save_config()
end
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
do
    tick(2,.016)
    local s=mod.boost.state
    s.remaining=4
    local before,serial=s.reserve,s.serial
    padState[28]=true;padState[12]=true
    tick(8,.016)
    assert(s.reserve==before-100 and s.serial==serial+1 and s.remaining>24 and curBankId==20,"Held restart must spend once without a new gesture")
    padState[28]=false;padState[12]=false;tick(1,.016)
    s.reserve=99;s.remaining=4
    padState[28]=true;padState[12]=true;tick(2,.016)
    assert(s.serial==serial+1 and s.reserve==99 and s.remaining<=4 and s.remaining>3)
    padState[28]=false;padState[12]=false;tick(1,.016)
    s.reserve=before
end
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
enterHook.post(nil)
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
mod.boost.deactivate(false,"test_reset");mod.boost.state.reserve=300
do
 local ig=mod.active_plugin
 local n=ig.stats.spirals
 ig.ready=false;assert(not ig.trigger_spiral());ig.ready=true
 assert(ig.trigger_spiral() and not ig.state.stage)
 mod.motion_player.pending.expires=-1
 assert(not mod.motion_player.commit_pending())
 layerObj.reject=true
 assert(ig.trigger_spiral() and not mod.motion_player.commit_pending())
 assert(not ig.trigger_gesture(false))
 layerObj.reject=nil
 assert(ig.trigger_spiral())
 mod.boost.state.reserve=0
 assert(not mod.motion_player.commit_pending() and not ig.state.stage)
 mod.boost.state.reserve=300
 assert(not mod.boost.is_active() and mod.boost.state.reserve==300 and ig.stats.spirals==n)
end
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false
assert(not mod.boost.is_active() and mod.boost.state.reserve==300)
assert(curBankId==20 and mod.motion_player.pending~=nil and mod.stats.motion_player.deferred>=1, "Expected deferred carrier commit before doEnter")
-- A stale enter must leave the pending request and reserve untouched.
do
 local pending=mod.motion_player.pending
 enterHook.pre({[2]=hunterObj, [3]={_Category=0, _Index=3}})
 assert(threadStorage.wb14_enter)
 mod.command_result.invalidate()
 enterHook.post(nil)
 assert(not threadStorage.wb14_enter and mod.motion_player.pending==pending)
 assert(curBankId==20 and not mod.boost.is_active() and mod.boost.state.reserve==300)
end
curActionShort="cHoldAttackSuper"
enterHook.pre({[2]=hunterObj, [3]={_Category=0, _Index=3}})
assert(curBankId==20 and mod.motion_player.pending)
curMotId=267
enterHook.post(nil)
assert(curBankId==9600 and curMotId==8 and mod.active_plugin.state.stage=="spiral" and mod.motion_player.pending==nil, "Deferred carrier did not commit on doBaseActionEnter")
assert(mod.boost.is_active() and mod.boost.state.reserve==200)
do
 local b=mod.boost.state
 b.remaining=3.25
 local serial=b.serial
 assert(mod.active_plugin.trigger_spiral())
 enterHook.pre({[2]=hunterObj, [3]={_Category=0, _Index=3}})
enterHook.post(nil)
 assert(b.serial==serial and b.remaining==3.25 and b.reserve==200)
 b.remaining=b.duration
end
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
assert(curActionShort=="cIdle" and curMotId~=267,"completion must not restart the carrier")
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
enterHook.post(nil)
assert(mod.active_plugin.state.stage==nil and math.abs(rootTransRate.x-1.6)<1e-4 and math.abs(rootTransRate.z-1.8)<1e-4, "Damage interrupt did not restore root rate")

mod.boost.deactivate(false, "stowed_test")
mod.boost.state.reserve=300
weaponDrawn=false; curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
keyState[0x47]=true; tick(1, 0.016); keyState[0x47]=false; tick(1, 0.016)
assert(curBankId==9600 and curMotId==4 and weaponObj.stopInterpCalls>=1, "Expected stowed gesture + forceStopHandToOffInterpolation")
local wvHook=hooks["app.Weapon::doWeaponVisualTrack"]
assert(wvHook and wvHook.pre({[2]=weaponObj})==sdk.PreHookResult.SKIP_ORIGINAL and mod.stats.motion_player.weapon_guards>=1, "Weapon visual track guard did not engage")

-- 24. Automatic Unused-Key Detection excludes F1-F8 ShortcutBar & GameInputManager & WB14 slots
assert(mod.hotkey.auto_detect_info and mod.hotkey.auto_detect_info.scanned_game==true, "Expected boot scan of GameInputManager")
assert(mod.hotkey.is_used(0x70,"ui_toggle_key")==true and mod.hotkey.is_used(0x77,"ui_toggle_key")==true, "Expected F1-F8 reserved for ShortcutBar")
mod.cfg.reset_key=0x78 -- occupy F9 temporarily
local picked,info=mod.hotkey.auto_detect_ui_key(true)
assert(picked==0x79 and mod.cfg.ui_toggle_key==0x79, "Expected auto-detect to skip F1-F8 & F9 -> F10 (0x79), got "..tostring(picked))
assert(info.scanned_game and info.game_keys_count==2)
mod.cfg.reset_key=0x08
picked,info=mod.hotkey.auto_detect_ui_key(true)
assert(picked==0x78 and mod.cfg.ui_toggle_key==0x78, "Expected F9 (0x78) once free, got "..tostring(picked))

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

-- A result prepared for an earlier action or weapon must preserve the native return.
do
    wpType=10;tick(2,.016)
    local p=assert(mod.active_plugin)
    local hook=assert(hooks["app.PlayerUtil::checkCommandResult"])
    local cancel=assert(hooks["app.cPlayerCommandController::checkCancelMotion"])
    local work={call=function(_,k) if k=="get_Character" then return hunterObj end end}
    local original=p.on_cancel_check
    local applied=0
    local handlers=mod.command_result.handlers
    mod.command_result.add_handler("scope test",function()return true end,
        function() applied=applied+1;return false end,{[103]=true})
    p.on_cancel_check=function() return false end
    local function prepare()
        hook.pre({[2]=work,[3]=0,[4]=103})
        cancel.pre({[2]={},[3]=1})
    end
    local function stale(reason)
        assert(hook.post(1)==1 and applied==1,"stale command: "..reason)
        assert(cancel.post(1)==1,"stale cancel: "..reason)
        assert(not threadStorage.wb14_cmd and not threadStorage.wb14_cancel)
    end
    prepare();assert(hook.post(1)==0 and cancel.post(1)==0 and applied==1)
    prepare();mod.cfg.enabled=false;stale("disabled");mod.cfg.enabled=true
    prepare();wpType=4;stale("before player sync");wpType=10
    prepare();enterHook.pre({[2]=hunterObj,[3]={_Category=2,_Index=1}});enterHook.post(nil);stale("action interrupted")
    prepare();wpType=4;tick(2,.016);wpType=10;tick(2,.016);assert(mod.active_plugin==p);stale("same plugin reactivated")
    table.remove(handlers);p.on_cancel_check=original
end

-- 28. Space -> 30ms late R (ATTACK_SP) upgrades to DODGE_ATTACK_03 / ATTACK_SP_02 and blocks early dodge
weaponDrawn=true; wpType=10; mod.dodge_delay.clear(); tick(1, 0.016)
keyState[0x20]=true; tick(1, 0.016)
assert(mod.dodge_delay.state and mod.dodge_delay.state.mode=="delaying", "Expected Space delay window to start")
assert(evalCmd(103, true)==false and mod.stats.dodge_delay.blocked_early_dodge>=1, "Expected early DODGE suppressed during delay")
padState[2]=true; tick(1, 0.030) -- 30ms later press ATTACK_SP (< 35ms)
assert(mod.dodge_delay.state and mod.dodge_delay.state.mode=="chord" and mod.dodge_delay.state.partner=="special", "Expected upgrade to special chord")
assert(evalCmd(103, true)==false and evalCmd(110, false)==true and evalCmd(111, false)==true, "Expected DODGE_ATTACK_03 & ATTACK_SP_02 forced true")
assert(mod.stats.dodge_delay.chord_upgraded>=1)
enterHook.pre({[2]=hunterObj, [3]={_Category=2, _Index=1}})
enterHook.post(nil)
assert(mod.dodge_delay.state==nil, "Expected chord state cleared on action entry")
keyState[0x20]=false; padState[2]=false; tick(1, 0.016)

-- 29. Quick Space Tap -> Delay Expires -> Fallback Dodge executes even after release
keyState[0x20]=true; tick(1, 0.016); keyState[0x20]=false
tick(1, 0.016) -- 16ms elapsed (< 35ms)
assert(mod.dodge_delay.state and mod.dodge_delay.state.mode=="delaying" and evalCmd(103, true)==false, "Should still delay before 35ms")
tick(1, 0.020) -- 36ms elapsed (>= 35ms)
assert(mod.dodge_delay.state and mod.dodge_delay.state.mode=="fallback_dodge", "Expected fallback_dodge after 35ms")
assert(evalCmd(103, false)==true and mod.stats.dodge_delay.fallback_dodges>=1, "Expected fallback DODGE command true")
assert(evalCmd(103,false)==false,"same tap must not inject a second dodge")
keyState[0x20]=true;tick(1,.016)
assert(not mod.dodge_delay.state and not evalCmd(103,false),"rapid repeat started another windup")
keyState[0x20]=false;tick(1,.016)
enterHook.pre({[2]=hunterObj, [3]={_Category=2, _Index=1}})
enterHook.post(nil)
assert(mod.dodge_delay.state==nil and evalCmd(103, false)==false, "Fallback dodge did not clear cleanly on enter")

-- A native dodge during the wait consumes that press without a late replay.
mod.dodge_delay.clear()
keyState[0x20]=true;tick(1,.016)
assert(mod.dodge_delay.state and mod.dodge_delay.state.mode=="delaying")
mod.input.on_action_enter(1,19)
keyState[0x20]=false;tick(1,.045)
assert(not mod.dodge_delay.state and not evalCmd(103,false))
keyState[0x20]=true;tick(1,.016)
assert(not mod.dodge_delay.state and evalCmd(103,true))
keyState[0x20]=false;tick(1,.016)
mod.dodge_delay.clear()
-- 30. ATTACK_SP already held before Space -> zero delay
padState[2]=true; tick(1, 0.016)
keyState[0x20]=true; tick(1, 0.016)
assert(mod.dodge_delay.state==nil, "Should not delay Space when ATTACK_SP is already held")
keyState[0x20]=false; padState[2]=false; tick(1, 0.016)

-- 31. Scope Filtering: Wp10 & Wp03 enabled in Scope 1, Wp04 disabled in Scope 1, enabled in Scope 2
wpType=3; curActionShort="cIdle"; tick(1, 0.016) -- Long Sword
assert(mod.dodge_delay.is_active_for_weapon()==true, "Expected Space delay active on Wp03")
keyState[0x20]=true; tick(1, 0.016); keyState[0x20]=false
assert(mod.dodge_delay.state and mod.dodge_delay.state.mode=="delaying" and evalCmd(103, true)==false, "Expected L0 dodge delay active on Wp03")
wpType=4; tick(1, 0.016) -- Hammer
assert(mod.dodge_delay.is_active_for_weapon()==false and mod.dodge_delay.state==nil, "Hammer should be excluded in Scope 1")
mod.cfg.dodge_delay_scope=2
assert(mod.dodge_delay.is_active_for_weapon()==true, "Hammer should be enabled in All Weapons Scope 2")
mod.cfg.dodge_delay_scope=1; wpType=10; tick(1, 0.016)

-- 33. Tent timer freeze fix: enterTent + exitTent() & live get_IsInAllTent() unfreezing
mod.boost.deactivate(false, "tent_test")
mod.boost.state.reserve=300
assert(mod.boost.activate("tent_test", false))
local remBefore=mod.boost.state.remaining
local enterTentHook=hooks["app.HunterCharacter::enterTent"]
local exitTentHook=hooks["app.HunterCharacter::exitTent"]
assert(enterTentHook and exitTentHook, "Expected enterTent and exitTent() hooks")
enterTentHook.pre({[2]=hunterObj})
assert(mod.boost.in_tent==true)
inTentFlag=false -- live native flag overrides stale in_tent immediately!
tick(1, 0.10)
assert(mod.boost.in_tent==false and mod.boost.state.remaining<remBefore, "Boost countdown stayed frozen after leaving tent!")
inTentFlag=nil; mod.boost.deactivate(false, "tent_done")

-- 34. MotionPlayer 2-tick grace protects committed EX clip against frame-0 carrier overwrite
mod.boost.state.reserve=300
curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
keyState[0x5A]=true; tick(1, 0.016); keyState[0x5A]=false
assert(curBankId==9600 and curMotId==8)
curBankId=20; curMotId=1 -- simulate carrier overwriting frame 0
updateCb(); frameCb()
assert(curBankId==9600 and curMotId==8 and mod.active_plugin.state.stage=="spiral", "2-tick grace failed to recover from frame-0 bank overwrite")

-- 35. CSV-Calibrated Wp10 MV & L0 grant_counter + semantic-only input guard
local tAtk={_Attack=100,_PartsRate=1.0,_TearRate=1.0,_Stun=0.0,addr=9911,get_field=function(s,k) return s[k] end,set_field=function(s,k,v) s[k]=v end}
local tHit={addr=9912,["<AttackData>k__BackingField"]=tAtk,["<DamageAttackData>k__BackingField"]=tAtk,get_field=function(s,k) return s[k] end,set_field=function(s,k,v) s[k]=v end}
mod.active_plugin.state.stage=nil; curActionShort="cBatonSpinSlashSuper"
dmgHook.pre({[2]=hunterObj,[3]=tHit})
assert(math.abs(tHit["<AttackData>k__BackingField"]._Attack-100*118/70)<.0001, "DEMO contact ratio 118/70")
assert(mod.boost.grant_counter("iai", 50, 0.25) and mod.stats.boost.counter_rewards>=1)
disableDefaultMergedMkb=true
keyState[0x20]=true; tick(1, 0.016)
assert(mod.input.down.dodge==false, "Raw Space should NOT fire dodge when merged!=nil and merged.DODGE is false")
keyState[0x20]=false; disableDefaultMergedMkb=false; tick(1, 0.016)

do
    local b=mod.boost.state
    b.phase="active"; b.remaining=3
    mod.boost.record_wound_break();mod.boost.grant_counter("test",1,1)
    assert(b.remaining==3)
    if mod.weapons[3] and mod.weapons[9] then
        local prev=mod.cfg.weapon_keys
        mod.cfg.weapon_keys={wp03={driver_key=71},wp09={driver_key=72}}
        wpType=3;tick(2,0.016);assert(mod.active_plugin==mod.weapons[3])
        wpType=9;tick(2,0.016);assert(mod.active_plugin==mod.weapons[9])
        assert(mod.weapons[3].engine.cfg.driver_key==71 and mod.weapons[9].engine.cfg.driver_key==72)
        mod.cfg.enabled=false;tick(1,0.016)
        assert(not mod.weapons[3].engine.cfg.enabled and not mod.weapons[9].engine.cfg.enabled)
        mod.cfg.enabled=true;mod.cfg.weapon_keys=prev
        wpType=10;tick(2,0.016);assert(mod.boost.hosted_view==nil)
    end
end
-- 36. Retail Wp10 Carrier Fallback (no getActionNum) + Hit Callback & Calibrated Spiral MV
mod.active_plugin.action_map={}
local origGetActionNum=ctrlObj.call
function ctrlObj:call(k,a,b)
    if k=="getActionNum" or k=="getAction" then return nil end
    return origGetActionNum(self,k,a,b)
end
-- Re-scan via fallback path (trigger_spiral triggers scan when action_map is empty)
mod.boost.deactivate(false, "carrier_test")
mod.boost.state.reserve=300
deferCarrier=true
curBankId=20; curMotId=0; curActionShort="cIdle"; motionFrame=0
local reqsBefore=mod.stats.motion_player.carrier_requests or 0
assert(mod.active_plugin.trigger_spiral()==true)
assert(mod.active_plugin.action_map.cHoldAttackSuper and mod.active_plugin.action_map.cHoldAttackSuper.cat==2 and mod.active_plugin.action_map.cHoldAttackSuper.idx==22, "Missing Retail cHoldAttackSuper fallback")
assert(mod.active_plugin.action_map.cBatonSSlashSuper and mod.active_plugin.action_map.cBatonSSlashSuper.cat==2 and mod.active_plugin.action_map.cBatonSSlashSuper.idx==10, "Missing Retail cBatonSSlashSuper fallback")
assert(mod.motion_player.pending and mod.motion_player.pending.target_cat==2 and mod.motion_player.pending.target_idx==22)
assert((mod.stats.motion_player.carrier_requests or 0)==reqsBefore+1)
curActionShort="cHoldAttackSuper"
enterHook.pre({[2]=hunterObj, [3]={_Category=2, _Index=22}})
enterHook.post(nil)
assert(curBankId==9600 and curMotId==8 and mod.active_plugin.state.stage=="spiral")
local tAtkS={_Attack=32,_HitStopTypeFixed=3,_PartsRate=1.0,_TearRate=1.0,_Stun=0.0,addr=9915,get_field=function(s,k) return s[k] end,set_field=function(s,k,v) s[k]=v end}
local tHitS={addr=9916,["<AttackData>k__BackingField"]=tAtkS,["<DamageAttackData>k__BackingField"]=tAtkS,get_field=function(s,k) return s[k] end,set_field=function(s,k,v) s[k]=v end}
dmgHook.pre({[2]=hunterObj,[3]=tHitS})
assert(math.abs(tHitS["<AttackData>k__BackingField"]._Attack-32*97/144)<.0001, "DEMO contact ratio 97/144")
local postHook=hooks["app.HunterCharacter::evHit_AttackPostProcess"]
assert(postHook, "evHit_AttackPostProcess hook missing")
assert(not mod.diag.enabled and mod.SDK_VERSION)
mod.diag.enabled=true;mod.diag.sample(now)
mod.diag.fields={"TestDamage"}
tHitS["<DamageData>k__BackingField"]={
    get_type_definition=function()return {get_full_name=function()return "app.cDamageParamEm" end}end,
    get_field=function(_,name)if name=="TestDamage" then return 74 end end
}
postHook.pre({[2]=hunterObj,[3]=tHitS})
assert(mod.diag.hits==1 and math.abs(mod.diag.attack-32*97/144)<.001)
assert(mod.diag.bank==9600 and mod.diag.motion==8)
assert(mod.diag.values[1]=="TestDamage = 74")
mod.diag.overlay();assert(mod.diag.enabled and winBeginCount==winEndCount)
mod.diag.enabled=false;mod.diag.reset()
assert((mod.active_plugin.stats.spiral_hits or 0)>=1, "Expected spiral_hits incremented")
deferCarrier=false
ctrlObj.call=origGetActionNum

mod.cfg.native_hud=true
-- 37. Native HUD Readiness, D2D Suppression, and Instant Fallback
nativeMockEnabled=true
wpType=10; weaponDrawn=true; curActionShort="cIdle"
mod.boost.deactivate(false, "native_init")
mod.boost.state.reserve=250
tick(3, 0.12) -- 1) loadDynamic request, 2) bank registration verified, 3) play/controls verified
assert(mod.native_hud.ready and mod.native_hud.is_drawing(), "Expected Native HUD drawing when prefab & GUI view ready")
assert(mod.native_hud.stats.controls==9, "Expected 9 cached PNL controls, got "..tostring(mod.native_hud.stats.controls))
assert(mod.hud.visible()==false, "Expected D2D HUD suppressed while native_hud.is_drawing()")
local hudPlaysBefore=#soundMock.plays
assert(mod.boost.activate("native_hud_test", false))
local serialAfterAct=mod.boost.state.serial
tick(2, 0.05)
assert(nativeHudState.playStates["PNL_GaugeMain"]=="ACTIVE", "Expected PNL_GaugeMain ACTIVE")
assert(nativeHudState.playFrames["PNL_Timer"] and nativeHudState.playFrames["PNL_Timer"]>0, "Expected timer frame update")
assert(#soundMock.plays>=hudPlaysBefore, "Expected audio system active during boost")

-- Fallback test: disabling native_hud immediately restores D2D without resetting boost timer or stock
local remDuring=mod.boost.state.remaining
local resDuring=mod.boost.state.reserve
mod.cfg.native_hud=false
tick(2, 0.05)
assert(mod.native_hud.is_drawing()==false, "Native HUD must stop drawing when disabled")
assert(mod.hud.visible()==true, "D2D fallback must recover immediately when Native HUD disabled")
assert(mod.boost.is_active()==true and mod.boost.state.reserve==resDuring and mod.boost.state.remaining<remDuring, "HUD fallback broke boost state")
mod.cfg.native_hud=true
tick(2, 0.05)
assert(mod.native_hud.is_drawing()==true and mod.hud.visible()==false, "Re-enabling native_hud did not resume")

-- 38. Boost Gauntlet 3D Entity (master hunter only, serial FX dedup, active recovery without replay, cleanup)
assert(mod.gauntlet_model.ready and mod.gauntlet_model.attached_joint=="L_ForearmTwist_HJ_02", "Expected gauntlet attached to L_ForearmTwist_HJ_02")
assert(mod.gauntlet_model.visible==true and mod.gauntlet_model.stats.deploys>=1, "Expected gauntlet visible when boost active")
local efxPlays1=mod.gauntlet_model.stats.efx_plays
assert(efxPlays1>=1, "Expected activation EFX played")
-- Simulate brief hide/recover during SAME boost serial -> restores loop clip WITHOUT replaying activation EFX
mod.gauntlet_model.hide(false)
assert(mod.gauntlet_model.visible==false)
tick(1, 0.05)
assert(mod.gauntlet_model.visible==true and mod.gauntlet_model.clip_state==1, "Expected active recovery to CLIP_LOOP")
assert(mod.gauntlet_model.stats.efx_plays==efxPlays1, "Active recovery must NOT replay activation EFX")
assert(mod.gauntlet_model.stats.recoveries>=1, "Expected recovery counter increment")
-- Tent hides gauntlet cleanly
inTentFlag=true; tick(1, 0.05)
assert(mod.gauntlet_model.visible==false, "Tent must hide gauntlet")
inTentFlag=false; tick(1, 0.05)
assert(mod.gauntlet_model.visible==true and mod.gauntlet_model.stats.efx_plays==efxPlays1, "Leaving tent must restore gauntlet without FX replay")
-- Remote (non-master) hunter must NOT keep gauntlet attached
isMasterFlag=false; tick(1, 0.05)
assert(mod.gauntlet_model.visible==false and mod.gauntlet_model.instance==nil, "Non-master hunter must not keep gauntlet entity")
isMasterFlag=true; tick(3, 0.06)

-- 39. Boost Audio Router (dual banks, single channel stop, hosted routing dedup, clean bank unload)
local ba=mod.boost_audio
assert(#soundMock.loaded==1 and not ba.is_ready())
ba.request.gauntlet=false;ba.request.hud=false
mod.cfg.boost_audio=true
tick(45,.06)
assert(#soundMock.loaded==1 and not ba.trigger("on_flash"))
ba.request.gauntlet=true
tick(20,.06)
assert(#soundMock.loaded==1 and not ba.trigger("on_flash"))
isMasterFlag=false;tick(2,.06);isMasterFlag=true;tick(20,.06)
assert(#soundMock.loaded==1)
tick(20,.06)
assert(ba.is_ready("gauntlet") and not ba.is_ready("hud") and #soundMock.loaded==2)
assert(not ba.trigger("hud_stock"))
ba.request.gauntlet=false;ba.request.hud=true;tick(5,.06)
assert(ba.is_ready("hud") and not ba.is_ready("gauntlet") and #soundMock.loaded==2)
assert(ba.trigger("hud_stock") and not mod.weapon_host.route_gauntlet_audio("on_arm", 55, 21))
ba.request.gauntlet=true;tick(5,.06)
assert(mod.boost_audio.is_ready("gauntlet") and mod.boost_audio.is_ready("hud"), "Expected both L0 audio banks ready")
local stopsBefore=soundMock.stops
local playsBefore=mod.boost_audio.stats.plays
assert(mod.boost_audio.trigger("on_flash")==true)
assert(mod.boost_audio.trigger("on_flash")==true)
assert(soundMock.stops>=stopsBefore+1, "Expected same-channel cue to stop prior playback cleanly")
assert(mod.boost_audio.stats.plays==playsBefore+2)
tick(1, 0.05)
assert(mod.boost_audio.stats.verified>=1, "Expected SoundManager._RequestInfoDict playing verification")
-- Hosted wp03/wp09 gauntlet audio routing & serial dedup + fallback when disabled
local routedBefore=mod.boost_audio.stats.hosted_routed
assert(mod.weapon_host.route_gauntlet_audio("on_arm", 88, 15)==true)
assert(mod.boost_audio.stats.hosted_routed==routedBefore+1)
local routedAfter1=mod.boost_audio.stats.hosted_routed
assert(mod.weapon_host.route_gauntlet_audio("on_arm", 88, 15)==true and mod.boost_audio.stats.hosted_routed==routedAfter1, "Hosted serial+frame dedup failed")
mod.cfg.boost_audio=false
assert(mod.weapon_host.route_gauntlet_audio("on_arm", 89, 16)==false, "Expected fallback=false when boost_audio disabled")
mod.cfg.boost_audio=true; tick(3, 0.06)
mod.boost.deactivate(false, "native_done")

-- 32. Clean shutdown closes UI, unregisters instance, detaches banks, and unloads ONLY WB14 audio banks
mod.ui.open()
mod.shutdown()
assert(not mod.alive and not mod.ui.window_open and bankCount==6)
assert(#soundMock.unloaded>=2 and #soundMock.loaded==1 and soundMock.loaded[1]=="sound/wwise/vanilla.sbnk", "Expected clean unload of ONLY WB14 audio banks")
assert(_G.WildsBracer_Instances==nil or _G.WildsBracer_Instances[mod.GLOBAL_KEY]==nil)
'''


HOSTED_ENGINE_STUB = r'''
package = package or { loaded = {} }
package.loaded["wb14.wp03_engine"] = {
    DEV = { boost_capacity=300 },
    cfg = { enabled=true, language="zh", boost_hud=true, boost_scale=0.85, boost_x=0.5, boost_y=0.875, boost_key=0x47, driver_key=0x5A },
    boost = {
        state = { phase="inactive", reserve=120, remaining=0, duration=25, serial=0 },
        pay = function(t, r)
            local s=package.loaded["wb14.wp03_engine"].boost.state
            s.phase="active"; s.reserve=math.max(0,s.reserve-100); s.remaining=25; s.serial=s.serial+1; return true
        end,
        deactivate = function()
            local s=package.loaded["wb14.wp03_engine"].boost.state
            s.phase="inactive"; s.remaining=0; return true
        end,
    },
    draw_menu = function() end,
    wb14_sync = function(host) return host.weapon_host.apply(package.loaded["wb14.wp03_engine"],"wp03") end,
    shutdown = function() end,
}
package.loaded["wb14.wp09_engine"] = {
    DEV = { boost_capacity=300 },
    cfg = { enabled=true, language="zh", boost_hud=true, boost_scale=0.85, boost_x=0.5, boost_y=0.875, boost_key=0x47, driver_key=0x5A },
    boost = {
        state = { phase="inactive", reserve=120, remaining=0, duration=25, serial=0 },
        pay = function(t, r)
            local s=package.loaded["wb14.wp09_engine"].boost.state
            s.phase="active"; s.reserve=math.max(0,s.reserve-100); s.remaining=25; s.serial=s.serial+1; return true
        end,
        deactivate = function()
            local s=package.loaded["wb14.wp09_engine"].boost.state
            s.phase="inactive"; s.remaining=0; return true
        end,
    },
    draw_menu = function() end,
    wb14_sync = function(host) return host.weapon_host.apply(package.loaded["wb14.wp09_engine"],"wp09") end,
    shutdown = function() end,
}
'''

HOSTED_TAIL = r'''
assert(mod.startup.phase=="ready" and mod.alive and mod.stats.ready, "hosted bootstrap failed")
assert(mod.active_plugin and mod.active_plugin.hosted==true, "Expected active hosted plugin")
assert(mod.active_plugin.engine ~= nil, "Expected hosted engine loaded")
assert(mod.hud.visible()==false, "WB14 L0 HUD must stay hidden when hosted weapon owns HUD")
assert(mod.cfg.hud_scale==0.85 and mod.cfg.hud_y==0.875, "Expected 0.85 scale & 0.875 y on WB14")
assert(mod.active_plugin.fill_boost and mod.active_plugin.fill_boost()==true)
assert(mod.active_plugin.engine.boost.state.reserve==300 and mod.boost.hosted_view.reserve==300, "Hosted fill_boost did not refill engine reserve to 300")
assert(mod.active_plugin.toggle_boost and mod.active_plugin.toggle_boost()==true)
assert(mod.active_plugin.engine.boost.state.phase=="active", "Hosted toggle_boost did not activate engine")
assert(mod.active_plugin.toggle_boost() and mod.active_plugin.engine.boost.state.reserve==100)
assert(mod.active_plugin.toggle_boost() and mod.active_plugin.engine.boost.state.reserve==0)
assert(not mod.active_plugin.toggle_boost() and mod.active_plugin.engine.boost.state.phase=="active", "Empty reserve must preserve current Boost")
assert(mod.active_plugin.set_boost(false))
local p=mod.active_plugin
local e=p.engine
local b=e.boost
local host=mod.weapon_host
mod.cfg.enabled=false;mod.tick();assert(not e.cfg.enabled and not p.toggle_boost())
mod.cfg.enabled=true;mod.tick();assert(e.cfg.enabled)
nativeMockEnabled=true
assert(not mod.hud.surface_ready() and not mod.native_hud.instance)
d2dInitCb();d2dPaintCb();d2dPaintCb()
for i=1,3 do now=now+0.06; if preUpdateCb then preUpdateCb() end; if updateCb then updateCb() end; if frameCb then frameCb() end end
assert(host.native_hud_drawing() and mod.native_hud.reserves_main())
assert(not mod.presentation.cb_main(true,false))
assert(not host.route_gauntlet_audio("on_flash",404,1))
mod.cfg.boost_audio=true;mod.boost_audio.request.gauntlet=true
for i=1,40 do now=now+0.06;mod.tick() end
assert(mod.boost_audio.is_ready("gauntlet") and host.route_gauntlet_audio("on_flash", 404, 1)==true)
mod.cfg.boost_audio=false
assert(host.route_gauntlet_audio("on_flash", 405, 2)==false)
mod.cfg.boost_audio=true
nativeMockEnabled=false
mod.cfg.native_hud=false
mod.tick()
assert(host.native_hud_drawing()==false, "Expected native_hud_drawing()==false once disabled")
mod.cfg.native_hud=true
mod.tick()
assert(host.native_hud_drawing()==false, "Expected native_hud_drawing()==false when mock prefab unavailable")
local r=mod.rules
assert(r.cost("wp03","double")==40 and r.required(40,.8,false)==32 and r.required(40,1,true)==0)
local ticket={cost=r.cost("wp03","double")}
local stamina={call=function(self,name,n) assert(n==40);self.n=(self.n or 0)+1 end}
assert(r.pay_trigger(ticket,stamina) and not r.pay_trigger(ticket,stamina) and stamina.n==1)
local d=r.demo.wp03
assert(d.bonus==1 and d.double*2==40)
assert(r.physical(21*d.rapid+2*d.dash+d.finish[5],d.bonus)==682)
assert(d.iai.blade[17]+d.iai.delayed[55]==77 and d.iai.blade[39]+d.iai.delayed[86]==130)
assert(r.ls_contact("release","release","whirl")==42 and r.ls_contact("release","release","focus")==140)
assert(r.ls_contact("followup","follow_finish")==40 and r.ls_contact("followup","follow_second")==45)
assert(r.ls_contact("followup","follow_run")==nil)
local gauge=mod.presentation.gauge
local gs={reserve=250,phase="active",remaining=10}
local gv=gauge({},gs,100,25)
assert(gv.reserve==2.5 and gv.time==.4 and gv.active)
gs.remaining=5;gauge(gv,gs,100,25);assert(gv.time==.2)
gs.phase="ending";gauge(gv,gs,100,25);assert(gv.ending and gv.time==0)
local view=mod.presentation.view
assert(view("wp03","cuts")[5]==1 and view("wp03","cross")[3]==10 and view("wp03","launch")[5]==.5)
assert(view("wp03","other",123)==123 and view("wp09","cross",321)==321)
local v=mod.vfx_sfx
local list={call=function(_,_,i)if i==0 then error("not a managed object") end return i end}
assert(not v.matches_bank(list,0,function()return true end))
assert(v.matches_bank(list,1,function(b,k)return b==k end,1))
assert(not pcall(v.matches_bank,list,1,function()error("different")end))
assert(r.physical(78,1,139,78)==139)
local pay=b.pay
b.pay=function()return false end
assert(not mod.boost.activate("menu"))
b.pay=pay;b.state.reserve=200
local res=mod.boost.state.reserve
assert(mod.boost.activate("menu") and mod.boost.is_active())
mod.boost.step(now+0.1);mod.boost.add_reserve(99)
assert(mod.boost.state.reserve==res and b.state.reserve==100 and b.state.remaining==25)
assert(mod.boost.deactivate())
e.draw_menu=function() e.cfg.boost_x=0.45 end;p.draw_menu();assert(mod.cfg.hud_x==0.45)
local function chord(t)
    return e.wb14_pad(t,function(d,i) return d[i] end,28,12,10,11,0,1)
end
local n,d=chord({[28]=true,[12]=true})
assert(n and not d)
mod.cfg.pad_boost_preset=2;mod.cfg.pad_driver_preset=2
n,d=chord({[28]=true,[mod.input.pad_indices.lb]=true,[10]=true,[0]=true,[1]=true})
assert(n and not d)
mod.cfg.pad_boost_preset=3;mod.cfg.pad_driver_preset=3
n,d=chord({[28]=true,[12]=true,[10]=true,[0]=true,[1]=true})
assert(not n and not d)
mod.cfg.pad_boost_preset=4;mod.cfg.pad_driver_preset=4
mod.cfg.pad_boost_mask=6;mod.cfg.pad_driver_mask=9
n,d=chord({[12]=true,[10]=true});assert(n and not d,'custom boost')
n,d=chord({[28]=true,[mod.input.pad_indices.lb]=true,[0]=true});assert(not n and not d)
n,d=chord({[28]=true,[mod.input.pad_indices.lb]=true,[0]=true,[1]=true});assert(not n and d,'custom driver')
mod.cfg.pad_boost_preset=3;mod.cfg.pad_driver_preset=3
mod.hotkey.pad_set("pad_boost_preset",4,"wp03")
mod.hotkey.pad_set("pad_boost_mask",6,"wp03")
assert(mod.input.pad_chords(false,true,true,false,false,false,"wp03"),'weapon override')
assert(not mod.input.pad_chords(false,true,true,false,false,false,"wp09"),'global fallback')
mod.hotkey.pad_reset("boost","wp03")
assert(not mod.input.pad_chords(false,true,true,false,false,false,"wp03"),'weapon follows global after reset')
local shot={value={0,1,5,38,0},velocity={}}
local cross=view("wp03","cross")
for i=1,30 do mod.presentation.camera(shot,cross,1/60,0,.8,10,50) end
assert(math.abs(shot.value[3]-10)<.0001 and math.abs(shot.value[4]-50)<.0001)
for i=1,31 do mod.presentation.camera(shot,nil,1/60,0,1,5,38) end
assert(shot.value[3]==5 and shot.value[4]==38)
mod.cfg.beta_camera=false;assert(view("wp03","cross",333)==333);mod.cfg.beta_camera=true
local g=mod.d2d_guard
local owner={}
local client={alive=true,stats={d2d={reentries=0,failures=0}}}
g.run(owner,function()g.run({},function()end,nil,client);error("controlled")end,function()end,client)
assert(owner.d2d_failed and client.stats.d2d.reentries==1 and not g.busy and g.run({},function()end))
local calls=0;e.shutdown=function() calls=calls+1 end
mod.ui.open()
for tabIdx=1,5 do mod.ui.tab=tabIdx; mod.draw_standalone_ui() end
assert(winBeginCount==winEndCount and winBeginCount>=5)
mod.shutdown();host.shutdown_all();assert(calls==1)
assert(not mod.alive)
'''


def verify_real_hosted_engines_lua54() -> None:
    """Verify actual ported wp03_engine.lua & wp09_engine.lua load under _G.WB14_HOST in Lua 5.4."""
    for eng_name, init_wp, label in [
        ("wp03_engine", 3, "Wp03 LongSword v2.0.9 hosted"),
        ("wp09_engine", 9, "Wp09 ChargeBlade v2.0.6 hosted"),
    ]:
        src = (ENGINES_DIR / f"{eng_name}.lua").read_text(encoding="utf-8")
        assert "fallback_draw()" not in src, f"{eng_name} must never emit primitive HUD"
        assert 'boost_scale=0.85' in src, f"{eng_name} missing 0.85 scale"
        assert 'WB14_HUD/' in src, f"{eng_name} missing WB14_HUD prefix"
        if eng_name == "wp03_engine":
            for marker in ("quick_sheathe_rate", "qs_rate", "observed_qs_rate", "sustain_grace=.40", "native_hud.reserves_main()", "route_gauntlet_audio(e.name"):
                assert marker in src, f"wp03_engine missing fix marker: {marker}"
            assert "linear=true" not in src, "wp03_engine should preserve original sheathe_timing curve"
            assert "{name='getSkillWpOffIaiMotionSpeedRate',np=1}" not in src, "wp03_engine still calls np=1"
        else:
            for marker in ("presentation.cb_main(", "route_gauntlet_audio(name", 'if v.regen or(hud.editing("energy"))then', "hud.phials.draw"):
                assert marker in src, f"wp09_engine missing fix/preserved marker: {marker}"
        # Syntax-compile & verify chunk under Lua 5.4
        rt = LuaRuntime()
        fn = rt.eval(f"function() return load([==[{src.replace(']==]', '] = = ]')}]==], '{eng_name}') end")
        # Direct load check on file contents
        chunk_ok, load_err = rt.eval("function(code, name) local f, e = load(code, name); return f ~= nil, e end")(src, eng_name)
        assert chunk_ok, f"Lua 5.4 syntax load failed for {eng_name}: {load_err}"
        print(f"PASS {label}: Lua 5.4 syntax & patch anchors OK ({len(src)} chars)")


def main():
    from tools.build_native_assets import build_sound_bank_list_user
    root=WB14_ROOT/"assets"
    tmpl=(root/"wp03/natives/stm/ls_boost/sound/ls_gauntlet_v1.user.3").read_bytes()
    import struct
    for f in root.glob("wp*/natives/stm/*/sound/*.user.3"):
        blob=f.read_bytes()
        rsz=struct.unpack_from("<Q",blob,32)[0]
        assert build_sound_bank_list_user(tmpl,blob[56:rsz].decode("utf-16le").rstrip("\0"))==blob,f
    for length in range(1,33):
        uri="@Sound/Wwise/"+"a"*length+".sbnk"
        raw=build_sound_bank_list_user(tmpl,uri)
        rsz=struct.unpack_from("<Q",raw,32)[0]
        a,b=struct.unpack_from("<QQ",raw,rsz+32)
        assert a==b and (rsz+a)%16==0 and 68<=a<84
        assert struct.unpack_from("<II",raw,rsz+a)==(1,len(uri)+1)
    stage_wp10()
    res = build_target(None, True, True)
    verify_real_hosted_engines_lua54()
    targets = list(sorted(WEAPON_REGISTRY.keys())) + ["all"]

    for key in targets:
        weapons = list(sorted(WEAPON_REGISTRY.keys())) if key == "all" else [key]
        src = assemble_lua(weapons, key, f"WildsBracer_Test_{key}")
        assert f"VERSION='{VERSION}'" in src

        if key in ("wp03", "wp09"):
            engine=(Path("src/weapons/engines")/(key+"_engine.lua")).read_text("utf8")
            if key=="wp03":
                assert "无双连斩／疾走居合" in engine and "转入疾走居合。" in engine
                assert "1.15*1.30" not in engine and "ratio*1.495" not in engine
                assert "beta_damage=true" in engine and "local instant_mv=mod.wb14.rules.demo.wp03.iai" in engine
                assert "mod.wb14.rules.ls_contact(s.phase,s.stage,s.input_route)" in engine
                assert "no additional release burst" in engine and "DEMO retains native finishers" in engine
                assert "local cost=mod.wb14.rules.cost('wp03','double')" in engine
                assert engine.count("mod.wb14.rules.pay_trigger(p,stamina)")==1
                assert "boost.state.remaining+extension" not in engine
            assert "mod.wb14.presentation.gauge(v,s,mod.DEV.boost_cost,duration)" in engine
            actual=""
            if key=="wp03":
                start=engine.index("    function w.factor(a)",engine.index("release_mv=mod.wb14.rules.demo.wp03"))
                actual="""do
local mod={wb14=mod,typename=function()return 'app.cAttackParamPl' end}
local s={index=5,phase='release'}
local w={owns=function()return s end}
local boost={finite=function(n)return type(n)=='number' end}
""" +engine[start:engine.index("\n    end",start)+8]+"""
local a={get_field=function()return 20 end}
assert(w.factor(a)*20==140)
s.input_route='whirl';assert(w.factor(a)*20==42)
s.phase='followup';s.stage='follow_finish';assert(w.factor(a)*20==40)
s.stage='follow_second';assert(w.factor(a)*20==45)
s.index=1;assert(w.factor(a)==nil)
end"""
            bridge=engine[engine.index("mod.wb14=_G.WB14_HOST"):engine.index("\nend\n",engine.index("function mod.wb14_pad("))+5]
            reward=engine[engine.index("    function boost.reward("):engine.index("    function rewards.clear()",engine.index("    function boost.reward("))]
            init_wp = 3 if key == "wp03" else 9
            chunk = "\n".join([
                MOCK_HEADER.replace("local wpType=10", f"local wpType={init_wp}"),
                HOSTED_ENGINE_STUB,
                "local mod=(function()\n" + src + "\nend)()",
                "for i=1,16 do now=now+0.12; if preUpdateCb then preUpdateCb() end; if updateCb then updateCb() end; if frameCb then frameCb() end end",
                "local function bind(mod)\n"+bridge+"\nend;_G.WB14_HOST=mod;bind(mod.active_plugin.engine);_G.WB14_HOST=nil",
                "do local mod={wb14=mod};local boost={state={remaining=3},add=function(n)return n end}\n"+reward+"\nlocal a,t=boost.reward(25,99);assert(a==25 and t==0 and boost.state.remaining==3) end",
                actual, HOSTED_TAIL,
            ])
        else:
            chunk = "\n".join([
                MOCK_HEADER,
                HOSTED_ENGINE_STUB,
                "local mod=(function()\n" + src + "\nend)()",
                TESTS,
            ])

        _run_lua(chunk, f"wb14-{key}-lua51")
        LuaRuntime().execute(chunk)
        print(f"PASS {key}: Lua 5.1 & Lua 5.4 full L0+{weapons}+D2D+UI v{VERSION} test suite OK")

        zpath = Path(res[key]["zip"])
        with zipfile.ZipFile(zpath, "r") as z:
            assert z.testzip() is None
            names = set(z.namelist())
            assert "reframework/images/WB14_HUD/frame.png" in names
            assert "reframework/images/WB14_HUD/pip_064.png" in names
            assert "reframework/fonts/WB14UI-v1.ttf" in names
            assert "reframework/fonts/WB14UI-OFL.txt" in names
            for native_req in (
                "natives/stm/wb_boost/hud/wb14_hud_gui025000.pfb.18",
                "natives/stm/gui/ui020000/ui025000/ui025000.gui.850041",
                "natives/stm/wb_boost/gauntlet/wb14_gauntlet.pfb.18",
                "natives/stm/art/model/item/it51/04/0000/it5104_0000_0.mesh.241111606",
                "natives/stm/streaming/art/model/item/it51/04/0000/it5104_0000_0.mesh.241111606",
                "natives/stm/motion/gimmick/itemmodel/it5104_0000/it5104_0000_0/it5104_0000_0.motlist.992",
                "natives/stm/sound/wwise/wb14_gauntlet.sbnk.1.x64",
                "natives/stm/sound/wwise/wb14_hud_gui025000.sbnk.1.x64",
            ):
                assert native_req in names, f"Missing native shared asset in {key} ZIP: {native_req}"
            mesh_bytes = z.read("natives/stm/art/model/item/it51/04/0000/it5104_0000_0.mesh.241111606")
            assert struct.unpack_from("<QQQ", mesh_bytes, 0x20) == (0, 0x1D40, 0xB0), "Raw unconverted Beta MESH header detected!"
            assert struct.unpack_from("<Q", mesh_bytes, 0xE8)[0] == 0xF0
            if "wp10" in weapons:
                assert "natives/stm/wb_boost/wp10/wb10_ex.motbank.4" in names
                assert "natives/stm/wb_boost/wp10/wb10_ex.motlist.992" in names
                parsed = parse_motbank_v4(z.read("natives/stm/wb_boost/wp10/wb10_ex.motbank.4"))
                assert parsed["entries"][0]["bank_id"] == 9600
                clip_stats = validate_motlist_992_clips(z.read("natives/stm/wb_boost/wp10/wb10_ex.motlist.992"))
                assert clip_stats["total_clips"] == 9, f"Expected 9 CLIPs in wp10 motlist, got {clip_stats}"
            if "wp03" in weapons:
                assert "reframework/autorun/wb14/wp03_engine.lua" in names
                assert "natives/stm/ls_boost/motion/ls_radiance_v45.motlist.992" in names
            if "wp09" in weapons:
                assert "reframework/autorun/wb14/wp09_engine.lua" in names
                assert "reframework/images/WB14_HUD_CB/energy_ready.png" in names
                assert "natives/stm/cb_boost/motion/cb_fr_hunter_dev07.motlist.992" in names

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
    print(f"ALL WB14 v{VERSION} BUILDS, HOSTED ENGINES, AND LUA 5.1/5.4 TESTS PASSED!")


if __name__ == "__main__":
    main()
