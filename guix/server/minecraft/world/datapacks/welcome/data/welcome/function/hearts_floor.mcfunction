# lowest floor = 16 (8 hearts). on easy matcha uses $Easy, else the players own floor, never below $Hard
scoreboard players set $Easy minimum_hearts 16
scoreboard players set $Hard minimum_hearts 16
# * = every score holder, offline players too: raise floors that dropped lower before this
scoreboard players operation * minimum_hearts > $Hard minimum_hearts
# matcha saves the difficulty in its load, maybe before welcome:settings changed it
execute in minecraft:overworld store result score current_world_settings_difficulty difficulty_score run difficulty
