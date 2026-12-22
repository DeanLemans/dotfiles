# on every join (first_join + rejoin). click = types it in chat
tellraw @s {text:"cool commands in this server, click to type it:",color:"gold"}
tellraw @s ["  ",{text:"/lay /crawl /spin /bellyflop",color:"aqua",click_event:{action:"suggest_command",command:"/lay"}},{text:" sit + poses",color:"gray"}]
tellraw @s ["  ",{text:"/graves list",color:"aqua",click_event:{action:"suggest_command",command:"/graves list"}},{text:" where stuff is after dying (end + nether)",color:"gray"}]
tellraw @s ["  ",{text:"/heads",color:"aqua",click_event:{action:"suggest_command",command:"/heads"}},{text:" head library  ",color:"gray"}]
tellraw @s [" ",{text:"/finditem",color:"aqua",click_event:{action:"suggest_command",command:"/finditem "}},{text:" item in chests nearby",color:"gray"}]
tellraw @s ["  ",{text:"/marry",color:"aqua",click_event:{action:"suggest_command",command:"/marry"}},{text:" (needs priest)",color:"gray"}]
tellraw @s ["  ",{text:"!status !backup",color:"aqua",click_event:{action:"suggest_command",command:"!status"}},{text:" in chat: server status, last backup",color:"gray"}]
