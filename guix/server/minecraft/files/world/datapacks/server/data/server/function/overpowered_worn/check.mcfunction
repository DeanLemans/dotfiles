# worn armor: overpowered = 2 points on every piece, strong = 1 on any number of pieces (crafted sets have 1 on all 4).
# max 3, each point over it = -1 heart until its off, never below 4 hearts. items in hand dont count
schedule function server:overpowered_worn/check 1s
execute as @a run function server:overpowered_worn/player
