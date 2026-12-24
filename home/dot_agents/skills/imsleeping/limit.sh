#!/bin/sh
# prints go / slow / wait <seconds> / stop / error + usage, for /imsleeping
# wait is max 7000 ∵ claude kills background commands after 2h
# usage only comes w/ an answer ∴ smallest possible question
set -u
five_hour_slow=50 # % used, from here only important work
five_hour_max=65  # % used
weekly_behind=-5  # weekly % used has to be this far below % of week thats gone, negative = may be ahead

# ⚠ env -i ∵ ANTHROPIC_API_KEY from delta would bill api instead of subscription
echo 'reply with only: ok' |
	env -i HOME="$HOME" PATH="$PATH" CLAUDE_CONFIG_DIR="$HOME/.agents" \
		timeout 60 "${CLAUDE_CODE_EXECPATH:-claude}" -p --model haiku --max-turns 1 --tools '' \
		--strict-mcp-config --no-session-persistence --output-format stream-json --verbose |
	jq -rs --argjson five_slow "$five_hour_slow" --argjson five_max "$five_hour_max" --argjson behind "$weekly_behind" '
		# unifiedWindows isnt documented, can disappear
		[.[] | select(.type == "rate_limit_event") | .rate_limit_info.unifiedWindows] | last
		| if .five_hour.utilization == null or .seven_day.utilization == null then "error: no usage numbers from claude"
		else (.five_hour.utilization * 100 | round) as $five
		| (.seven_day.utilization * 100 | round) as $week
		| ((now - .seven_day.resetsAt + 604800) / 6048 | round) as $gone
		| (if $week > $gone - $behind then "stop"
			elif $five > $five_max then "wait \([[.five_hour.resetsAt - now + 60, 60] | max, 7000] | min | floor)"
			elif $five > $five_slow then "slow"
			else "go" end)
			+ ": 5h \($five)%, week \($week)% used + \($gone)% gone" end' ||
	echo 'error: cant read usage'
