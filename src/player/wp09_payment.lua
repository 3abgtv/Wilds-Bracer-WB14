    -- Keep successful duplicate lookups idempotent. A request, draw, or
    -- direct call to pay cannot impersonate a validated action entry.
    function boost.pay(ticket,route,entered)
        if ticket.boost_paid or not (ticket.wb14_receipt or ticket.driver_restart or ticket.wb14_neutral) then
            return charge_ticket(ticket,route)
        end
        if entered~=wb14_entry_proof or not ticket.wb14_receipt then return false end
        return mod.wb14.weapon_sdk.settle(ticket.wb14_receipt,route,function(permit)
            return charge_ticket(ticket,route,permit)
        end)
    end
