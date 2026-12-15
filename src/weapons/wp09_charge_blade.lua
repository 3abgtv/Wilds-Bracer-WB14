-- MODULE weapons/wp09_charge_blade
do
local initialize=(function()
-- Wp09 Charge Blade (盾斧) Boost Bracer plugin mounted cleanly via L0 weapon_host.
return function(mod)
    assert(mod.weapon_host and mod.weapon_host.register,"weapon_host required for wp09")
    mod.weapon_host.register({
        id="wp09",
        wp_type=9, -- app.WeaponDef.TYPE.CHARGE_AXE
        short_tag="Wp09 盾斧",
        name="Charge Blade",
        name_zh="盾斧 (Charge Blade)",
        engine_module="wb14.wp09_engine",
    })
end
end)()
initialize(mod)
end
