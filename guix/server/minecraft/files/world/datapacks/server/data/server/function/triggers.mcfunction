# datapacks cant add commands ∴ triggers, /goon, /hidename + /johnpork are aliases in commands.yml
schedule function server:triggers 4t
scoreboard players enable @a hide_name
scoreboard players enable @a goon
scoreboard players enable @a john_pork
execute as @a[scores={hide_name=1..}] run function server:hide_name
execute as @a[scores={goon=1..}] at @s run function server:goon
execute as @a[scores={john_pork=1..}] run dialog show @s welcome:pork
# 2 = clicked "he is calling..." (welcome:commands)
execute as @a[scores={john_pork=2}] run tellraw @a ["",{selector:"@s"},{text:" is gooning to john pork!",color:"yellow"}]
scoreboard players set @a[scores={john_pork=1..}] john_pork 0
