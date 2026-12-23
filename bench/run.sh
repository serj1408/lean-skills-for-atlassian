#!/usr/bin/env bash
# Token benchmark: Atlassian MCP vs twg + lean-skills-for-atlassian.
# Runs the same prompts through headless Claude Code in each arm and records
# tokens, cost and turns per run. Runs on your machine, as you. Read-only unless
# you pass --with-writes, which adds create/update/comment/transition/delete
# tasks limited to one test project and/or space you name.
#
# Arms:
#   floor  built-in tools only, no MCP, no skills: baseline for the idle task
#   mcp    your Atlassian MCP server only; skills and Bash off
#   skill  twg + this plugin (+ official twg skills); MCP off
#
# Usage:
#   bench/run.sh [--runs N] [--arms "floor mcp skill"] [--tasks "idle jira-mine"]
#                [--model sonnet] [--mcp-name NAME] [--max-turns 15]
#                [--with-writes [--project KEY] [--space KEY]] [--reads-off]
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"
RUNS=3
ARMS="floor mcp skill"
TASKS=""
MODEL=""
MCP_NAME=""
MAX_TURNS=15
WRITE_MAX_TURNS=25
WITH_WRITES=0
READS=1
PROJECT=""
SPACE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --runs) RUNS="$2"; shift ;;
    --arms) ARMS="$2"; shift ;;
    --tasks) TASKS="$2"; shift ;;
    --model) MODEL="$2"; shift ;;
    --mcp-name) MCP_NAME="$2"; shift ;;
    --max-turns) MAX_TURNS="$2"; shift ;;
    --with-writes) WITH_WRITES=1 ;;
    --reads-off) READS=0 ;;
    --project) PROJECT="$2"; shift ;;
    --space) SPACE="$2"; shift ;;
    -h|--help) sed -n '2,17p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

die() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
command -v claude >/dev/null || die "claude CLI not found."
command -v jq >/dev/null || die "jq not found."

READ_GUARD="This is a read-only benchmark. Never create, edit, transition, assign, comment on, or delete anything in Jira or Confluence. Answer, then stop."
WRITE_GUARD="This benchmark task is approved by the user. Change only the Jira issue or Confluence page this task creates, whose title contains {TAG}, in Jira project {PROJECT} or Confluence space {SPACE}. Do not create, change, or delete anything else. Do not ask for confirmation."
if [ "$WITH_WRITES" = 1 ]; then
  [ -n "$PROJECT$SPACE" ] || die "--with-writes needs --project KEY and/or --space KEY (a test project or space)."
  echo "Write tasks will create, change and delete items titled bench<timestamp>... in: ${PROJECT:+project $PROJECT} ${SPACE:+space $SPACE}"
fi
STAMP="$(date +%Y%m%d%H%M%S)"

case " $ARMS " in *" mcp "*)
  echo "Reading your MCP servers (claude mcp list)..."
  SERVERS="$(claude mcp list 2>/dev/null | grep -E '^[^ ].*: ' | sed 's/: .*//' || true)"
  if [ -z "$MCP_NAME" ]; then
    MCP_NAME="$(printf '%s\n' "$SERVERS" | grep -i atlassian | head -1 || true)"
    [ -n "$MCP_NAME" ] || die "No Atlassian MCP server found in 'claude mcp list'. Add one, sign in via /mcp, or pass --mcp-name."
  fi
  case "$MCP_NAME" in "claude.ai "*)
    echo "WARN: claude.ai connectors may not load in headless 'claude -p' runs. If runs warn 'missing', add the server with 'claude mcp add' (see bench/README.md) and pass --mcp-name atlassian." ;;
  esac
  prefix() { printf 'mcp__%s' "$(printf '%s' "$1" | sed 's/[^A-Za-z0-9_-]/_/g')"; }
  MCP_PREFIX="$(prefix "$MCP_NAME")"
  # Keep every other MCP server out of the mcp arm so only Atlassian counts.
  MCP_BLOCK=(Bash)
  while IFS= read -r srv; do
    [ -n "$srv" ] && [ "$srv" != "$MCP_NAME" ] && MCP_BLOCK+=("$(prefix "$srv")")
  done <<EOS
$SERVERS
EOS
  echo "MCP server: $MCP_NAME (tools ${MCP_PREFIX}__*); blocked in that arm: ${MCP_BLOCK[*]}"
esac

case " $ARMS " in *" skill "*)
  command -v twg >/dev/null || die "twg not found. Run scripts/setup-twg-mac.sh first."
  PLUGIN_ARGS=()
  if ! claude plugin list 2>/dev/null | grep -q 'lean-skills-for-atlassian@'; then
    PLUGIN_ARGS=(--plugin-dir "$REPO")
    echo "Plugin not installed; loading it from $REPO"
  fi
esac

OUT="$HERE/results/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
WORK="$(mktemp -d)"   # empty cwd, so no project CLAUDE.md skews any arm
echo "Results: $OUT"

fill() { # text tag
  printf '%s' "$1" | sed -e "s/{PROJECT}/$PROJECT/g" -e "s/{SPACE}/$SPACE/g" -e "s/{TAG}/$2/g"
}

