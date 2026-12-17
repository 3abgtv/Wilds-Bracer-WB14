-- Executable proposal for offline tests ONLY. Never part of a game entry.
-- A reviewed weapon supplies action evidence, the validity window and its
-- payment eligibility. This object sees no hunter, ledger, UI or SDK handle.
local function index(n)
    return type(n)=="number" and n>=0 and n<9007199254740992 and n%1==0
end
local function copy(p)
    return {weapon=p.weapon,generation=p.generation,id=p.id,kind=p.kind,serial=p.serial}
end

return function(weapon)
    -- Existing weapon fixtures only. This is not a production registry.
    assert(weapon=="wp09" or weapon=="wp10")
    local generation,frame,last_edge,pending
    local next_id=0
    local gate={}

    -- Supply one fresh view each update, even on frames without a key press.
    function gate.sync(v)
        if type(v)~="table" or not index(v.generation) or not index(v.frame) then
            pending=nil
            return false,"unavailable"
        end
        if generation and (generation>v.generation or (generation==v.generation and frame>v.frame)) then
            return false,"stale"
        end
        if generation~=v.generation then last_edge=nil;pending=nil end
        generation,frame=v.generation,v.frame
        if not index(v.serial) or v.weapon~=weapon or v.available~=true then
            pending=nil;last_edge=frame
            return false,"unavailable"
        end
        if pending and (v.serial~=pending.serial or v.frame>pending.deadline or v.can_pay~=true) then
            pending=nil
        end
        return true
    end

    function gate.offer(v,deadline)
        local ok,why=gate.sync(v)
        if not ok then return nil,why end
        local kind
        if v.driver_pressed==true then kind="driver"
        elseif v.boost_pressed==true then kind="boost"
        else return nil,"no_edge" end
        if frame==last_edge then return nil,"duplicate" end
        last_edge=frame
        if pending then return nil,"busy" end
        if not index(deadline) or deadline<frame then return nil,"invalid_window" end
        if v.can_pay~=true then return nil,"ineligible" end
        next_id=next_id+1
        pending={weapon=weapon,generation=generation,id=next_id,kind=kind,serial=v.serial,deadline=deadline}
        return copy(pending)
    end

    -- A true return authorizes ONE attempt at the original weapon payment
    -- site in this callback. The weapon rechecks ownership and cost there.
    -- Unknown, partial, interrupted and stale evidence never spends a stock.
    function gate.resolve(v,r,event)
        local ok,why=gate.sync(v)
        if not ok then return false,why end
        if not pending or type(r)~="table" or r.id~=pending.id or r.weapon~=weapon
            or r.generation~=generation or r.kind~=pending.kind or r.serial~=pending.serial then
            return false,"unmatched"
        end
        if event=="submitted" or (event=="drawn" and pending.kind=="driver") then
            return false,"waiting"
        end
        pending=nil
        if event~="confirmed_entry" then return false,"cancelled" end
        return true,"confirm"
    end
    function gate.cancel() pending=nil end
    return gate
end
