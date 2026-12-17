-- First-stage evade observations adapted from 3abgtv's PR #4 (28ebc79).
-- The retail action, index and motion must agree on BOTH sides of the edge.
local family={
    cJustDodge      ={47,86},
    cJustDodgeFront ={48,86},
    cJustDodgeLeft  ={50,87},
    cJustDodgeRight ={51,88},
}
local function matches(s)
    local spec=family[s.short]
    return spec and s.cat==2 and s.idx==spec[1] and s.bank==20 and s.mot==spec[2]
end

local function snapshot(s)
    return {
        at=s.time,tick=s.frame_index,epoch=s.epoch,serial=s.serial,seq=s.action_seq,
        drawn=s.weapon_drawn,short=s.action_name,cat=s.action_category,idx=s.action_index,
        bank=s.motion_bank,mot=s.motion_id,frame=s.motion_frame,continuous=s.motion_continuous,
    }
end

local function classify(before,after,counted)
    if after.drawn==false then return "not_drawn" end
    if not after.drawn then return "incomplete" end
    if not before then return "no_prev" end
    if before.epoch~=after.epoch or before.tick+1~=after.tick
        or after.at<before.at or after.at-before.at>.25 then return "not_continuous" end
    if before.serial~=after.serial then return "boost_changed" end
    if not before.drawn then return "prev_not_drawn" end
    if not after.continuous then return "motion_changed" end
    if not matches(before) then return "prev_not_entry" end
    if not matches(after) then
        return before.seq==after.seq and "after_not_entry" or "after_not_followup"
    end
    if after.seq==counted then return "already_counted" end
    if after.seq<before.seq then return "not_continuous" end
    if after.seq~=before.seq then return "candidate_switched" end
    if before.short~=after.short or after.frame<before.frame then return "uncertain_action" end
    return "candidate_same_seq"
end

local function record(state,before,after)
    local reason=classify(before,after,state.counted_seq)
    local same=reason=="candidate_same_seq"
    local candidate=same or reason=="candidate_switched"
    state.evade_presses=state.evade_presses+1
    state.evade_events=state.evade_events+1
    local reasons=state.evade_reasons
    reasons[reason]=(reasons[reason] or 0)+1
    if candidate then
        state.counted_seq=after.seq
        state.evade_candidates=state.evade_candidates+1
        if same then state.evade_same_seq=state.evade_same_seq+1
        else state.evade_switched=state.evade_switched+1 end
    end
    local entry={n=state.evade_events,at=after.at,event="dodge_edge",reason=reason,
        candidate=candidate,boost_serial=after.serial,before=before,after=after}
    local log=state.evade_log
    if #log>=24 then table.remove(log,1) end
    log[#log+1]=entry
    state.last_evade=entry
end

return function(state,sample)
    if not state.evade_log then
        state.evade_candidates,state.evade_same_seq,state.evade_switched=0,0,0
        state.evade_presses,state.evade_events=0,0
        state.evade_log,state.evade_reasons={},{}
    end
    state.frame_index=sample.frame_index
    state.epoch=sample.epoch
    state.serial=sample.serial
    state.gauge=sample.gauge
    state.condition=sample.condition
    state.hud_mode=sample.hud_mode
    if sample.request then state.last_request=sample.request end
    if sample.boost_pressed then
        state.presses=(state.presses or 0)+1
    end
    -- An input, a gauge change or attachment mid-boost cannot prove an activation.
    if not sample.active or not sample.serial or not sample.continuous then
        state.previous=nil
        return
    end
    local after=snapshot(sample)
    local before=state.previous
    if sample.transition~="active" then before=nil end
    if sample.dodge_pressed then record(state,before,after) end
    -- A failed native read breaks the pair even if the next sample is valid.
    state.previous=after.drawn~=nil and after or nil
end