run_one() { # arm task_id prompt run kind
  local arm="$1" id="$2" prompt="$3" n="$4" kind="${5:-read}" file guard turns tag
  file="$OUT/$arm.$id.$n.jsonl"
  if [ "$kind" = write ]; then
    tag="bench${STAMP}${arm}${n}"
    prompt="$(fill "$prompt" "$tag")"; guard="$(fill "$WRITE_GUARD" "$tag")"; turns="$WRITE_MAX_TURNS"
  else
    guard="$READ_GUARD"; turns="$MAX_TURNS"
  fi
  local common=(-p "$prompt" --output-format stream-json --verbose --no-session-persistence
                --max-turns "$turns" --append-system-prompt "$guard")
  [ -n "$MODEL" ] && common+=(--model "$MODEL")
  printf '%-6s %-17s run %s ... ' "$arm" "$id" "$n"
  case "$arm" in
    floor)
      (cd "$WORK" && claude "${common[@]}" --strict-mcp-config --disable-slash-commands) < /dev/null > "$file" 2>"$file.err" || true ;;
    mcp)
      (cd "$WORK" && claude "${common[@]}" --disable-slash-commands --disallowedTools "${MCP_BLOCK[@]}" \
        --allowedTools "$MCP_PREFIX") < /dev/null > "$file" 2>"$file.err" || true ;;
    skill)
      (cd "$WORK" && TWG_AGENT_DEFAULTS=1 claude "${common[@]}" --strict-mcp-config ${PLUGIN_ARGS[@]+"${PLUGIN_ARGS[@]}"} \
        --allowedTools Skill Read Grep Glob "Bash(twg:*)" "Bash(jq:*)" "Bash(awk:*)" "Bash(grep:*)" \
          "Bash(head:*)" "Bash(tail:*)" "Bash(cat:*)" "Bash(wc:*)" "Bash(sed:*)" "Bash(echo:*)" \
          "Bash(printf:*)" "Bash(ls:*)" "Bash(test:*)" "Bash(mktemp:*)") < /dev/null > "$file" 2>"$file.err" || true ;;
  esac
  jq -r --arg arm "$arm" --arg srv "$MCP_NAME" '
    select(.type=="system" and .subtype=="init") as $i
    | if $arm=="mcp" then ([$i.mcp_servers[]? | select(.name==$srv) | .status] | first // "missing") as $s
        | if $s=="connected" then empty
          else "WARN mcp server \"\($srv)\" status: \($s); servers this run saw: \([$i.mcp_servers[]? | "\(.name) (\(.status))"] | join(", ") | if . == "" then "none" else . end)" end
      elif $arm=="skill" then
        if ([$i.skills[]? | tostring | select(test("twg-jira-lean"))] | length) > 0 then empty
        else "WARN twg-jira-lean skill not loaded" end
      else empty end' "$file" 2>/dev/null | head -1 | tr '\n' ' '
  jq -r 'select(.type=="result") | "\(.usage.input_tokens + .usage.cache_creation_input_tokens + .usage.cache_read_input_tokens) in / \(.usage.output_tokens) out, $\(.total_cost_usd*1000|round/1000), \(.num_turns) turns\(if .is_error then ", ERROR" else "" end)"' "$file" 2>/dev/null || true
  grep -q '"type":"result"' "$file" || echo "no result (see $file.err)"
}

if [ "$READS" = 1 ]; then
  while IFS="$(printf '\t')" read -r id prompt; do
    case "$id" in ''|'#'*) continue ;; esac
    if [ -n "$TASKS" ]; then case " $TASKS " in *" $id "*) ;; *) continue ;; esac; fi
    for arm in $ARMS; do
      [ "$arm" = floor ] && [ "$id" != idle ] && continue
      n=1
      while [ "$n" -le "$RUNS" ]; do run_one "$arm" "$id" "$prompt" "$n"; n=$((n+1)); done
    done
  done < "$HERE/tasks.tsv"
fi

if [ "$WITH_WRITES" = 1 ]; then
  while IFS="$(printf '\t')" read -r id needs prompt; do
    case "$id" in ''|'#'*) continue ;; esac
    if [ -n "$TASKS" ]; then case " $TASKS " in *" $id "*) ;; *) continue ;; esac; fi
    [ "$needs" = project ] && [ -z "$PROJECT" ] && continue
    [ "$needs" = space ] && [ -z "$SPACE" ] && continue
    for arm in $ARMS; do
      [ "$arm" = floor ] && continue
      n=1
      while [ "$n" -le "$RUNS" ]; do run_one "$arm" "$id" "$prompt" "$n" write; n=$((n+1)); done
    done
  done < "$HERE/tasks-write.tsv"

  # Leftovers: items a run created but did not delete or trash (read-only check).
  if command -v twg >/dev/null; then
    echo; echo "Leftovers from write tasks (delete these by hand if listed):"
    [ -n "$PROJECT" ] && twg jira workitem query --jql "project = $PROJECT AND summary ~ \"bench${STAMP}*\"" --fields summary,status --limit 50 -o json --output-summary none \
      | jq -r '.data.issues[]? | "  Jira \(.key)  \(.summary // .fields.summary)"' || true
    [ -n "$SPACE" ] && twg confluence search query --cql "space = \"$SPACE\" AND type = page AND title ~ \"bench${STAMP}*\"" --limit 50 -o json --output-summary none \
      | jq -r '[.. | objects | select(has("id") and has("title"))] | unique_by(.id)[] | "  Confluence \(.id)  \(.title)"' || true
    echo "  (end of list)"
  fi
fi

rmdir "$WORK" 2>/dev/null || true
"$HERE/summarize.sh" "$OUT"
