# tab list only: dimension before the death count. show-dimension-in-name does it w/ teams ∴ its in chat + name tags too
schedule function server:dimension_in_tab 1s
# copy ∵ {score} shows a score in its own format ∴ w/ the shown one every run adds the last text again
execute as @a run scoreboard players operation @s deaths_in_tab = @s player_death_count.deaths
execute as @a at @s if dimension minecraft:overworld run scoreboard players display numberformat @s player_death_count.deaths fixed [{text:"Overworld ",color:"green"},{score:{name:"@s",objective:"deaths_in_tab"},color:"red"}]
execute as @a at @s if dimension minecraft:the_nether run scoreboard players display numberformat @s player_death_count.deaths fixed [{text:"Nether ",color:"red"},{score:{name:"@s",objective:"deaths_in_tab"},color:"red"}]
execute as @a at @s if dimension minecraft:the_end run scoreboard players display numberformat @s player_death_count.deaths fixed [{text:"End ",color:"dark_purple"},{score:{name:"@s",objective:"deaths_in_tab"},color:"red"}]
