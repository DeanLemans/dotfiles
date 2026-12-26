$execute store result score $worn overpowered_worn if items entity @s armor.* *[minecraft:enchantments~[{enchantments:"$(enchantment)"}]]
scoreboard players operation @s overpowered_worn += $worn overpowered_worn
scoreboard players operation @s overpowered_worn += $worn overpowered_worn
