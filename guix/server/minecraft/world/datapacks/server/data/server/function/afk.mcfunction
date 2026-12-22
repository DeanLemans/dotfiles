# afk announcer: afk after 10 min w/o input. its load sets the time back to 5 min every start (checks a
# misspelled score) ∴ 1 tick after all loads. rest = its defaults, through its config dialog save
function afk_announcer:config/save {dialog_time_until_afk:600, dialog_afk_kick:0, dialog_rotation_check:1, dialog_leave_game_check:1, dialog_screen_notification:0, dialog_chat_notification:1}
