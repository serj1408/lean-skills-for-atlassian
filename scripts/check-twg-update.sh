#!/usr/bin/env bash
# SessionStart hook: at most once a day, say when a newer stable twg exists.
# It never upgrades, and it stays silent on any failure.
command -v jq >/dev/null 2>&1 || exit 0
twg="$(command -v twg || echo "$HOME/.local/bin/twg")"
[ -x "$twg" ] || exit 0

stamp="${XDG_CACHE_HOME:-$HOME/.cache}/lean-skills-for-atlassian/update-check"
today="$(date +%Y-%m-%d)"
[ "$(cat "$stamp" 2>/dev/null)" = "$today" ] && exit 0

out="$("$twg" upgrade --check -o json --output-summary none 2>/dev/null)" || exit 0
mkdir -p "$(dirname "$stamp")" && printf '%s\n' "$today" > "$stamp"

printf '%s' "$out" | jq -c '[.. | objects | select(has("targetVersion"))][0]
  | select(.status == "update-available")
  | {systemMessage: "twg \(.targetVersion) is available (you have \(.currentVersion)). Run: twg upgrade"}' 2>/dev/null
exit 0
