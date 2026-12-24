# PreToolUse hook for Bash, 2 users:
#   ~/.agents/settings.json, every session: `--arg awake 1` asks dean before the ones he can want
#   /imsleeping: denies all of them, nobody is there to answer
# only catches mistakes, not a sandbox. looks at where a command starts, so text like `grep "git push"` is fine
"(\"[^\"]*\"|\u0027[^\u0027]*\u0027|\\S+)" as $word
| "(^|[;&|({`\\n]|\\w*sh\\s+-\\w*c\\s+[\"\u0027])\\s*((\\w+=\($word)|sudo|env|command|exec|nohup|time|then|do|else|!|timeout(\\s+-[ks]\\s+\\S+|\\s+-\\S+)*\\s+\\S+)\\s+)*(\\S*/)?" as $start
| "\($start)git(\\s+(-[Cc]|--git-dir|--work-tree)\\s+\($word)|\\s+-\\S+)*\\s+" as $git
# quoted text = 1 argument ∴ -a inside of a commit message is fine
| "(\"[^\"]*\"|\u0027[^\u0027]*\u0027|[^\\s\"\u0027;&|])+" as $argument
| "($|[\\s;&|)\"\u0027])" as $end
| (.tool_input.command // "" | gsub("\\\\\\n"; " ")) as $full
# text isnt a command: drop quoted heredocs (unless a shell reads them), then separators in single quotes (unless sh -c)
| (reduce ($full | split("\n"))[] as $line ({tag: null, lines: []};
		if .tag then
			if ($line | ltrimstr("\t") | gsub("^\\s+"; "")) == .tag then .tag = null else . end
		else
			.lines += [$line]
			| if $line | test("(^|[\\s;&|(/])(\\w*sh|ssh)\\s[^;&|]*<<") then .
				else .tag = ($line | capture("<<-?\\s*[\"\u0027](?<tag>\\w+)[\"\u0027]") // {tag: null}).tag end
		end)
	| .lines | join("\n")
	| gsub("(?<keep>\\\\.|\"(\\\\.|[^\"\\\\])*\"|\\w*sh\\s+-\\w*c\\s+\u0027[^\u0027]*\u0027)|(?<text>\u0027[^\u0027]*\u0027)";
		.keep // (.text | gsub("[;&|({`\\n]"; " ")))) as $command
| [
	{name: "git push", ask: true, regex: "\($git)push\\b"},
	{name: "git reset --hard", ask: true, regex: "\($git)reset\\s[^;&|\\n]*--hard\\b"},
	{name: "git add of everything", regex: "\($git)add\\s+([^;&|\\n]*\\s)?[\"\u0027]?(-[a-zA-Z]*[Au][a-zA-Z]*|--all|--update|\\./?|:/|\\*)\($end)"},
	{name: "git commit of everything", regex: "\($git)commit(\\s+\($argument))*\\s+(-[einopqsvz]*a[a-zA-Z]*|--all|--\\s+(\\./?|:/))\($end)"},
	{name: "chezmoi apply/update", ask: true, regex: "\($start)chezmoi\\s+([^;&|\\n]*\\s)?(--)?(apply|update)\\b"},
	{name: "AI credit in a commit", regex: "\($git)commit\\b", text: "co-authored-by:[^\\n]*(claude|anthropic|openai|codex|copilot|gemini)|generated (with|by) [^\\n]*(claude|codex|copilot|gemini)"}
]
| map(select((.regex as $regex | $command | test($regex)) and (.text as $text | $text == null or ($full | test($text; "i")))))
| ($ARGS.named.awake != null) as $awake
| (map(select(($awake and .ask) | not)) + .) | first // empty
| if $awake and .ask then
	{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "ask",
		permissionDecisionReason: "\(.name): only when Dean asked for it"}}
else
	{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
		permissionDecisionReason: (if $awake then "Deans rules block \(.name). No workaround: name the files / leave the credit out."
			else "/imsleeping blocks \(.name). No workaround: skip it + put it in the report. Dean can run it himself." end)}}
end
