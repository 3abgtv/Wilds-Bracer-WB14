"""Offline Lua 5.1 & Lua 5.4 verification for wb14_input_probe.lua."""
from __future__ import annotations

import sys
from pathlib import Path

WB14_ROOT = Path(__file__).resolve().parent.parent
PHASE2_ALL_WP = WB14_ROOT.parent / "phase2" / "all_weapons"
if str(PHASE2_ALL_WP) not in sys.path:
    sys.path.insert(0, str(PHASE2_ALL_WP))

from test_all_weapons import _run_lua
from lupa.lua54 import LuaRuntime

PROBE_PATH = WB14_ROOT / "tools" / "wb14_input_probe.lua"

MOCK_PRELUDE = r'''
local now = 100.0
os.clock = function() return now end

local saved = {}
local function deepcopy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, val in pairs(v) do out[k] = deepcopy(val) end
    return out
end
json = {
    dump_file = function(path, tbl)
        saved[path] = deepcopy(tbl)
        return true
    end,
    load_file = function(path)
        return deepcopy(saved[path])
    end,
}

local keyDown = {}
reframework = {
    is_key_down = function(_, vk) return keyDown[vk] == true end,
    is_drawing_ui = function() return false end,
}

local clickOnce = {}
local uiLog = {}
imgui = {
    tree_node = function() return true end,
    tree_pop = function() end,
    text = function(s) uiLog[#uiLog + 1] = tostring(s) end,
    button = function(lbl)
        if clickOnce[lbl] then
            clickOnce[lbl] = nil
            return true
        end
        return false
    end,
    same_line = function() end,
    checkbox = function(_, v) return false, v end,
    separator = function() end,
}

local hooks = { update = nil, draw_ui = nil, reset = nil }
re = {
    on_application_entry = function(name, fn)
        if name == "UpdateBehavior" then hooks.update = fn end
    end,
    on_draw_ui = function(fn) hooks.draw_ui = fn end,
    on_script_reset = function(fn) hooks.reset = fn end,
}

local playerPresent = false
local wpType = 10
local wpDrawn = false
local actAddr = 1001
local actFull = "app.cHunterWp10ActionIdle"
local actCat, actIdx = 0, 1
local bankId, motId, motFrame, motEnd = 0, 0, 10.0, 100.0
local pos = { x = 1.0, y = 0.0, z = 2.0 }
local mergedState = {}
local padState = {}
local cmdState = {}

local function make_vstream(tbl)
    return {
        get_field = function(_, f) return false end,
        call = function(_, m, idx)
            if m == "getKey" then
                return { call = function(_, km) return km == "get_On" and (tbl[idx] == true) end }
            end
        end,
    }
end

local mergedStream = make_vstream(mergedState)
local padStream = make_vstream(padState)

local ccObj = {
    call = function(_, m, arg)
        if m == "get_MergedVirtualInput" then return mergedStream end
        if m == "get_VirtualInput" then return padStream end
        if m == "checkCommand" then return cmdState[arg] == true end
    end,
}
local masterObj = { call = function(_, m) if m == "get_CommandController" then return ccObj end end }
local holderObj = { call = function(_, m) if m == "get_Master" then return masterObj end end }
local ctrlObj = { call = function(_, m) if m == "get_ControllerEntityHolder" then return holderObj end end }

local layerObj = {
    call = function(_, m)
        if m == "get_MotionBankID" then return bankId end
        if m == "get_MotionID" then return motId end
        if m == "get_Frame" then return motFrame end
        if m == "get_EndFrame" then return motEnd end
    end,
}
local motComp = { call = function(_, m, idx) if m == "getLayer" and idx == 0 then return layerObj end end }
local trObj = { call = function(_, m) if m == "get_Position" then return pos end end }
local goObj = {
    call = function(_, m, arg)
        if m == "getComponent" then return motComp end
        if m == "get_Transform" then return trObj end
    end,
}
local actObj = {
    get_address = function() return actAddr end,
    get_type_definition = function() return { get_full_name = function() return actFull end } end,
}
local baseActCtrl = {
    call = function(_, m)
        if m == "get_CurrentAction" then return actObj end
        if m == "get_CurrentActionID" then return { _Category = actCat, _Index = actIdx } end
    end,
}
local hunterObj = {
    get_address = function() return 1001 end,
    call = function(_, m)
        if m == "get_IsMaster" then return true end
        if m == "get_IsUserControl" then return true end
        if m == "get_WeaponType" then return wpType end
        if m == "get_IsWeaponOn" then return wpDrawn end
        if m == "get_BaseActionController" then return baseActCtrl end
    end,
}
local playerObj = {
    call = function(_, m)
        if m == "get_Character" then return hunterObj end
        if m == "get_Controller" then return ctrlObj end
        if m == "get_Object" then return goObj end
    end,
}

local padMap = {
    ATTACK_00 = 0, ATTACK_01 = 1, ATTACK_SP = 2, ATTACK_SP_B = 3,
    DODGE = 7, DASH = 8, DASH_TOGGLE = 9, WEAPON_OFF = 10,
    CAMERA_LOCK_CHANGE = 11, SLINGER_SHOOT = 12,
}
local cmdMap = {
    DODGE = 100, DODGE_ATTACK_03 = 101, ATTACK_SP_02 = 102,
    ATTACK_00 = 103, ATTACK_01 = 104, ATTACK_SP = 105, ATTACK_00_01 = 106,
}
local mkbMap = { ATTACK_SP = 200, DODGE = 201 }
local rawMap = { SIDE_2 = 300, SPACE = 301 }

local function make_fields(tbl)
    local out = {}
    for k, v in pairs(tbl) do
        local fk, fv = k, v
        out[#out + 1] = {
            is_static = function() return true end,
            get_name = function() return fk end,
            get_data = function() return fv end,
        }
    end
    return out
end

local guidSp = { call = function(_, m) return m == "ToString" and "guid-m5" end }
local guidDg = { call = function(_, m) return m == "ToString" and "guid-space" end }
local rawEntries = {
    { call = function(_, m) if m == "get_InstanceGuid" then return guidSp elseif m == "get_Key" then return 300 end end },
    { call = function(_, m) if m == "get_InstanceGuid" then return guidDg elseif m == "get_Key" then return 301 end end },
}
local mkbEntries = {
    { call = function(_, m)
        if m == "get_Define" then return 200 end
        if m == "get_Key" then return { get_size = function() return 1 end, get_element = function() return guidSp end } end
    end },
    { call = function(_, m)
        if m == "get_Define" then return 201 end
        if m == "get_Key" then return { get_size = function() return 1 end, get_element = function() return guidDg end } end
    end },
}

local playerMgr = {
    call = function(_, m)
        if m == "getMasterPlayer" then return playerPresent and playerObj or nil end
    end,
}
local inputMgr = {
    call = function(_, m)
        if m == "get_RawKeyDefinitonMkb" then
            return { call = function(_, vm) return { get_size = function() return #rawEntries end, get_element = function(_, i) return rawEntries[i + 1] end } end }
        elseif m == "get_MkbPlayerGameKeyDefData" then
            return { call = function(_, vm) return { call = function(_, cm, idx) if cm == "get_Count" then return #mkbEntries end if cm == "get_Item" then return mkbEntries[idx + 1] end end } end }
        end
    end,
}

local function make_td(tbl)
    return {
        get_field = function(_, n)
            if tbl[n] ~= nil then return { get_data = function() return tbl[n] end } end
            return nil
        end,
        get_fields = function() return make_fields(tbl) end,
    }
end

sdk = {
    typeof = function(name) return "TYPE:" .. name end,
    find_type_definition = function(name)
        if name == "app.PlayerKey.PAD" then return make_td(padMap) end
        if name == "app.PlayerCommand.TYPE" then return make_td(cmdMap) end
        if name == "app.PlayerKey.MKB" then return make_td(mkbMap) end
        if name == "ace.ACE_MKB_KEY.INDEX_Fixed" then return make_td(rawMap) end
        return nil
    end,
    get_managed_singleton = function(name)
        if name == "app.PlayerManager" then return playerMgr end
        if name == "app.GameInputManager" then return inputMgr end
        return nil
    end,
    get_native_field = function() return nil end,
}

_G.WildsBracer_ALL = {
    GLOBAL_KEY = "WildsBracer_ALL",
    VERSION = "0.9.5",
    alive = true,
    stats = { ready = true, errors = 0, player = { active_name = "操虫棍 (Insect Glaive)" } },
    cfg = {
        enabled = true, ui_toggle_key = 0x77, boost_key = 0x47, driver_key = 0x5A, reset_key = 0x08,
        dodge_delay_scope = 1, dodge_delay_ms = 60, input_buffer = 0.35,
    },
    boost = { state = { phase = "normal", reserve = 250.4 } },
    dodge_delay = { state = nil, stats = { started = 0, chord_upgraded = 0, fallback_dodges = 0, blocked_early_dodge = 0 } },
    input = { buf = nil, followup = nil, ex_tag = nil },
    motion_player = { active = nil, pending = nil },
    active_plugin = { id = "wp10", state = { stage = nil } },
    ui = { window_open = false },
}
'''

