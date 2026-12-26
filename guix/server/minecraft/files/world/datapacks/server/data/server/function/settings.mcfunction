# small server settings, runs on every start

# gamerules are per dimension. matcha sets its own once, only where the first player was
execute in minecraft:overworld run gamerule keep_inventory true
execute in minecraft:the_nether run gamerule keep_inventory false
execute in minecraft:the_end run gamerule keep_inventory false

# same as matcha has in the overworld: no healing from food, explosions keep all drops, pearls stay after death
execute in minecraft:the_nether run gamerule natural_health_regeneration false
execute in minecraft:the_nether run gamerule block_explosion_drop_decay false
execute in minecraft:the_nether run gamerule mob_explosion_drop_decay false
execute in minecraft:the_nether run gamerule ender_pearls_vanish_on_death false
execute in minecraft:the_end run gamerule natural_health_regeneration false
execute in minecraft:the_end run gamerule block_explosion_drop_decay false
execute in minecraft:the_end run gamerule mob_explosion_drop_decay false
execute in minecraft:the_end run gamerule ender_pearls_vanish_on_death false

# difficulty is per dimension too, paper only uses the one in server.properties for new worlds
execute in minecraft:overworld run difficulty easy
execute in minecraft:the_nether run difficulty easy
execute in minecraft:the_end run difficulty easy

# everyone w/o a bed spawns exactly on worldspawn, default is up to 10 blocks around it
execute in minecraft:overworld run gamerule respawn_radius 0

# border is per dimension world data, no config for it. nether + end stay default (none)
execute in minecraft:overworld run worldborder set 60000

# matcha sets $Easy + $Hard in its own load + pack load order isnt fixed ∴ 1 tick after all loads
schedule function server:hearts_floor 1t
schedule function server:dimension_in_tab 1t
scoreboard objectives add deaths_in_tab dummy

# for the welcome:rejoin advancement, already there = error, changes nothing
scoreboard objectives add left_game minecraft.custom:minecraft.leave_game

scoreboard objectives add overpowered_worn dummy
function server:overpowered_worn/check

scoreboard objectives add different_meals dummy
function server:metal_armor/check

scoreboard objectives add last_yaw dummy
scoreboard objectives add checks_without_looking dummy
function server:slow_healing/check

scoreboard objectives add hide_name trigger
scoreboard objectives add goon trigger
scoreboard objectives add john_pork trigger
function server:triggers
