advancement revoke @s only mob_heads_powers:equip/allay

effect clear @s slow_falling

execute if score @s Hearts matches 1.. run function matcha:mechanics/heart_container/set_max_hp

# playsound entity.allay.item_taken voice @s ~ ~ ~