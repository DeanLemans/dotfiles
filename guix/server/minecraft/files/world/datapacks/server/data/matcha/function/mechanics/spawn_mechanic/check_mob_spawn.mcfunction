# replaces matchas: that one removes creepers on the surface + everything that isnt undead under open sky
# rest is the same: camel husks only in deserts, a husk next to zombies, stronger stats
execute if dimension minecraft:overworld if predicate matcha:mob_checks/is_husk if predicate matcha:riding_camel_husk run function matcha:mechanics/spawn_mechanic/remove_camel_husk_jockey
execute at @s[tag=!SpawnForbidden] if dimension minecraft:overworld if predicate matcha:mob_checks/is_zombie unless entity @n[type=husk,distance=..70] run summon husk
execute as @s[tag=SpawnForbidden] at @s run tp @s ~ ~-1000 ~
kill @s[tag=SpawnForbidden]
execute as @s[tag=!SpawnForbidden] run function matcha:mechanics/spawn_mechanic/modify_mob
tag @s add SpawnChecked
