# replaces matchas: after the dragon is dead it removes all overworld mobs above y 63 or under open sky, also ones from spawners
# mobs from spawners stay, only get the stronger stats
execute as @e[type=#matcha:mundane_hostiles,tag=!SpawnChecked,nbt={"Paper.FromMobSpawner":1b}] run function matcha:mechanics/spawn_mechanic/modify_mob
tag @e[type=#matcha:mundane_hostiles,tag=!SpawnChecked,nbt={"Paper.FromMobSpawner":1b}] add SpawnChecked

execute if score gamerule gamerule_safe_surface matches 1 as @e[type=#matcha:mundane_hostiles,tag=!SpawnChecked] run function matcha:mechanics/spawn_mechanic/safe_surface
execute unless score gamerule gamerule_safe_surface matches 1 as @e[type=#matcha:mundane_hostiles,tag=!SpawnChecked] run function matcha:mechanics/spawn_mechanic/check_mob_spawn
