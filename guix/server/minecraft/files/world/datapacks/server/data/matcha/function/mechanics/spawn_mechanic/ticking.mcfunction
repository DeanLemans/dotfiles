# replaces matchas: no safe_surface after the dragon is dead, that removes all overworld mobs above y 63 or under open sky

# mobs from spawners only get the stronger stats
execute as @e[type=#matcha:mundane_hostiles,tag=!SpawnChecked,nbt={"Paper.FromMobSpawner":1b}] run function matcha:mechanics/spawn_mechanic/modify_mob
tag @e[type=#matcha:mundane_hostiles,tag=!SpawnChecked,nbt={"Paper.FromMobSpawner":1b}] add SpawnChecked

execute as @e[type=#matcha:mundane_hostiles,tag=!SpawnChecked] at @s run function matcha:mechanics/spawn_mechanic/check_mob_spawn
