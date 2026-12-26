# on every join (first_join + rejoin). same dialog on the quick actions key + esc menu
tellraw @s ["whats different vanilla, cool commands, goat horns, + even fucking more: ",{text:"CLICK HERE IF YOUR NOT OMNISCIENT",color:"aqua",underlined:true,click_event:{action:"show_dialog",dialog:"welcome:help"}}," or press ",{keybind:"key.quickActions",color:"aqua"}]
tellraw @s ["press ",{keybind:"key.advancements",color:"aqua"}," to see achiements"]
tellraw @s {text:"he is calling...",color:"aqua",underlined:true,click_event:{action:"run_command",command:"trigger john_pork set 2"}}
# vanes: only the useful ones, RecipeUnlock in its config = every recipe of the game
recipe give @s vane_trifles:trowel.generic
recipe give @s vane_trifles:file.generic
recipe give @s vane_trifles:pouch.generic
recipe give @s vane_trifles:north_compass.generic
recipe give @s vane_trifles:empty_xp_bottle.generic
recipe give @s vane_trifles:papyrus_scroll.generic
recipe give @s vane_trifles:home_scroll.generic
recipe give @s vane_trifles:spawn_scroll.generic
recipe give @s vane_trifles:lodestone_scroll.generic
recipe give @s vane_trifles:death_scroll.generic
