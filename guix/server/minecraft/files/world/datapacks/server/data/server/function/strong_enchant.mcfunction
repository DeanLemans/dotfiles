# from the strong_enchant advancement
advancement revoke @s only server:strong_enchant
xp add @s -5 levels
effect give @s minecraft:weakness 300
tellraw @s {text:"strong enchantment, marked on the item: -5 levels, weak for 5 minutes",color:"gold"}
