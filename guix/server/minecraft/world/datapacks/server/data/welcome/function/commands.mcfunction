# on every join (first_join + rejoin). same dialog on the quick actions key + esc menu
tellraw @s ["cool commands, goat horns, enchanting: ",{text:"click here",color:"aqua",underlined:true,click_event:{action:"show_dialog",dialog:"welcome:help"}}," or press ",{keybind:"key.quickActions",color:"aqua"}]
