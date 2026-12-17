-- Injected after the existing player harness. No in-game callbacks or new
-- gesture IDs. Only the weapon fixture below can touch an existing test ledger.
local gate_factory=(function()
-- DRAFT_INTENT
end)()
assert(not pcall(gate_factory,"wp03") and not pcall(gate_factory,"wp02"))
local name=route
local id=tonumber(name:sub(3))
wpType=id;assert(mod.sync_player())
local active=mod.active_plugin
assert(active.id==name and active.bracer.hud=="catalog")
local ledger=id==9 and o.state or s
local cost,seconds=id==9 and 100 or 200,id==9 and 25 or 24
local policy=b.policy
policy.stop(ledger,"fixture")
ledger.reserve=cost*2.5
ledger.serial=ledger.serial or 0
local gate=gate_factory(name)
local frame=1
local function sample(g,z)
    return {weapon=mod.active_plugin.id,generation=mod.stats.player.generation,
        frame=frame,serial=ledger.serial,available=mod.input_weapon_is_current(hunterObj)
            and not b.paused and not b.in_tent,can_pay=policy.can_pay(ledger,true),
        boost_pressed=g==true,driver_pressed=z==true}
end
local function next_frame(g,z)
    frame=frame+1
    return sample(g,z)
end
-- This window exists only for the simulation. No production timing is inferred.
local function offer(v) return gate.offer(v,v.frame+3) end
local function expect(reason,ok,value) assert(not ok and value==reason,tostring(value)) end
local function charged(ticket)
    local n,serial=ledger.reserve,ledger.serial
    local v=next_frame()
    assert(gate.resolve(v,ticket,"confirmed_entry"))
    -- Simulate a synchronous re-entry before the ledger has changed.
    assert(not gate.resolve(v,ticket,"confirmed_entry"))
    assert(policy.pay(ledger,1,"offline_weapon",true))
    near(ledger.reserve,n-cost);near(ledger.remaining,seconds)
    assert(ledger.serial==serial+1 and ledger.phase=="active")
    assert(not gate.resolve(sample(),ticket,"confirmed_entry"))
    assert(mod.stats.errors==0,mod.stats.error)
end
local mode=player_case
local initial=ledger.serial
if mode=="activation" or mode=="restart" or mode=="ordinary" then
    local g=assert(offer(sample(true)))
    assert(g.kind=="boost")
    expect("waiting",gate.resolve(sample(),g,"submitted"))
    expect("duplicate",offer(sample(true)))
    near(ledger.reserve,cost*2.5)
    charged(g)
    ledger.remaining=7.25
    if mode=="restart" then
        local next_g=assert(offer(next_frame(true)))
        assert(next_g.id~=g.id)
        expect("unmatched",gate.resolve(sample(),g,"confirmed_entry"))
        charged(next_g)
        near(ledger.reserve,cost*.5)
        expect("ineligible",offer(next_frame(true)))
        near(ledger.remaining,seconds)
    else
        expect("no_edge",offer(next_frame()))
        near(ledger.remaining,7.25)
        if mode=="ordinary" then
            assert(not policy.pay(ledger,1,"ordinary",false))
            near(ledger.reserve,cost*1.5);near(ledger.remaining,7.25)
        end
    end
elseif mode=="draw" or mode=="both" then
    local z=assert(offer(sample(mode=="both",true)))
    assert(z.kind=="driver")
    expect("waiting",gate.resolve(sample(),z,"submitted"))
    expect("waiting",gate.resolve(next_frame(),z,"drawn"))
    near(ledger.reserve,cost*2.5)
    assert(ledger.serial==initial and ledger.phase=="inactive")
    expect("busy",offer(next_frame(true)))
    charged(z)
elseif mode=="empty" then
    ledger.reserve=cost-.01
    expect("ineligible",offer(sample(false,true)))
    near(ledger.reserve,cost-.01);assert(ledger.serial==initial)
