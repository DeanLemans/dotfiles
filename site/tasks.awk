# bar of how many checkboxes are done, ∅ w/ less than 3
{
	while (match($0, /<input type="checkbox"[^>]*>/)) {
		count++
		if (substr($0, RSTART, RLENGTH) ~ / checked/) done++
		$0 = substr($0, RSTART + RLENGTH)
	}
}
END { if (count >= 3) printf "<label class=\"tasks\">%d of %d done <progress value=\"%d\" max=\"%d\"></progress></label>\n", done, count, done, count }
