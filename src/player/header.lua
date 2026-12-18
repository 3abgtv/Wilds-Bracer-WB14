-- WB14 L0 player. An already active host owns its callbacks and global.
-- A duplicate install is a conflict, never permission to shut down a mod.
local function conflict(self)
    if _G.WildsBracer_All and _G.WildsBracer_All~=self then return true end
    if _G.WildsBracer_L0Native2 then return true end
    for i=0,13 do
        if _G[string.format("WildsBracer_Wp%02d",i)] then return true end
    end
    return false
end
if conflict(nil) then
    if log and log.error then log.error("[WB14] Multiple WB14 packages detected. Player host was not started.") end
    return
end
local mod={
    VERSION=PLAYER_VERSION,SDK_VERSION=PLAYER_VERSION,PLAYER_BUILD=PLAYER_BUILD,GLOBAL_KEY="WildsBracer_All",
    CONFIG_FILE="wb14_all_config.json",STATUS_FILE="wb14_all_status.json",
    player_conflict=conflict,cfg={},stats={},last_log=-10,
    DEV={boost_capacity=300,boost_cost=100,boost_seconds=25.0,
        boost_damage_multiplier=1,boost_stun_rate=1,boost_wound_rate=1,
        boost_parts_rate=1,boost_natural_per_second=1.0,boost_hit_points=1,
        boost_hit_action_cap=2,passive_max_step_seconds=0.25},
}
