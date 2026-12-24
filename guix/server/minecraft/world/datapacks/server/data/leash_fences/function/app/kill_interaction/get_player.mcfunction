# runs every tick for everybody. "with entity" writes out all player data ∴ only w/ smth to kill, was 7% of the tick time
advancement revoke @s only leash_fences:kill_interaction
execute if entity @e[type=interaction,tag=leash_fences.interaction] run function leash_fences:app/kill_interaction/kill with entity @s
