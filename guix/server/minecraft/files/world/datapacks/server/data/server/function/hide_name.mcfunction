# on/off. attribute ∵ teams are taken by name_colors. base ∵ modifiers are gone after dying
scoreboard players set @s hide_name 0
execute store result score $distance hide_name run attribute @s minecraft:name_tag_distance base get
execute if score $distance hide_name matches 0 run attribute @s minecraft:name_tag_distance base reset
execute if score $distance hide_name matches 0 run return run tellraw @s {text:"name tag is visible again",color:"yellow"}
attribute @s minecraft:name_tag_distance base set 0
tellraw @s {text:"name tag is hidden, same button shows it again",color:"yellow"}
