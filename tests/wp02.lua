-- wp02 regression. Add weapon-specific cases below, using the local tick and input mocks.
local s=mod.boost.state
local n=s.serial
s.reserve=300
keyState[0x47]=true; tick(1,.016); keyState[0x47]=false; tick(2,.016)
assert(s.phase=="active" and s.reserve==200 and s.serial==n+1,"G: first activation")
s.remaining=3
padState[28]=true; padState[12]=true; tick(10,.016)
assert(s.reserve==100 and s.serial==n+2 and s.remaining>24,"L3+R3: one paid restart")
padState[28]=false; padState[12]=false; tick(2,.016)

local remaining_before_tent = s.remaining
inTentFlag = true
keyState[0x47] = true
tick(1, .016)
keyState[0x47] = false
tick(6, .1)
assert(mod.boost.in_tent and s.serial == n+2 and s.reserve == 100
    and s.remaining == remaining_before_tent, "tent: pause timer and reject restart")
inTentFlag = false
tick(1, .016)
assert(not mod.boost.in_tent and s.serial == n+2 and s.reserve == 100
    and s.remaining < remaining_before_tent, "leaving tent: resume after the rejected input expires")
inTentFlag = nil

s.reserve=99; s.remaining=4
keyState[0x47]=true; tick(1,.016); keyState[0x47]=false; tick(2,.016)
assert(s.serial==n+2 and s.reserve==99 and s.remaining<=4 and s.remaining>3,"insufficient reserve")

-- The dodge that enters JustDodge must never double as its follow-up.
do
    local p = mod.active_plugin
    local function sample(name, idx, mot, down)
        curActionShort, curActionCat, curActionIdx = name, 2, idx
        curBankId, curMotId = 20, mot
        mergedState[7] = down
        tick(1, .016)
    end
    sample("cKijinDodge", 42, 64, true)
    sample("cJustDodgeFront", 48, 86, true)
    assert(p.stats.evade_candidates == 0, "held entry dodge")
    sample("cJustDodgeFront", 48, 86, false)
    sample("cJustDodgeFront", 48, 86, true)
    tick(3, .016)
    assert(p.stats.evade_candidates == 1, "fresh dodge during front evade")
    sample("cJustDodgeFront", 48, 86, false)
    sample("cJustDodgeFront", 48, 86, true)
    assert(p.stats.evade_candidates == 1, "one candidate per action")
    sample("cJustDodgeAttack", 52, 325, false)
    sample("cJustDodgeAttack", 52, 325, true)
    sample("cJustDodge", 47, 86, false)
    sample("cJustDodge", 47, 64, true)
    sample("cJustDodge", 47, 86, false)
    weaponDrawn = false
    sample("cJustDodge", 47, 86, true)
    weaponDrawn = true
    assert(p.stats.evade_candidates == 1, "attack, wrong motion or sheathed")
    sample("cJustDodge", 47, 86, false)
    sample("cJustDodge", 47, 86, true)
    assert(p.stats.evade_candidates == 2 and s.reserve == 99 and s.serial == n+2
        and curBankId == 20 and curMotId == 86, "observe only, no extra charge")
    s.remaining = .001
    sample("cMove", 15, 39, false)
    sample("cJustDodge", 47, 86, false)
    sample("cJustDodge", 47, 86, true)
    assert(not mod.boost.is_active() and p.stats.evade_candidates == 2, "inactive")
    mergedState[7] = false
    curActionShort, curActionCat, curActionIdx, curMotId = "cIdle", 0, 0, 0
    tick(1, .016)
end

