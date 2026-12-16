-- L0 combat policy. No native callbacks or secondary timer.
do
    local rules={payments=0,duplicates=0}
    -- Physical motion values only. Never apply a second author or global attack bonus.
    rules.demo={wp03={
        bonus=1, double=20, rapid=18, dash=32, finish={105,135,165,195,240},
        iai={blade={[17]=19,[19]=21,[31]=33,[39]=41},delayed={[55]=58,[72]=75,[86]=89}},
        flash=140,whirl=42,follow_first=40,follow_second=45
    },wp09={bonus=1,saed=1,blast=162,regen={[2]=10,[3]=20,[4]=40,[5]=60}},
       wp10={tornado=118/70,desc=162/144,desc_hits={[32]=35,[12]=16,[18]=21,[46]=48},thrust=135/107,jump=56/42,
             spiral=97/144,combo=117/36}}
    function rules.phials(spent)
        return math.max(0,math.min(5,math.floor((tonumber(spent) or 0)+.00001)))
    end
    function rules.cb_sword(spec,record)
        local extra=(spec.id==906 or spec.id==907) and rules.phials(record and record.spent) or 0
        return spec.mv*(1+.05*extra)/spec.base
    end
    function rules.ls_contact(phase,stage,route)
        local t=rules.demo.wp03
        if phase=="release" then return route=="whirl" and t.whirl or t.flash end
        if stage=="follow_finish" then return t.follow_first end
        if stage=="follow_second" then return t.follow_second end
    end
    mod.rules=rules
    mod.stats.combat_rules=rules
    function rules.reward(add,points)
        -- The caller owns Focus, caps and event deduplication. No timer access.
        return add(points),0
    end
    function rules.cost(id,action)
        if id=="wp03" and action=="double" then return mod.cfg.ls_double_cost or 40 end
        return nil
    end
    function rules.required(cost,rate,free)
        if free then return 0 end
        if type(rate)~="number" or not (rate>=0 and rate<math.huge) then rate=1 end
        return cost*rate
    end
    function rules.pay_trigger(ticket,stamina)
        if ticket.wb14_paid then rules.duplicates=rules.duplicates+1;return false end
        ticket.wb14_paid=true
        stamina:call("requestUseStaminaTrigger(System.Single)",ticket.cost+0.0)
        rules.payments=rules.payments+1
        return true
    end
    -- Carrier conversion and buff multiplier are separate. No final damage rounding here.
    function rules.physical(base,buff,motion,divisor)
        local v=base*buff*(motion or 1)
        if divisor then return v/divisor end
        return v
    end
end
