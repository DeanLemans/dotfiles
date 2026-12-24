# score = how many over the max
scoreboard players operation $before overpowered_worn = @s overpowered_worn
scoreboard players set @s overpowered_worn -2
function server:overpowered_worn/count_all
execute if score @s overpowered_worn matches ..-1 run scoreboard players set @s overpowered_worn 0

# modifier, not the Hearts score ∴ hearts come back when its off
attribute @s minecraft:max_health modifier remove server:overpowered_worn
scoreboard players operation $health overpowered_worn = @s overpowered_worn
scoreboard players operation $health overpowered_worn += @s overpowered_worn
execute store result score $most overpowered_worn run attribute @s minecraft:max_health base get
scoreboard players remove $most overpowered_worn 8
scoreboard players operation $health overpowered_worn < $most overpowered_worn
execute store result storage server:overpowered_worn health int -1 run scoreboard players get $health overpowered_worn
execute if score $health overpowered_worn matches 1.. run function server:overpowered_worn/take_hearts with storage server:overpowered_worn
execute if score @s overpowered_worn > $before overpowered_worn run tellraw @s {text:"more than 2 [overpowered] enchantments worn: -1 heart for each extra one until you take it off",color:"red"}
execute if score @s overpowered_worn matches 1.. run effect give @s minecraft:weakness 2
