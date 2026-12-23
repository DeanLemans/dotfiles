# max 2 overpowered enchantments on worn armor, each one over it = -1 heart until its off, never below 5 hearts. items in hand dont count
schedule function server:overpowered_worn/check 1s
execute as @a run function server:overpowered_worn/player
