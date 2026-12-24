# from the meal_eaten advancement: meals = matcha food that heals 4 hearts or more
advancement revoke @s only server:meal_eaten
effect give @s minecraft:absorption 300 1
tag @s add eats_meal
execute at @s run effect give @a[distance=..8,tag=!eats_meal,gamemode=!spectator] minecraft:regeneration 10
execute at @s run title @a[distance=..8,tag=!eats_meal,gamemode=!spectator] actionbar [{selector:"@s"}," shares a meal with you"]
tag @s remove eats_meal
