# from the new_meal advancements, 1 per meal ∴ runs once for each different one
scoreboard players add @s different_meals 1
title @s actionbar ["different meals eaten: ",{score:{name:"@s",objective:"different_meals"}}]
# emerald = obol, 1 more every 2 meals: 1 1 2 2 3 3. (meals + 1) / 2, int rounds down
scoreboard players operation $obols different_meals = @s different_meals
execute store result storage server:new_meal obols int 0.5 run scoreboard players add $obols different_meals 1
function server:new_meal/give_obols with storage server:new_meal
execute if score @s different_meals matches 3.. run advancement grant @s only server:different_meals/3
execute if score @s different_meals matches 6.. run advancement grant @s only server:different_meals/6
execute if score @s different_meals matches 10.. run advancement grant @s only server:different_meals/10
execute if score @s different_meals matches 15.. run advancement grant @s only server:different_meals/15
execute if score @s different_meals matches 20.. run advancement grant @s only server:different_meals/20
