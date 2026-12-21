# lowest floor = 14 (7 hearts), matcha clamps every player floor to $Hard
scoreboard players set $Hard minimum_hearts 14
# * = every score holder, offline players too: raise floors that dropped lower before this
scoreboard players operation * minimum_hearts > $Hard minimum_hearts
