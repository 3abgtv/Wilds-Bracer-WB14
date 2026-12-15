-- L0 camera profiles. Keep the native collision checks and original spring solver.
do
    local p={stats={switches=0}}
    mod.presentation=p
    mod.stats.presentation=p.stats
    -- x, y, z, vertical FOV, blend seconds, eye drop. Only exact framing
    -- matches are mapped. Stage labels are inferred from existing LS views.
    local views={wp03={
        cuts={0,1.2,5,42,1,0},launch={0,.9,4,45,.5,0},
        cross={0,.8,10,50,.5,0},settle={0,1.2,4.5,45,1,0}
    }}
    -- Shared by existing renderers and the GUI025000 adapter. No duplicate clock.
    function p.gauge(v,state,cost,duration)
        v.reserve=math.max(0,math.min(3,(state.reserve or 0)/cost))
        v.active=state.phase=="active";v.ending=state.phase=="ending"
        v.time=v.active and duration>0 and math.max(0,math.min(1,(state.remaining or 0)/duration)) or 0
        return v
    end
    function p.view(id,key,fallback)
        local map=views[id]
        local g=map and map[key]
        if p.stats.stage~=key or p.stats.weapon~=id then
            p.stats.stage=key;p.stats.weapon=id;p.stats.demo=g~=nil
            p.stats.switches=p.stats.switches+1
        end
        return g or fallback
    end
end
