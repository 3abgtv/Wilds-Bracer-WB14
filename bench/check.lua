assert(mod.startup.phase=="waiting_player" and not mod.alive)
tick(16,.12)
assert(mod.startup.phase=="ready" and mod.alive and mod.stats.ready,"bootstrap")
local p=assert(mod.active_plugin,"plugin missing")
assert(p.wp_type==wpType and p.id=="@KEY@" and mod.weapons[wpType]==p,"wrong owner")
assert(type(p.on_activate)=="function" and type(p.on_tick)=="function" and type(p.on_teardown)=="function","lifecycle")
local target=wpType
do
@CASE@
end
local function switch(id)
    wpType=id
    tick(2,.016)
end
local reserve=mod.boost.state.reserve
switch(10)
assert(mod.active_plugin and mod.active_plugin.id=="wp10" and not mod.boost.is_active(),"swap to wp10")
assert(math.abs(mod.boost.state.reserve-reserve)<.1 and not p.ready,"reserve handoff / cleanup")
switch(target)
assert(mod.active_plugin==p and not mod.boost.is_active(),"swap back")
assert(mod.stats.errors==0 and mod.weapon_host.stats.errors==0,"L0 errors")
mod.shutdown()
assert(not mod.alive and not mod.active_plugin and not p.ready,"shutdown")
