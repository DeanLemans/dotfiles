# replaces matchas: death (+ wither heartbreaker) stops at the floor from server:hearts_floor
scoreboard players set @s deaths 0
execute if score @s Hearts <= $Hard minimum_hearts run return 0
# 12 hearts, from server:whole_menu_eaten
execute if entity @s[tag=ate_whole_menu] if score @s Hearts matches ..24 run return 0
scoreboard players remove @s Hearts 2
function matcha:mechanics/heart_container/set_max_hp
