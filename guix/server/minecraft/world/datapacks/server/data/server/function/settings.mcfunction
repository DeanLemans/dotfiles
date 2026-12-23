# small server settings, runs on every start

# gamerules are per dimension. matcha sets its own once, only where the first player was
execute in minecraft:overworld run gamerule keep_inventory true
execute in minecraft:the_nether run gamerule keep_inventory false
execute in minecraft:the_end run gamerule keep_inventory false

# difficulty is per dimension too, paper only uses the one in server.properties for new worlds
execute in minecraft:overworld run difficulty easy
execute in minecraft:the_nether run difficulty easy
execute in minecraft:the_end run difficulty easy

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
