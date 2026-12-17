-- PR #8 classifies the last sampled pre-press frame in retail bank 20.
-- These are reporting bins. There is no window, activation or follow-up here.
local function bin(frame)
    if frame<35 then return "below35" end
    if frame<48 then return "from35" end
    if frame<50 then return "from48" end
    return "from50"
end
return function(state,s)
    if not state.bins then
        state.bins={below35=0,from35=0,from48=0,from50=0}
        state.edges,state.paired,state.retail,state.bank520=0,0,0,0
    end
    if s.dodge_pressed then
        state.edges=state.edges+1
        if s.motion_continuous then
            state.paired=state.paired+1
            if state.bank==20 and state.motion>=86 and state.motion<=88 then
                state.retail=state.retail+1
                local key=bin(state.at)
                state.bins[key]=state.bins[key]+1
            elseif state.bank==520 then state.bank520=state.bank520+1 end
        end
    end
    state.bank,state.motion,state.at=s.motion_bank,s.motion_id,s.motion_frame
end