-- Frame-accurate observation: tick 83531 style switch, previous-frame cache,
-- same-number follow-ups, long holds, attacks, inactive boost, wrong motion
-- bank, other directions, and cache clearing on pause/menu/swap/boost changes.
do
    local p = mod.active_plugin
    local st = p.stats
    local bs = mod.boost.state
    local plays0 = mod.motion_player.stats.plays
    local reqs_all = actionCtrlRequests
    local function view(name, cat, idx, bank, mot)
        curActionShort, curActionCat, curActionIdx = name, cat, idx
        curBankId, curMotId = bank, mot
    end
    local function hold(on) mergedState[7] = on end
    local function step(dt) tick(1, dt or .016) end
    local function boost_on()
        bs.reserve = 300
        keyState[0x47] = true; step()
        keyState[0x47] = false; step()
        assert(mod.boost.is_active(), "setup: boost active")
    end

    hold(false); weaponDrawn = true
    view("cIdle", 0, 0, 20, 0); step()
    boost_on()

    -- 1. tick 83531 shape: previous frame cJustDodgeFront 2/48 20/86, then a
    -- fresh dodge press on the frame the native action switches to cJustDodgeLeft.
    view("cAimWalk", 1, 153, 20, 472); step()
    local presses0 = st.evade_presses
    local c0, w0, q0 = st.evade_candidates, st.evade_switched, st.evade_same_seq
    view("cKijinDodgeFront", 2, 43, 20, 64); hold(true); step()      -- entry dodge press
    assert(st.evade_presses == presses0 + 1 and st.evade_candidates == c0
        and st.last_evade.reason == "prev_not_entry", "entry press from aim walk")
    view("cJustDodgeFront", 2, 48, 20, 86); step()                   -- still held: no new edge
    hold(false); step(); step(); step()                              -- release; cache stays 2/48 20/86
    local presses1 = st.evade_presses
    local reserve1, serial1 = bs.reserve, bs.serial
    local reqs0, plays1 = actionCtrlRequests, mod.motion_player.stats.plays
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()        -- press + native switch in one frame
    assert(st.evade_candidates == c0 + 1 and st.evade_switched == w0 + 1 and st.evade_same_seq == q0,
        "same-frame switch candidate")
    assert(st.evade_presses == presses1 + 1, "press counted once")
    local rec = st.last_evade
    assert(rec and rec.event == "dodge_edge" and rec.candidate == true
        and rec.reason == "candidate_switched", "switch record flags")
    assert(rec.before and rec.before.short == "cJustDodgeFront" and rec.before.cat == 2
        and rec.before.idx == 48 and rec.before.bank == 20 and rec.before.mot == 86
        and rec.before.drawn == true, "record before state")
    assert(rec.after and rec.after.short == "cJustDodgeLeft" and rec.after.cat == 2
        and rec.after.idx == 50 and rec.after.bank == 20 and rec.after.mot == 87
        and rec.after.drawn == true, "record after state")
    assert(rec.before.seq ~= rec.after.seq, "record keeps both action sequences")
    assert(rec.boost_serial == serial1 and rec.boost_remaining and rec.boost_remaining > 0, "record boost context")
    assert(bs.reserve == reserve1 and bs.serial == serial1 and curBankId == 20 and curMotId == 87
        and actionCtrlRequests == reqs0 and mod.motion_player.stats.plays == plays1
        and not mod.motion_player.active and not mod.motion_player.pending, "observe only, never replays")
    local c1 = st.evade_candidates
    step(); step(); step()
    assert(st.evade_candidates == c1 and st.evade_presses == presses1 + 1 and st.last_evade == rec,
        "long hold after switch stays silent")
    hold(false); step()

    -- 2. Holding the button across an action switch never creates a new edge.
    view("cMove", 1, 15, 20, 40); step()
    local c2 = st.evade_candidates
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    assert(st.evade_candidates == c2 and st.last_evade.reason == "prev_not_entry", "entry press from move")
    local presses2 = st.evade_presses
    view("cJustDodgeLeft", 2, 50, 20, 87); step(); step()
    assert(st.evade_candidates == c2 and st.evade_presses == presses2, "held switch not counted")
    hold(false); step()

    -- 3. Same-number repeated dodge: once per action sequence, and again when
    -- the same name/number restarts as a new action instance (tick 86562 shape).
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodge", 2, 47, 20, 86); hold(true); step()
    assert(st.evade_candidates == c2, "entry dodge from move")
    hold(false); step()
    local c3, q3 = st.evade_candidates, st.evade_same_seq
    hold(true); step()
    assert(st.evade_candidates == c3 + 1 and st.evade_same_seq == q3 + 1, "same-sequence candidate")
    local r3 = st.last_evade
    assert(r3.reason == "candidate_same_seq" and r3.before.seq == r3.after.seq
        and r3.before.short == "cJustDodge" and r3.after.short == "cJustDodge"
        and r3.before.idx == 47 and r3.after.idx == 47, "same-sequence record")
    hold(false); step(); hold(true); step()
    assert(st.evade_candidates == c3 + 1 and st.last_evade.reason == "already_counted"
        and st.last_evade.candidate == false, "one candidate per action sequence")
    hold(false); step()
    local c4, w4 = st.evade_candidates, st.evade_switched
    local reserve4, serial4 = bs.reserve, bs.serial
    currActObj.addr = 5002                                            -- same short, new action object: seq increments
    hold(true); step()
    assert(st.evade_candidates == c4 + 1 and st.evade_switched == w4 + 1, "restarted same-number candidate")
    assert(st.last_evade.reason == "candidate_switched" and st.last_evade.before.seq ~= st.last_evade.after.seq
        and st.last_evade.before.short == "cJustDodge" and st.last_evade.after.short == "cJustDodge",
        "restart record")
    assert(bs.reserve == reserve4 and bs.serial == serial4, "restart follow-up observe only")
    hold(false); step(); hold(true); step()
    assert(st.evade_candidates == c4 + 1 and st.last_evade.reason == "already_counted"
        and st.last_evade.candidate == false, "one candidate per restarted sequence")
    hold(false); step()

    -- 4. Attacks: the attack follow-up or a normal attack never counts as a candidate.
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    local c5 = st.evade_candidates
    mergedState[0] = true
    view("cJustDodgeAttack", 2, 52, 20, 325); step()
    mergedState[0] = false; step()
    assert(st.evade_candidates == c5, "attack follow-up without dodge edge")
    view("cJustDodge", 2, 47, 20, 86); hold(true); step()
    assert(st.evade_candidates == c5 and st.last_evade.reason == "prev_not_entry", "entry from attack follow-up")
    hold(false); step()
    view("cRanbu1", 2, 19, 20, 312); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    assert(st.evade_candidates == c5 and st.last_evade.reason == "prev_not_entry", "entry from normal attack")
    hold(false); step()

    -- 5. Inactive boost: nothing counts, and expiry/restart drop the cached frame.
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodge", 2, 47, 20, 86); hold(true); step()
    hold(false); step()
    local c6 = st.evade_candidates
    bs.remaining = .001; step()
    assert(not mod.boost.is_active(), "setup: boost expired")
    local ev6, pr6, last6 = st.evade_events, st.evade_presses, st.last_evade
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c6 and st.evade_events == ev6 and st.evade_presses == pr6
        and st.last_evade == last6, "inactive boost records nothing")
    hold(false); step()
    boost_on()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    assert(st.evade_candidates == c6 and st.last_evade.reason == "prev_not_entry", "entry after restart")
    hold(false); step(); step()
    local serial0 = bs.serial
    assert(mod.boost.activate("manual"), "setup: boost restarted")
    assert(bs.serial == serial0 + 1 and mod.boost.is_active(), "setup: boost restarted")
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c6 and st.last_evade.reason == "no_prev", "cache must not cross boost restart")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    local serial_x = bs.serial
    bs.serial = serial_x + 1
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c6 and st.last_evade.reason == "boost_changed", "boost serial guard")
    bs.serial = serial_x
    hold(false); step()

    -- 6. Wrong motion bank/motion numbers, other directions and interruptions.
    view("cMove", 1, 15, 20, 40); step()
    local c7 = st.evade_candidates
    view("cJustDodgeFront", 2, 48, 21, 86); hold(true); step()        -- wrong entry bank
    hold(false); step()
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c7 and st.last_evade.reason == "prev_not_entry", "wrong entry bank")
    hold(false); step()
    view("cJustDodgeFront", 2, 48, 20, 64); step()                    -- wrong entry motion
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c7 and st.last_evade.reason == "prev_not_entry", "wrong entry motion")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    view("cJustDodgeLeft", 2, 50, 21, 87); hold(true); step()         -- wrong follow-up bank
    assert(st.evade_candidates == c7 and st.last_evade.reason == "after_not_followup", "wrong follow-up bank")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    view("cJustDodgeLeft", 2, 50, 20, 86); hold(true); step()         -- wrong follow-up motion
    assert(st.evade_candidates == c7 and st.last_evade.reason == "after_not_followup", "wrong follow-up motion")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    weaponDrawn = false
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c7 and st.last_evade.reason == "not_drawn", "sheathed press")
    hold(false); step()
    weaponDrawn = true
    view("cMove", 1, 15, 20, 40); step()
    weaponDrawn = false
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    weaponDrawn = true
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c7 and st.last_evade.reason == "prev_not_drawn", "previous frame sheathed")
    hold(false); step()
    -- Side-direction just-dodges are confirmed entry states as well.
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()         -- left entry from move (not from family)
    assert(st.evade_candidates == c7 and st.last_evade.reason == "prev_not_entry", "left entry from move")
    hold(false); step(); step()
    local reserve7, serial7 = bs.reserve, bs.serial
    view("cJustDodge", 2, 47, 20, 86); hold(true); step()             -- left -> neutral switch
    assert(st.evade_candidates == c7 + 1 and st.last_evade.reason == "candidate_switched"
        and st.last_evade.before.short == "cJustDodgeLeft" and st.last_evade.before.idx == 50
        and st.last_evade.before.bank == 20 and st.last_evade.before.mot == 87
        and st.last_evade.after.short == "cJustDodge" and st.last_evade.after.idx == 47
        and st.last_evade.before.seq ~= st.last_evade.after.seq, "left-entry switch candidate")
    assert(bs.reserve == reserve7 and bs.serial == serial7, "left-entry observe only")
    hold(false); step()
    local c8 = st.evade_candidates
    local reserve8, serial8 = bs.reserve, bs.serial
    view("cJustDodgeRight", 2, 51, 20, 88); hold(true); step()        -- confirmed right-direction follow-up
    assert(st.evade_candidates == c8 + 1 and st.last_evade.reason == "candidate_switched"
        and st.last_evade.before.short == "cJustDodge" and st.last_evade.after.short == "cJustDodgeRight"
        and st.last_evade.after.idx == 51 and st.last_evade.after.bank == 20 and st.last_evade.after.mot == 88
        and st.last_evade.before.seq ~= st.last_evade.after.seq, "side-direction follow-up")
    assert(bs.reserve == reserve8 and bs.serial == serial8, "side-direction observe only")
    hold(false); step()
    -- cJustDodgeFront as the switched-to action is also part of the confirmed family.
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodge", 2, 47, 20, 86); hold(true); step()
    hold(false); step()
    local c8b, w8b = st.evade_candidates, st.evade_switched
    local reserve8b, serial8b = bs.reserve, bs.serial
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    assert(st.evade_candidates == c8b + 1 and st.evade_switched == w8b + 1
        and st.last_evade.reason == "candidate_switched", "front follow-up candidate")
    assert(st.last_evade.before.short == "cJustDodge" and st.last_evade.after.short == "cJustDodgeFront"
        and st.last_evade.after.idx == 48 and st.last_evade.after.bank == 20 and st.last_evade.after.mot == 86
        and st.last_evade.before.seq ~= st.last_evade.after.seq, "front follow-up record")
    assert(bs.reserve == reserve8b and bs.serial == serial8b, "front follow-up observe only")
    hold(false); step()
    -- Category and index guards on both sides of the match.
    view("cMove", 1, 15, 20, 40); step()
    local c8c = st.evade_candidates
    view("cJustDodgeFront", 1, 48, 20, 86); hold(true); step()        -- wrong entry category
    hold(false); step()
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c8c and st.last_evade.reason == "prev_not_entry", "entry category guard")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 49, 20, 86); hold(true); step()        -- wrong entry index
    hold(false); step()
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c8c and st.last_evade.reason == "prev_not_entry", "entry index guard")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    view("cJustDodgeLeft", 1, 50, 20, 87); hold(true); step()         -- wrong follow-up category
    assert(st.evade_candidates == c8c and st.last_evade.reason == "after_not_followup", "follow-up category guard")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    view("cJustDodgeLeft", 2, 49, 20, 87); hold(true); step()         -- wrong follow-up index
    assert(st.evade_candidates == c8c and st.last_evade.reason == "after_not_followup", "follow-up index guard")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeRight", 2, 51, 20, 88); hold(true); step()        -- right entry from move (not from family)
    assert(st.evade_candidates == c8c and st.last_evade.reason == "prev_not_entry", "right entry from move")
    hold(false); step(); step()
    local c8d, w8d = st.evade_candidates, st.evade_switched
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()         -- right -> left switch (real n=95 shape)
    assert(st.evade_candidates == c8d + 1 and st.evade_switched == w8d + 1
        and st.last_evade.reason == "candidate_switched"
        and st.last_evade.before.short == "cJustDodgeRight" and st.last_evade.before.idx == 51
        and st.last_evade.before.bank == 20 and st.last_evade.before.mot == 88
        and st.last_evade.after.short == "cJustDodgeLeft" and st.last_evade.after.idx == 50
        and st.last_evade.after.bank == 20 and st.last_evade.after.mot == 87, "right-entry switch candidate")
    hold(false); step()
    -- Side-direction states keep their own bank/motion guards.
    view("cMove", 1, 15, 20, 40); step()
    local c8e = st.evade_candidates
    view("cJustDodgeLeft", 2, 50, 20, 86); hold(true); step()         -- left with wrong motion
    hold(false); step()
    view("cJustDodge", 2, 47, 20, 86); hold(true); step()
    assert(st.evade_candidates == c8e and st.last_evade.reason == "prev_not_entry", "left entry motion guard")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeRight", 2, 51, 21, 88); hold(true); step()        -- right with wrong bank
    hold(false); step()
    view("cJustDodge", 2, 47, 20, 86); hold(true); step()
    assert(st.evade_candidates == c8e and st.last_evade.reason == "prev_not_entry", "right entry bank guard")
    hold(false); step()
    view("cAimWalk", 1, 153, 20, 472); step()
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()         -- directional entry straight from aim walk
    assert(st.evade_candidates == c8e and st.last_evade.reason == "prev_not_entry", "aim-walk entry")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    local c9 = st.evade_candidates
    view("cMove", 1, 15, 20, 40); step()                              -- interrupted (e.g. hit) before the press
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c9 and st.last_evade.reason == "prev_not_entry", "interrupted previous frame")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    view("cMove", 1, 15, 20, 40); hold(true); step()                  -- unrelated action on the press frame
    assert(st.evade_candidates == c9 and st.last_evade.reason == "after_not_followup", "unrelated switch")
    hold(false); step()

    -- 7. Pause/tent, menu/UI/capture and weapon swap clear the cached previous frame.
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    local c10, p10, e10 = st.evade_candidates, st.evade_presses, st.evade_events
    inTentFlag = true; step()
    inTentFlag = false
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c10 and st.last_evade.reason == "no_prev" and st.last_evade.candidate == false
        and st.evade_presses == p10 + 1 and st.evade_events == e10 + 1, "tent pause clears cache")
    hold(false); step()
    -- Game pause via app.PlayerManager._IsCurrentFramePause clears it too.
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    local c10p, p10p, e10p = st.evade_candidates, st.evade_presses, st.evade_events
    local frame_paused = true
    mod.cache.pm.get_field = function(_, k)
        if k == "_IsCurrentFramePause" then return frame_paused end
    end
    step()
    frame_paused = false
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c10p and st.last_evade.reason == "no_prev"
        and st.evade_presses == p10p + 1 and st.evade_events == e10p + 1, "frame pause clears cache")
    mod.cache.pm.get_field = nil
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    local c10b, p10b, e10b = st.evade_candidates, st.evade_presses, st.evade_events
    local saved_tick = p.on_tick
    p.on_tick = nil; step(); p.on_tick = saved_tick          -- plugin did not observe one frame
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c10b and st.last_evade.reason == "not_continuous"
        and st.evade_presses == p10b + 1 and st.evade_events == e10b + 1, "skipped frame")
    hold(false); step()
    -- UpdateBehavior stalling (pause/focus loss) also breaks the frame gap.
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    local c10c, p10c, e10c = st.evade_candidates, st.evade_presses, st.evade_events
    now = now + 1.0
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c10c and st.last_evade.reason == "not_continuous"
        and st.evade_presses == p10c + 1 and st.evade_events == e10c + 1, "stalled frame")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    local c11, p11, e11, last11 = st.evade_candidates, st.evade_presses, st.evade_events, st.last_evade
    menuOpen = true; step()
    menuOpen = false
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()   -- stale close-frame edge is dropped
    assert(st.evade_candidates == c11 and st.evade_presses == p11 and st.evade_events == e11
        and st.last_evade == last11, "menu open clears cache and drops close-frame edge")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    local c11b, p11b, e11b, last11b = st.evade_candidates, st.evade_presses, st.evade_events, st.last_evade
    mod.ui.window_open = true; step()
    mod.ui.window_open = false
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c11b and st.evade_presses == p11b and st.evade_events == e11b
        and st.last_evade == last11b, "standalone UI clears cache and drops close-frame edge")
    hold(false); step()
    view("cMove", 1, 15, 20, 40); step()
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    hold(false); step()
    local c12, p12, e12, last12 = st.evade_candidates, st.evade_presses, st.evade_events, st.last_evade
    local reserve12 = bs.reserve
    wpType = 4; tick(2, .016)
    assert(mod.active_plugin == nil and not mod.boost.is_active() and not p.ready, "swap out")
    wpType = 2; tick(2, .016)
    assert(mod.active_plugin == p and p.ready and not mod.boost.is_active()
        and math.abs(bs.reserve - reserve12) < .1, "swap back")
    view("cJustDodgeLeft", 2, 50, 20, 87); hold(true); step()
    assert(st.evade_candidates == c12 and st.evade_presses == p12 and st.evade_events == e12
        and st.last_evade == last12, "weapon swap clears cache; inactive press records nothing")
    hold(false); step()
    boost_on()
    local c13 = st.evade_candidates
    view("cJustDodgeFront", 2, 48, 20, 86); hold(true); step()
    assert(st.evade_candidates == c13 and st.last_evade.reason == "no_prev", "activation after swap starts clean")
    hold(false); step()
    -- counted_seq is reset by teardown/activation: the same action sequence counts again.
    view("cMove", 1, 15, 20, 40); hold(false); step()
    view("cJustDodge", 2, 47, 20, 86); hold(true); step()
    hold(false); step()
    local c14, q14 = st.evade_candidates, st.evade_same_seq
    hold(true); step()
    assert(st.evade_candidates == c14 + 1 and st.evade_same_seq == q14 + 1, "same-sequence before swap")
    hold(false); step()
    local seq_kept = mod.input.action_seq
    wpType = 4; tick(2, .016)
    wpType = 2; tick(2, .016)
    assert(mod.input.action_seq == seq_kept and curActionShort == "cJustDodge", "same action survived swap")
    boost_on()
    step()
    local c15 = st.evade_candidates
    hold(true); step()
    assert(st.evade_candidates == c15 + 1 and st.last_evade.reason == "candidate_same_seq",
        "activation reset counted sequence")
    hold(false); step()

    -- 8. Counters, bounded record log and JSON-safe record fields.
    assert(st.evade_candidates == st.evade_same_seq + st.evade_switched, "candidate totals")
    assert(st.evade_candidates == 11, "expected candidate total")
    view("cMove", 1, 15, 20, 40); hold(false); step()
    local events0 = st.evade_events
    local presses3 = st.evade_presses
    for i = 1, 30 do hold(true); step(); hold(false); step() end
    assert(st.evade_events == events0 + 30 and st.evade_presses == presses3 + 30, "press/event counters")
    assert(#st.evade_log == 24, "log keeps the newest 24 records")
    assert(st.evade_log[#st.evade_log] == st.last_evade, "newest record is last")
    assert(st.evade_log[1].n == st.evade_events - 23, "contiguous newest window")
    local reason_total = 0
    for _, count in pairs(st.evade_reasons) do reason_total = reason_total + count end
    assert(reason_total == st.evade_events, "reason totals")
    assert(st.last_evade.reason == "prev_not_entry" and st.last_evade.candidate == false, "loop record reason")
    local last = st.last_evade
    assert(type(last.before.short) == "string" and last.before.short == "cMove"
        and last.before.cat == 1 and last.before.idx == 15 and last.before.bank == 20 and last.before.mot == 40
        and last.after.short == "cMove" and type(last.after.drawn) == "boolean"
        and last.before.hunter == nil and last.before.ticks == nil, "JSON-safe record views")
    assert(last.boost_serial == bs.serial and mod.motion_player.stats.plays == plays0
        and actionCtrlRequests == reqs_all, "no motion replay or action request in tests")

    bs.remaining = .001; step()
    assert(not mod.boost.is_active(), "cleanup: boost inactive")
    hold(false); weaponDrawn = true
    curActionShort, curActionCat, curActionIdx = "cIdle", 0, 0
    curBankId, curMotId = 20, 0
    currActObj.addr = 5001
    inTentFlag = nil
    tick(1, .016)
end
