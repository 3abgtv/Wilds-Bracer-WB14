-- MODULE weapons/wp03_long_sword
do
local initialize=(function()
-- Wp03 Long Sword (太刀) Boost Bracer plugin mounted cleanly via L0 weapon_host.
return function(mod)
    assert(mod.weapon_host and mod.weapon_host.register,"weapon_host required for wp03")
    mod.weapon_host.register({
        id="wp03",
        wp_type=3, -- app.WeaponDef.TYPE.LONG_SWORD
        short_tag="Wp03 太刀",
        name="Long Sword",
        name_zh="太刀 (Long Sword)",
        engine_module="wb14.wp03_engine",
    })
end
end)()
initialize(mod)
end
