# deaths stop at 16 (8 hearts), see hpdown override. overpowered enchants go below
scoreboard players set $Hard minimum_hearts 16
# * = every score holder, offline players too: raise floors that dropped lower before this
scoreboard players operation * minimum_hearts > $Hard minimum_hearts
# matcha raises everyone to $Easy on easy ∴ only keeps the last heart. after the line above, * is $Easy too
scoreboard players set $Easy minimum_hearts 2
# matcha saves the difficulty in its load, maybe before server:settings changed it
execute in minecraft:overworld store result score current_world_settings_difficulty difficulty_score run difficulty
