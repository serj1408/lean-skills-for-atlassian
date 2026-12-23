#!/usr/bin/env bash
# Checks that the twg commands and flags the skills recommend are accepted by
# your installed twg and return the shapes the skills expect.
#
# Read-only: it runs queries, gets, metadata lookups, and help. It never creates,
# updates, transitions, comments, or deletes anything.
#
# Usage: tests/validate-commands.sh [--site SITE] [--with-transitions] [--with-rovo] [--keep]
#   --site SITE         pass --site to every twg call
#   --with-transitions  also run read-only transition discovery on one issue
#   --with-rovo         also run `twg rovo search` (may use Rovo credits)
#   --keep              keep raw outputs (they contain data from your account)
#
# Works with macOS bash 3.2. Needs twg (signed in) and jq.

set -u

SITE_ARGS=()
WITH_TRANSITIONS=0
WITH_ROVO=0
KEEP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --site) SITE_ARGS=(--site "$2"); shift 2 ;;
    --with-transitions) WITH_TRANSITIONS=1; shift ;;
    --with-rovo) WITH_ROVO=1; shift ;;
    --keep) KEEP=1; shift ;;
    -h|--help) sed -n '2,15p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

for bin in twg jq; do
  command -v "$bin" >/dev/null 2>&1 || { echo "missing: $bin" >&2; exit 2; }
done

export TWG_AGENT_DEFAULTS=1
OUT_DIR=$(mktemp -d "${TMPDIR:-/tmp}/twg-validate.XXXXXX")
PASS=0 FAIL=0 WARN=0 SKIP=0
N=0

cleanup() { [ "$KEEP" = 1 ] && echo "raw outputs kept in $OUT_DIR" || rm -rf "$OUT_DIR"; }
trap cleanup EXIT

report() { # status, name, detail
  printf '%-5s %-46s %s\n' "$1" "$2" "$3"
  case "$1" in PASS) PASS=$((PASS+1)) ;; FAIL) FAIL=$((FAIL+1)) ;; WARN) WARN=$((WARN+1)) ;; SKIP) SKIP=$((SKIP+1)) ;; esac
}

# run NAME CHECK_JQ ARGS... : runs `twg ARGS --site ...`, then applies CHECK_JQ
# (a jq filter that must print "true") to stdout. CHECK_JQ "-" skips the shape check.
run() {
  name=$1; check=$2; shift 2
  N=$((N+1))
  out="$OUT_DIR/$N.out"; err="$OUT_DIR/$N.err"
  twg "$@" ${SITE_ARGS[@]+"${SITE_ARGS[@]}"} >"$out" 2>"$err"
  code=$?
  LAST_OUT=$out
  if [ "$code" -ne 0 ]; then
    msg=$(jq -r '.error.message // empty' "$out" 2>/dev/null | head -1)
    [ -z "$msg" ] && msg=$(grep -h -m1 -iE 'error|unknown|invalid|not ' "$err" "$out" 2>/dev/null | head -1)
    report FAIL "$name" "exit $code: ${msg:-see $err}"
    return 1
  fi
  if grep -qiE 'matched no fields|selectUnmatched|selectUnresolved|deprecated' "$err" "$out" 2>/dev/null; then
    report WARN "$name" "$(grep -m1 -ihE 'matched no fields|selectUnmatched|selectUnresolved|deprecated' "$err" "$out" | head -1)"
    return 0
  fi
  if [ "$check" != "-" ] && [ "$(jq -r "$check" "$out" 2>/dev/null)" != "true" ]; then
    report FAIL "$name" "accepted, but output shape differs from what the skill expects"
    return 1
  fi
  report PASS "$name" ""
}

skip() { report SKIP "$1" "$2"; }

J=(-o json --output-summary none)   # raw JSON on stdout, for shape checks
A=(--output json --output-summary auto) # the agent-mode flags the skills use

echo "twg: $(twg --version 2>/dev/null | head -1)"
echo

echo "== Jira"
KEY=""; PROJECT=""; ITYPE=""; WORD=""
if run "query --jql --fields (raw JSON)" '(.data.issues | type) == "array"' \
     jira workitem query --jql 'assignee = currentUser() ORDER BY updated DESC' \
     --fields summary,status,issuetype --limit 2 "${J[@]}"; then
  KEY=$(jq -r '.data.issues[0].key // empty' "$LAST_OUT")
  KEY2=$(jq -r '.data.issues[1].key // empty' "$LAST_OUT")
  PROJECT=${KEY%%-*}
  ITYPE=$(jq -r '.data.issues[0].issuetype.name // .data.issues[0].fields.issuetype.name // empty' "$LAST_OUT")
  WORD=$(jq -r '.data.issues[0].summary // .data.issues[0].fields.summary // empty' "$LAST_OUT" | tr -cs '[:alnum:]' '\n' | awk 'length($0) > 3 {print; exit}')
