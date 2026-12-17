-- An absent optional file should not be queried by stock player weapons.
local prefs=mod.bracer_animation
for _,wp in ipairs({9,3,10}) do wpType=wp;tick(4,.02) end
assert(loads==0 and writes==0)
local p=mod.weapons[10]
p.bracer_animation=true
tick(3,.02)
assert(loads==0 and writes==0 and prefs.preference("wp10")=="auto")
p.bracer_animation={ready=function()return true end,set_enabled=function()return true end}
tick(3,.02)
assert(prefs.preference("wp10")=="common" and loads==1 and writes==0)
assert(prefs.prefer("wp10","auto") and prefs.preference("wp10")=="auto")
assert(writes==1 and loads==1 and mod.stats.errors==0)
