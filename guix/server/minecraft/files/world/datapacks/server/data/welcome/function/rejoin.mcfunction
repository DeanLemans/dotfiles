# from the rejoin advancement: left_game counts leaving ∴ >= 1 = back after leaving. no join trigger in vanilla
scoreboard players reset @s left_game
advancement revoke @s only welcome:rejoin
function welcome:commands
