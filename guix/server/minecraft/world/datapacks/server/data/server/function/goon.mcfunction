# from github.com/Bazzeman/KaasCore
scoreboard players set @s goon 0
tellraw @a ["",{selector:"@s"},{text:" is gooning!",color:"yellow"}]
execute store result score $sound goon run random value 1..2
execute if score $sound goon matches 1 run playsound minecraft:block.slime_block.break player @a
execute if score $sound goon matches 2 run playsound minecraft:block.honey_block.break player @a
particle minecraft:white_smoke ~ ~0.7 ~ 0.15 0.1 0.15 0.1 50
