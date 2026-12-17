-- Only the compiled player host receives this capability. No reference to
-- a hunter, layer, controller, engine ticket or payment function is retained.
do
    -- PLAYER_ROUTE_TABLE
    local api={version=mod.SDK_VERSION}
    local st={offered=0,confirmed=0,paid=0,cancelled=0,rejected=0}
    mod.weapon_sdk=api
    mod.stats.weapon_sdk=st
    local sequence,update=0,0
    local armed,pending,busy
    local function integer(v)
        return mod.valid(v) and v>=0 and v<9007199254740992 and v%1==0
    end
    local function read(id)
        local p=mod.active_plugin
        if not (routes[id] and p and p.id==id and p==mod.weapons[p.wp_type] and mod.cache.wp_type==p.wp_type
            and mod.alive and mod.cfg.enabled and not mod.input.is_ui_open()
            and not mod.hotkey.capture and not mod.boost.paused and not mod.boost.in_tent
            and mod.input_weapon_is_current(mod.cache.hunter)) then return end
        local owner=mod.boost
        if p.hosted then
            local engine=p.engine
            if not (engine and engine.wb14==mod and engine.alive and engine.cfg.enabled
                and engine.boost and not engine.boost.paused) then return end
            owner=engine.boost
        end
        local s=owner.state
        local generation=mod.stats.player.generation
        if not s or mod.active_plugin~=p or not integer(generation) or not integer(s.serial)
            or not mod.valid(s.reserve) or s.reserve<0 or not mod.valid(s.remaining) or s.remaining<0
            or (s.phase~="active" and s.phase~="inactive") then return end
        return {weapon=id,frame=update,generation=generation,serial=s.serial,phase=s.phase,
            reserve=s.reserve,remaining=s.remaining,can_pay=mod.boost.policy.can_pay(s,true)==true}
    end
    function api.current(id)
        local ok,view=pcall(read,id)
        if ok and view then return view end
        return nil,"unavailable"
    end
    local function report(row,result)
        st.last={weapon=row.weapon,route=row.route,kind=row.kind,id=row.id,frame=update,
            serial=row.serial,generation=row.generation,result=result}
        mod.status_dirty=true
    end
    local function drop(reason)
        local row=pending or armed
        armed=nil;pending=nil;st.pending=nil
        if row then st.cancelled=st.cancelled+1;report(row,reason) end
    end
    function api.invalidate()
        if busy then busy.revoked=true end
        drop("invalidated")
    end
    local function match(r,token)
        return r and type(token)=="table" and rawequal(r.token,token)
            and r.weapon==token.weapon and r.generation==token.generation and r.id==token.id
            and r.kind==token.kind and r.serial==token.serial and r.route==token.route
    end
    local function valid(r)
        local v=api.current(r.weapon)
        local now=os.clock()
        return v and v.generation==r.generation and v.serial==r.serial and v.phase==r.phase and v.can_pay
            and mod.valid(now) and now>=r.start and (not r.expires or now<=r.expires)
    end
    local function issue(r)
        local token={weapon=r.weapon,generation=r.generation,id=r.id,serial=r.serial,kind=r.kind,route=r.route}
        r.token=token
        return token
    end
    -- Called only by the trusted input router after it accepts a fresh edge.
    -- Passing raw key levels here would defeat the host's release/hold rules.
    function api.intent(id,boost_pressed,driver_pressed)
        if busy or armed or pending then return nil,"busy" end
        if mod.hotkey.release_required then return nil,"release_required" end
        local kind=driver_pressed==true and "driver" or boost_pressed==true and "boost" or nil
        if not kind then return nil,"no_edge" end
        local v=api.current(id)
        if not v or not v.can_pay or armed or pending or busy then return nil,"unavailable" end
        sequence=sequence+1
        armed={id=sequence,kind=kind,weapon=id,frame=update,start=os.clock(),
            generation=v.generation,serial=v.serial,phase=v.phase}
        return issue(armed)
    end
    -- The weapon's own carrier/gesture supplies the deadline or owns the
    -- pending clip. The input token cannot also serve as an entry receipt.
    function api.offer(token,route,expires)
        local r=armed
        if not match(r,token) then return nil,"unmatched" end
        if r.frame~=update or routes[r.weapon][route]~=r.kind or not valid(r) or armed~=r
            or (expires~=nil and (not mod.valid(expires) or expires<os.clock())) then
            if armed==r then drop("refused") end
            return nil,"refused"
        end
        armed=nil;r.route=route;r.expires=expires;pending=r
        st.offered=st.offered+1;st.pending=r.id
        report(r,"pending")
        return issue(r)
    end
    function api.cancel(token)
        local r=pending or armed
        if not r or not rawequal(token,r.token) then return false end
        drop("cancelled");return true
    end
    -- Final check after any skill/scene lookups in the original payment
    -- path. Spend permission is consumed before calling into native code.
    function api.authorize(ledger,permit)
        if not busy then return permit==nil end
        local r=busy
        if r.revoked or r.used or not rawequal(permit,r.permit) then return false end
        r.used=true
        if not valid(r) or r.revoked or r~=busy then return false end
        local p=mod.active_plugin
        local owner=p.hosted and p.engine.boost or mod.boost
        if owner.state~=ledger or ledger.serial~=r.serial then return false end
        r.authorized=true
        return true
    end
    function api.paid(ledger,permit)
        if busy and busy.authorized and rawequal(permit,busy.permit)
            and ledger.serial==busy.serial+1 and ledger.phase=="active" then busy.paid=true end
    end
    -- A trusted weapon calls this at its existing confirmed pose / action
    -- entry. Retire the receipt before invoking the real single ledger.
    function api.settle(token,route,pay)
        local r=pending
        if busy or not match(r,token) or r.route~=route then return false,"unmatched" end
        pending=nil;st.pending=nil;busy=r;r.permit={}
        if type(pay)~="function" or not valid(r) or r.revoked or not match(r,token) then
            busy=nil;st.cancelled=st.cancelled+1;report(r,"expired")
            return false,"expired"
        end
        st.confirmed=st.confirmed+1
        local ok,paid=pcall(pay,r.permit)
        busy=nil
        if not ok then mod.fail("weapon_sdk."..r.weapon,paid) end
        -- A later presentation failure cannot turn a completed debit into
        -- a rejection, nor can a successful callback forge a real debit.
        if r.paid then
            st.paid=st.paid+1;report(r,"paid")
            return true
        end
        st.rejected=st.rejected+1;report(r,"payment_failed")
        return false,"payment_failed"
    end
    -- A live request must still belong to the weapon's pending action. No
    -- second clock, guessed move ID or new polling hook is needed.
    function api.sync()
        update=update+1
        if armed then drop("unused") end
        local r=pending
        if not r then return end
        local p=mod.active_plugin
        if not valid(r) or pending~=r or not match(r,r.token) then
            if pending==r then drop("expired") end
            return
        end
        local ok,owned=pcall(p.owns_receipt,r.token,r.route)
        if pending==r and (not ok or owned~=true) then drop("interrupted") end
    end
end
