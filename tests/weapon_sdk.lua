-- Exercise the production gate via the compiled player host. No fabricated
-- action IDs. This fixture acts as a trusted adapter only for the gate tests.
local api,st=assert(mod.weapon_sdk),mod.stats.weapon_sdk
assert(api.version==mod.VERSION and not api.current("wp02") and not api.current("wp03"))
assert(not api.intent("wp03",true,true))
local key=weapon
local slot=tonumber(key:sub(3))
local cbRoute=slot==9
local boostRoute=cbRoute and "neutral" or "gesture"
local driveRoute=cbRoute and "sword" or "spiral"
local route=player_case=="activation" and boostRoute or driveRoute
switch(slot)
local owner=mod.active_plugin
local ledger=cbRoute and o.state or b.state
local cost,seconds=cbRoute and 100 or 200,cbRoute and 25 or 24
local policy=b.policy
policy.stop(ledger,"test")
ledger.reserve=cost*2.5
ledger.serial=ledger.serial or 0
assert(owner.id==key and owner.bracer.hud=="catalog" and mod.input_weapon_is_current(hunterObj))
local initial,stock=ledger.serial,ledger.reserve
local view=assert(api.current(key))
assert(view.can_pay and view.phase=="inactive")
view.serial=2222;view.reserve=0
assert(ledger.reserve==stock and api.current(key).serial==initial)
for k,v in pairs(view) do assert(type(v)=="string" or type(v)=="number" or type(v)=="boolean",k) end
local mode=player_case
local function unchanged()
    assert(not st.pending and st.paid==0 and ledger.reserve==stock and ledger.remaining==0 and ledger.serial==initial)
end
if mode=="blocked" then
    mod.hotkey.release_required=true
    assert(not api.intent(key,true,true))
    mod.hotkey.release_required=false
    for _,bad in ipairs({0/0, -1, math.huge, "10"}) do
        ledger.reserve=bad;assert(not api.intent(key,true,true))
        ledger.reserve=stock;ledger.serial=bad;assert(not api.intent(key,true,true))
        ledger.serial=initial
    end
    ledger.reserve=cost-1;assert(not api.intent(key,true,false));ledger.reserve=stock
    assert(not api.intent(key,false,false) and not api.intent(key,1,"pressed"))
    unchanged();return
end
local intent=assert(api.intent(key,true,route==driveRoute))
assert(intent.kind==(route==driveRoute and "driver" or "boost"))
assert(not api.intent(key,true,true))
if mode=="invalid_route" or mode=="past_window" or mode=="wrong_route" or mode=="unused" then
    if mode=="unused" then api.sync() end
    local choice=mode=="invalid_route" and "unknown" or mode=="wrong_route" and boostRoute or route
    assert(not api.offer(intent,choice,mode=="past_window" and now-1 or now+1))
    assert(not api.offer(intent,route,now+1))
    unchanged();return
end
local receipt=assert(api.offer(intent,route,now+1))
assert(st.pending==receipt.id and receipt.kind==intent.kind and receipt.route==route)
assert(not api.offer(intent,route,now+1) and not api.intent(key,false,true))
local calls=0
local function pay(permit)
    calls=calls+1
    assert(not api.intent(key,false,true))
    assert(not api.settle(receipt,route,pay))
    assert(not policy.pay(ledger,1,"unrelated payment",true))
    if mode=="payment_error" then error("injected payment failure") end
    if mode=="payment_rejected" then return false end
    if mode=="fake_success" then return true end
    if mode=="permission_only" then return api.authorize(ledger,permit) end
    if mode=="nested_switch" then api.invalidate() end
    if mode=="nested_generation" then mod.stats.player.generation=mod.stats.player.generation+1 end
    if mode=="nested_pause" then b.paused=true end
    if mode=="foreign_ledger" then
        local other=cbRoute and b.state or o.state
        local old=other.reserve
        assert(not policy.pay(other,1,"wrong weapon",true,permit) and other.reserve==old)
    end
    local accepted=policy.pay(ledger,1,"fixture",true,permit)
    if mode=="after_payment" then error("post-payment error") end
    assert(not policy.pay(ledger,1,"duplicate",true,permit))
    return accepted
end
if mode=="activation" or mode=="restart" or mode=="reentrant" or mode=="after_payment" then
    assert(not api.settle(intent,route,pay) and not api.settle(deepcopy(receipt),route,pay))
    assert(not api.settle(receipt,"foreign",pay) and not api.cancel({}))
    assert(api.settle(receipt,route,pay))
    assert(st.paid==1 and st.confirmed==1 and not st.pending and calls==1)
    assert(ledger.serial==initial+1 and ledger.reserve==stock-cost and ledger.remaining==seconds)
    assert(not api.settle(receipt,route,pay) and calls==1)
    if mode=="restart" then
        ledger.remaining=4
        local nextEdge=assert(api.intent(key,true,false))
        local nextTicket=assert(api.offer(nextEdge,boostRoute,now+1))
        assert(nextTicket.id>receipt.id and not api.cancel(receipt))
        assert(api.settle(nextTicket,boostRoute,pay))
        assert(ledger.serial==initial+2 and ledger.reserve==stock-2*cost and ledger.remaining==seconds)
        assert(st.paid==2 and st.offered==2 and not api.intent(key,true,false))
    end
elseif mode=="payment_error" or mode=="payment_rejected" or mode=="fake_success" or mode=="permission_only" or mode=="foreign_ledger"
    or mode=="nested_pause" or mode=="nested_generation" or mode=="nested_switch" then
    assert(not api.settle(receipt,route,pay))
    assert(st.confirmed==1 and st.rejected==1 and calls==1)
    assert(not api.settle(receipt,route,pay) and calls==1)
    unchanged()
else
    if mode=="generation" then mod.stats.player.generation=mod.stats.player.generation+1
    elseif mode=="expired" then now=now+2
    elseif mode=="clock_back" then now=now-1
    elseif mode=="serial" then ledger.serial=initial+1;initial=ledger.serial
    elseif mode=="lost_stock" then ledger.reserve=1;stock=1
    elseif mode=="pause" then b.paused=true
    elseif mode=="tent" then b.in_tent=true
    elseif mode=="menu" then menuOpen=true
    elseif mode=="disabled" then mod.cfg.enabled=false
    elseif mode=="owner" then isMasterFlag=false
    elseif mode=="control" then ctrlObj.dead=true
    elseif mode=="orphan" then api.sync()
    elseif mode=="cancel" then assert(api.cancel(receipt))
    elseif mode=="tamper" then receipt.kind="boost";api.sync()
    elseif mode=="other_weapon" then wpType=3
    elseif mode=="swap_back" then
        switch(3);assert(not api.current("wp03"));switch(slot)
        local n=ledger.serial
        assert(not api.settle(receipt,route,pay) and calls==0 and not st.pending and ledger.serial==n)
        return
    elseif mode=="shutdown" then
        mod.shutdown();assert(not api.settle(receipt,route,pay) and calls==0 and not st.pending)
        return
    else error(mode) end
    assert(not api.settle(receipt,route,pay) and calls==0)
    unchanged()
end
assert(mod.stats.errors==((mode=="payment_error" or mode=="after_payment") and 1 or 0),mod.stats.error)
for _,v in pairs(st.last or {}) do assert(type(v)=="number" or type(v)=="string") end
