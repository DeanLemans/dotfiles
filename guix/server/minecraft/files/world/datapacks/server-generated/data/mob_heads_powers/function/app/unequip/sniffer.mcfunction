advancement revoke @s only mob_heads_powers:equip/sniffer

attribute @s scale base set 1

execute if score @s Hearts matches 1.. run function matcha:mechanics/heart_container/set_max_hp

effect clear @s slowness