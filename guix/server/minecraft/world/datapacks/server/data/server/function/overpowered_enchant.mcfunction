# from the overpowered_enchant advancement, only enchanting tables trigger it (no anvil, loot, trades)
advancement revoke @s only server:overpowered_enchant
scoreboard players remove @s Hearts 2
function matcha:mechanics/heart_container/set_max_hp
xp add @s -10 levels
effect give @s minecraft:weakness 600
effect give @s minecraft:slowness 600
tellraw @s {text:"overpowered enchantment, marked on the item: -1 heart, -10 levels, weak + slow for 10 minutes",color:"red"}
