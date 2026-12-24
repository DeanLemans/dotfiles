# PreToolUse hook of /imsleeping: refuses commands that would hurt while dean sleeps
# only catches mistakes, not a sandbox. looks at where a command starts, so text like `grep "git push"` is fine
"(\"[^\"]*\"|\u0027[^\u0027]*\u0027|\\S+)" as $word
| "(^|[;&|({`\\n]|\\w*sh\\s+-\\w*c\\s+[\"\u0027])\\s*((\\w+=\($word)|sudo|env|command|exec|nohup|time|then|do|else|!|timeout(\\s+-[ks]\\s+\\S+|\\s+-\\S+)*\\s+\\S+)\\s+)*(\\S*/)?" as $start
| "\($start)git(\\s+(-[Cc]|--git-dir|--work-tree)\\s+\($word)|\\s+-\\S+)*\\s+" as $git
# quoted text = 1 argument ∴ -a inside of a commit message is fine
| "(\"[^\"]*\"|\u0027[^\u0027]*\u0027|[^\\s\"\u0027;&|])+" as $argument
| "($|[\\s;&|)\"\u0027])" as $end
| (.tool_input.command // "" | gsub("\\\\\\n"; " ")) as $command
| [
	{name: "git push", regex: "\($git)push\\b"},
	{name: "git reset --hard", regex: "\($git)reset\\s[^;&|\\n]*--hard\\b"},
	{name: "git add of everything", regex: "\($git)add\\s+([^;&|\\n]*\\s)?[\"\u0027]?(-[a-zA-Z]*[Au][a-zA-Z]*|--all|--update|\\./?|:/|\\*)\($end)"},
	{name: "git commit of everything", regex: "\($git)commit(\\s+\($argument))*\\s+(-[einopqsvz]*a[a-zA-Z]*|--all|--\\s+(\\./?|:/))\($end)"},
	{name: "chezmoi apply/update", regex: "\($start)chezmoi\\s+([^;&|\\n]*\\s)?(--)?(apply|update)\\b"}
]
| map(select(.regex as $regex | $command | test($regex))) | first // empty
| {hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
	permissionDecisionReason: "/imsleeping blocks \(.name). No workaround: skip it + put it in the report. Dean can run it himself."}}