fi
run "query --agent-fields @compact" - jira workitem query --jql 'assignee = currentUser() ORDER BY updated DESC' --limit 2 "${A[@]}" --agent-fields @compact
run "query --agent-fields @rows" - jira workitem query --jql 'assignee = currentUser() ORDER BY updated DESC' --limit 2 "${A[@]}" --agent-fields @rows
run "query --select data.issues.key" - jira workitem query --jql 'assignee = currentUser() ORDER BY updated DESC' --limit 2 -o json --select data.issues.key
run "query --output-summary stats" - jira workitem query --jql 'assignee = currentUser() ORDER BY updated DESC' --limit 2 --output json --output-summary stats
run "help describe (one-lookup rule)" - help describe "jira workitem get"
run "create-check JQL (writes.md)" '(.data.issues | type) == "array"' \
  jira workitem query --jql 'creator = currentUser() AND created >= -15m AND summary ~ "\"twg validate probe\"" ORDER BY created DESC' --limit 3 "${J[@]}"

if [ -n "$KEY" ]; then
  run "get KEY --fields (one key: .data array)" '(.data | type) == "array"' jira workitem get "$KEY" --fields summary,status,assignee "${J[@]}"
  if [ -n "${KEY2:-}" ]; then
    run "get KEY KEY (batch: .data.items[].data)" '(.data.items | type) == "array" and (.data.items[0] | has("ok"))' \
      jira workitem get "$KEY" "$KEY2" --fields summary,status "${J[@]}"
  else
    skip "get KEY KEY (batch shape)" "only one issue assigned to you"
  fi
  if run "get KEY --comments (ADF fields)" '(.data | type) == "array"' jira workitem get "$KEY" --comments "${J[@]}"; then
    flat=$(jq -r 'def adf: if type == "object" then [.content[]? | [.. | objects | select(.type == "text") | .text] | join("")] | join("\n") else (. // "") end;
      .data | (if type == "array" then . else [.items[].data] end)[]
      | "\(.key) [\(.status.name)] \(.summary)", (.description | adf),
        (.comments[-3:][]? | "\(.created[:10]) \(.author.displayName): \(.body | adf)")' "$LAST_OUT" 2>&1)
    dtype=$(jq -r '.data[0].description | type' "$LAST_OUT" 2>/dev/null)
    if [ $? -ne 0 ] || printf '%s' "$flat" | grep -q '^jq: error'; then
      report FAIL "ADF filter (SKILL.md Rich text)" "jq error: $(printf '%s' "$flat" | head -1)"
    elif printf '%s' "$flat" | head -1 | grep -q '^null \[null\]'; then
      report FAIL "ADF filter (SKILL.md Rich text)" "key/status/summary paths not found"
    else
      report PASS "ADF filter (SKILL.md Rich text)" "description type: $dtype"
    fi
  fi
  run "field update-metadata" - jira workitem field update-metadata --id "$KEY" "${A[@]}"
  run "field update-metadata --include-system-fields" - jira workitem field update-metadata --id "$KEY" --include-system-fields "${A[@]}"
  if [ -n "$ITYPE" ]; then
    run "field create-metadata --space --type" - jira workitem field create-metadata --space "$PROJECT" --type "$ITYPE" "${A[@]}"
  else
    skip "field create-metadata" "issue type not found in query output"
  fi
  if [ "$WITH_TRANSITIONS" = 1 ]; then
    run "transition --id (discovery only)" - jira workitem transition --id "$KEY" -o json
  else
    skip "transition discovery" "pass --with-transitions to run"
  fi
else
  skip "Jira checks that need an issue key" "no issue assigned to you"
fi
if [ -n "$WORD" ]; then
  run "search --limit --fields" - jira workitem search "$WORD" --limit 2 --fields summary,status "${A[@]}"
else
  skip "search" "no word to search for"
fi
if [ "$WITH_ROVO" = 1 ]; then
  run "rovo search --app jira" - rovo search "${WORD:-status}" --app jira --limit 2 "${A[@]}"
else
  skip "rovo search --app jira" "pass --with-rovo to run (may use Rovo credits)"
fi

echo
echo "== Confluence"
PAGE=""; PAGE2=""
FIND_IDS='[.. | objects | select(has("id") and has("title")) | .id | tostring]'
if run "search query --cql --limit (raw JSON)" "($FIND_IDS | length) >= 0" \
     confluence search query --cql 'creator = currentUser() AND type = page ORDER BY lastmodified DESC' --limit 2 "${J[@]}"; then
  PAGE=$(jq -r "$FIND_IDS | .[0] // empty" "$LAST_OUT")
  PAGE2=$(jq -r "$FIND_IDS | .[1] // empty" "$LAST_OUT")
fi
run "create-check CQL (Write once)" - confluence search query --cql 'creator = currentUser() AND title = "twg validate probe" AND created >= now("-15m")' --limit 3 "${A[@]}"
run "content body-formats html" - confluence content body-formats html
run "help describe confluence content get" - help describe "confluence content get"

if [ -n "$PAGE" ]; then
  run "content get --detail full --format md" '(.data.body.outputFile // .data.body.value) != null' \
    confluence content get "$PAGE" --detail full --format md "${J[@]}"
  run "content get --agent-fields data.title" - confluence content get "$PAGE" "${A[@]}" --agent-fields data.title
  if [ -n "$PAGE2" ]; then
    run "content get ID ID (batch: .data.items[])" '(.data.items | type) == "array" and (.data.items[0] | has("ok"))' \
      confluence content get "$PAGE" "$PAGE2" --detail full --format md "${J[@]}"
  else
    skip "content get batch shape" "only one page found"
  fi
  run "content comments list --body-format md" - confluence content comments list --id "$PAGE" --body-format md --limit 1 "${A[@]}"
else
  skip "Confluence checks that need a page ID" "no page created by you found"
fi
if [ "$WITH_ROVO" = 1 ]; then
  run "rovo search --app confluence" - rovo search "status" --app confluence --limit 2 "${A[@]}"
else
  skip "rovo search --app confluence" "pass --with-rovo to run (may use Rovo credits)"
fi

echo
echo "== Recipes (jq filters read from the SKILL.md files)"
ROOT=$(cd "$(dirname "$0")/.." && pwd)
# recipe NAME FILE KEYWORD TWG_ARGS... : runs the twg part, then the recipe's jq on its output
recipe() {
  rname=$1; file=$2; key=$3; shift 3
  p=$(perl -0777 -e 'my $k = shift; local $/; my $s = <>; while ($s =~ /```bash\n(.*?)```/sg) { my $b = $1; if ($b =~ /\| jq -r \x27(.*)\x27(?:\s*\|\s*awk.*)?\s*\z/s) { my $p = $1; if (index($p, $k) >= 0) { print $p; exit } } }' "$key" "$file")
  [ -n "$p" ] || { report FAIL "$rname" "recipe not found in $file"; return 1; }
  run "$rname (twg)" - "$@" || return 1
  if ! res=$(jq -r "$p" "$LAST_OUT" 2>&1); then
    report FAIL "$rname (jq)" "$(printf '%s' "$res" | head -1)"; return 1
  fi
  n=$(printf '%s' "$res" | grep -c . || true)
  if [ "$n" -eq 0 ]; then report WARN "$rname (jq)" "no lines (fine if the result is empty)"
  else report PASS "$rname (jq)" "$n lines, first: $(printf '%s' "$res" | head -1 | cut -c1-60)"; fi
}
JS="$ROOT/skills/twg-jira-lean/SKILL.md"; CS="$ROOT/skills/twg-confluence-lean/SKILL.md"
recipe "recipe: my open issues" "$JS" '.data.issues[] |' \
  jira workitem query --jql 'assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC' \
  --fields summary,status,updated --limit 20 "${J[@]}"
recipe "recipe: latest issue with comments" "$JS" 'No issues assigned' \
  jira workitem query --jql 'assignee = currentUser() ORDER BY updated DESC' --fields summary,status,description,comment --limit 1 "${J[@]}"
if [ -n "$KEY" ]; then
  recipe "recipe: list issues by key" "$JS" '"unassigned"' jira workitem get "$KEY" ${KEY2:+"$KEY2"} --fields summary,status,assignee "${J[@]}"
  recipe "recipe: get with comments (ADF)" "$JS" 'def adf' jira workitem get "$KEY" --comments "${J[@]}"
  if [ "$WITH_TRANSITIONS" = 1 ]; then
    recipe "recipe: transitions" "$JS" 'has("to")' jira workitem transition --id "$KEY" "${J[@]}"
  else
    skip "recipe: transitions" "pass --with-transitions to run (read-only)"
  fi
else
  skip "recipe: get / transitions" "no issue assigned to you"
fi
recipe "recipe: my recent pages" "$CS" '.data.results?' \
  confluence search query --cql 'type = page AND contributor = currentUser() ORDER BY lastmodified DESC' --limit 10 "${J[@]}"
if [ -n "$PAGE" ]; then
  recipe "recipe: page comments" "$CS" 'has("body")' confluence content comments list --id "$PAGE" --body-format md --limit 10 "${J[@]}"
  recipe "recipe: read page (title, first section)" "$CS" '.data.title, ""' confluence content get "$PAGE" --detail full --format md "${J[@]}"
else
  skip "recipe: page comments / read page" "no page created by you found"
fi

echo
echo "passed $PASS, failed $FAIL, warnings $WARN, skipped $SKIP"
[ "$FAIL" -eq 0 ]
