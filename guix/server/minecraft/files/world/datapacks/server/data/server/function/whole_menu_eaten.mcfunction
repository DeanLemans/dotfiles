# from the different_meals/all advancement: deaths stop at 12 hearts instead of 8, see hpdown override
# tag, not the advancement ∴ stays when a matcha update adds meals
tag @s add ate_whole_menu
execute if score @s Hearts matches 24.. run return 0
scoreboard players set @s Hearts 24
function matcha:mechanics/heart_container/set_max_hp
