# from the new_meal advancements, 1 per meal ∴ runs once for each different one
scoreboard players add @s different_meals 1
title @s actionbar ["different meals eaten: ",{score:{name:"@s",objective:"different_meals"}}]
# = obol
give @s minecraft:emerald
execute if score @s different_meals matches 3.. run advancement grant @s only server:different_meals/3
execute if score @s different_meals matches 6.. run advancement grant @s only server:different_meals/6
execute if score @s different_meals matches 10.. run advancement grant @s only server:different_meals/10
execute if score @s different_meals matches 15.. run advancement grant @s only server:different_meals/15
execute if score @s different_meals matches 20.. run advancement grant @s only server:different_meals/20