elseif mode=="bad_fields" then
    local v=sample(true)
    expect("invalid_window",gate.offer(v,0/0))
    v=next_frame(true);v.generation=1.5;expect("unavailable",offer(v))
    v=next_frame(true);v.can_pay=nil;expect("ineligible",offer(v))
    v=next_frame(true);v.available=nil;expect("unavailable",offer(v))
    v=next_frame(true);v.serial=math.huge;expect("unavailable",offer(v))
    v=next_frame(true);v.frame=-1;expect("unavailable",offer(v))
    assert(ledger.serial==initial)
elseif mode=="blocked_edge" then
    local v=sample(true)
    v.available=false;expect("unavailable",offer(v))
    v.available=true;expect("duplicate",offer(v))
    expect("no_edge",offer(next_frame()))
    charged(assert(offer(next_frame(true))))
elseif mode=="payment_refused" then
    local ticket=assert(offer(sample(true)))
    assert(gate.resolve(next_frame(),ticket,"confirmed_entry"))
    -- Re-check at the original payment site even after approval.
    ledger.reserve=cost*.5
    assert(not policy.pay(ledger,1,"offline_weapon",true))
    ledger.reserve=cost*2.5
    assert(not gate.resolve(next_frame(),ticket,"confirmed_entry") and ledger.serial==initial)
    near(ledger.reserve,cost*2.5)
else
    local ticket=assert(offer(sample(false,true)))
    if mode=="foreign" then
        local fake={}
        for k,v in pairs(ticket) do fake[k]=v end
        for _,key in ipairs({"id","generation","kind","weapon","serial"}) do
            fake[key]=false
            expect("unmatched",gate.resolve(sample(),fake,"confirmed_entry"))
            fake[key]=ticket[key]
        end
        ticket.weapon="wp03"
        expect("unmatched",gate.resolve(sample(),ticket,"confirmed_entry"))
        charged(fake)
        return
    elseif mode=="expiry" then
        frame=frame+4
    elseif mode=="interrupted" or mode=="rejected" or mode=="unknown" then
        expect("cancelled",gate.resolve(next_frame(),ticket,mode))
    elseif mode=="cancel" then
        gate.cancel();gate.cancel()
    elseif mode=="pause" or mode=="tent" then
        b.paused=mode=="pause";b.in_tent=mode=="tent"
        expect("unavailable",gate.sync(next_frame()))
        b.paused=false;b.in_tent=false
    elseif mode=="serial" then
        ledger.serial=ledger.serial+1
    elseif mode=="swap_back" then
        wpType=3;assert(mod.sync_player() and mod.active_plugin.external_hud)
        assert(not mod.weapons[3].engine and not b.current())
        wpType=id;assert(mod.sync_player())
        assert(mod.stats.player.generation~=ticket.generation)
        near(ledger.reserve,cost*2.5)
    elseif mode=="lost_stock" then
        ledger.reserve=cost*.5
    elseif mode=="late_frame" then
        local old=sample()
        assert(gate.sync(next_frame()))
        expect("stale",gate.resolve(old,ticket,"confirmed_entry"))
        old.available=false
        expect("stale",gate.sync(old))
        charged(ticket)
        return
    elseif mode=="stale_generation" then
        local previous=sample(true)
        wpType=3;assert(mod.sync_player())
        expect("unavailable",gate.sync(next_frame()))
        expect("stale",offer(previous))
        wpType=id;assert(mod.sync_player())
        local current=assert(offer(next_frame(true)))
        expect("unmatched",gate.resolve(sample(),ticket,"confirmed_entry"))
        charged(current)
        return
    else error(mode) end
    local serial,reserve=ledger.serial,ledger.reserve
    assert(not gate.resolve(sample(),ticket,"confirmed_entry"))
    assert(ledger.serial==serial and ledger.reserve==reserve and ledger.phase=="inactive" and ledger.remaining==0)
end
assert(mod.stats.errors==0,mod.stats.error)
