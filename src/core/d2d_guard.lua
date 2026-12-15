-- MODULE core/d2d_guard
do
-- One rendering lock for the base HUD, hosted HUDs and weapon overlays.
-- Quarantine only a failed consumer. Protect the handler against nested draws.
local guard={busy=false,reentries=0,failures=0}
mod.d2d_guard=guard
mod.stats.d2d_guard=guard
function guard.run(owner,fn,on_error,engine)
    if (engine and not engine.alive) or (owner and owner.d2d_failed) then return false end
    local stats=engine and engine.stats.d2d
    if guard.busy then
        guard.reentries=guard.reentries+1
        if stats then stats.reentries=stats.reentries+1 end
        return false
    end
    guard.busy=true
    if stats then stats.busy=true;stats.started_at=os.clock() end
    local ok,err
    if engine then ok,err=pcall(fn) else ok,err=pcall(fn,owner) end
    if not ok then
        guard.failures=guard.failures+1
        if owner then owner.d2d_failed=true end
        if stats then stats.failures=stats.failures+1;engine.status_written=false end
        if type(on_error)=="function" then pcall(on_error,err)
        elseif mod.fail then pcall(mod.fail,"d2d_guard",err) end
    end
    if stats then stats.busy=false;stats.completed_at=os.clock() end
    guard.busy=false
    return ok,err
end
end
