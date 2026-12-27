# Set up Scoreboards
function matcha:setup/scoreboard/create_scoreboards

# Start Clock functions
schedule function matcha:timers/0.5s 0.5s replace
schedule function matcha:timers/1s 1s replace
schedule function matcha:timers/2s 2s replace
schedule function matcha:timers/3s 3s replace
schedule function matcha:timers/10s 10s replace
schedule function matcha:timers/60s 60s replace

# Print information to players

# Start player update checker
function matcha:setup/player_update_check_loop

# Revoke all advancements that should be revoked by their reward function
# This is a safety net in case a reward function bug failed to revoke the advancement
advancement revoke @a from matcha:imm_revoke

# Enable Heartbreaker trigger command
scoreboard players enable @a undo_heartbreaker

# Start favorite food setup
function matcha:favorite_food/favorite_food_setup
