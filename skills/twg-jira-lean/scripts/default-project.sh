#!/usr/bin/env bash
# Prints the saved default Jira project, or saves one: default-project.sh [KEY|none]
set -eu
file="${XDG_CONFIG_HOME:-$HOME/.config}/lean-skills-for-atlassian/config"
# With no argument, print the rules for the saved state only, so the skill
# carries no text that does not apply.
if [ $# -eq 0 ]; then
  key=""
  if [ -f "$file" ]; then key="$(sed -n 's/^jira_project=//p' "$file")"; fi
  case "$key" in
    none) echo "Default project: declined. No filter; do not ask." ;;
    "")
      echo "No default project saved. A request that names a project or key: never mention it."
      echo "A request that names neither: answer, then ask once"
      echo "\"Want to save a default Jira project? Reply with its key, or 'no'.\" (before a create,"
      echo "ask first)." ;;
    *)
      echo "Default project: $key. You MUST add it to the recipe's JQL, keeping ORDER BY outside:"
      echo "project = \"$key\" AND (<conditions>) ORDER BY updated DESC. Words only: text ~ \"<words>\"."
      echo "Creates go into $key. Not for known keys or JQL the user wrote. A project the user"
      echo "names wins; \"all projects\" removes the filter. Name the project in the answer." ;;
  esac
  exit 0
fi
if [[ ! "$1" =~ ^([A-Za-z][A-Za-z0-9_]*)$ ]]; then
  echo "not a project key: $1" >&2
  exit 2
fi
mkdir -p "$(dirname "$file")"
printf 'jira_project=%s\n' "$1" > "$file"
cat "$file"