ASSERT_TAIL = r'''
assert(_G.WB14_OperationProbe, "Probe global missing")
local p = _G.WB14_OperationProbe

-- 1. Title screen: no player yet
hooks.update()
assert(p.started == false, "Should wait silently without player")
assert(saved["wb14_op_probe_latest.json"] == nil, "Should not dump on title screen")

-- 2. Enter training with drawn Wp10 (must stay silent during 1.5s stabilization, then start)
playerPresent = true
wpDrawn = true
for _ = 1, 14 do
    now = now + 0.12
    hooks.update()
end
assert(p.started == true, "Should start after 1.5s / 10+ stable samples")

-- 3. Physical Mouse5 + Space + merged.ATTACK_SP + merged.DODGE + checkCommand edge
keyDown[0x06] = true
keyDown[0x20] = true
mergedState[2] = true
mergedState[7] = true
cmdState[101] = true
_G.WildsBracer_ALL.dodge_delay.state = { mode = "delaying" }
_G.WildsBracer_ALL.dodge_delay.stats.started = 1
now = now + 0.016
hooks.update()

-- 4. Upgrade to chord + change action/motion/pos
_G.WildsBracer_ALL.dodge_delay.state = { mode = "chord", partner = "special" }
_G.WildsBracer_ALL.dodge_delay.stats.chord_upgraded = 1
_G.WildsBracer_ALL.boost.state.phase = "boosted"
actAddr = 2002
actFull = "app.cHunterWp10ActionVault"
actCat, actIdx = 2, 15
bankId, motId, motFrame = 9600, 8, 12.5
pos = { x = 4.0, y = 1.5, z = 6.0 }
keyDown[0x20] = false
mergedState[7] = false
cmdState[101] = false
now = now + 0.04
hooks.update()

-- 5. UI draw + click Drop Marker + final script reset flush
clickOnce["Drop Marker###WB14_ProbeMark"] = true
hooks.draw_ui()
now = now + 0.05
hooks.reset()

local latest = saved["wb14_op_probe_latest.json"]
local sess = saved[p.session_file]
assert(latest ~= nil, "Missing latest dump")
assert(sess ~= nil, "Missing session dump")
assert(latest.event_count == #latest.events and latest.event_count >= 10, "Unexpected event count: " .. tostring(latest.event_count))

local seenTypes = {}
local sawM5Key, sawSpMerged, sawDist = false, false, false
for _, ev in ipairs(latest.events) do
    seenTypes[ev.type] = true
    if ev.type == "key_edge" and ev.key == "Mouse5" and ev.down == true then sawM5Key = true end
    if ev.type == "vkey_edge" and ev.stream == "merged" and ev.name == "ATTACK_SP" and ev.on == true then sawSpMerged = true end
    if ev.type == "action" and ev.short == "cHunterWp10ActionVault" and ev.delta_dist and ev.delta_dist > 1.0 then sawDist = true end
end

for _, req in ipairs({"key_edge", "vkey_edge", "cmd_edge", "weapon", "action", "motion", "wb14", "mark"}) do
    assert(seenTypes[req], "Missing expected event type: " .. req)
end
assert(sawM5Key, "Missing Mouse5 physical edge")
assert(sawSpMerged, "Missing merged.ATTACK_SP edge")
assert(sawDist, "Missing action delta_dist")
assert(latest.meta and latest.meta.mkb_bindings and latest.meta.mkb_bindings["Mouse5"], "Missing Mouse5 MKB binding in meta")
assert(latest.meta.wb14_snapshot and latest.meta.wb14_snapshot.version == "0.9.5", "Missing wb14 snapshot in meta")
assert(p.cancelled == true, "Probe should mark cancelled on reset")
'''


def main() -> None:
    probe_src = PROBE_PATH.read_text(encoding="utf-8")
    combined = "\n".join([MOCK_PRELUDE, probe_src, ASSERT_TAIL])

    print("Running probe verification in Lua 5.1...")
    _run_lua(combined, "wb14_input_probe (Lua 5.1)")
    print("PASS: Lua 5.1")

    print("Running probe verification in Lua 5.4...")
    lua54 = LuaRuntime(unpack_returned_tuples=True)
    lua54.execute(combined)
    print("PASS: Lua 5.4")


if __name__ == "__main__":
    main()
