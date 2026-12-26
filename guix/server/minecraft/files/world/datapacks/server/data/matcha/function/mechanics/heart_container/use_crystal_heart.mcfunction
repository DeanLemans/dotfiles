# replaces matchas: that says nothing when heart cant be used, + [overpowered] armor blocks it
# runs every tick while its held ∴ actionbar, not chat
advancement revoke @s only matcha:mechanics/crystal_heart_used
execute if score @s CrystalHeartCooldown matches 1.. run return fail
execute if score @s Hearts >= $Max Hearts run return run title @s actionbar {text:"you already have all hearts",color:"red"}
execute if items entity @s armor.* *[minecraft:enchantments~[{enchantments:"#server:overpowered"}]] run return run title @s actionbar {text:"take off your [overpowered] armor first",color:"red"}
# /totem turned on = purpur takes them from whole inventory
execute if entity @s[tag=inventory_totem] if items entity @s container.* minecraft:totem_of_undying run return run title @s actionbar {text:"put your totems in a chest or turn /totem off first, else one gets used instead of the heart",color:"red"}
execute if items entity @s weapon.mainhand minecraft:totem_of_undying run return run title @s actionbar {text:"take totem out of your main hand first, else it gets used instead of the heart",color:"red"}

# has death protection ∴ this uses it up
damage @s 999 minecraft:magic
scoreboard players add @s Hearts 2
effect give @s regeneration 3 10 true
effect give @s resistance 1 4 true
function matcha:mechanics/heart_container/set_max_hp
# at least 20 ticks
scoreboard players set @s CrystalHeartCooldown 20
