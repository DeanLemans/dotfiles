# not when afk. purpur doesnt show datapacks who is ∴ afk = not looked around for 7 checks, ≈ player-idle-timeout
execute store result score $now last_yaw run data get entity @s Rotation[0] 1000
scoreboard players add @s checks_without_looking 1
execute unless score @s last_yaw = $now last_yaw run scoreboard players set @s checks_without_looking 0
scoreboard players operation @s last_yaw = $now last_yaw
# = half a heart
execute if score @s checks_without_looking matches ..6 run effect give @s minecraft:regeneration 3 0 true
