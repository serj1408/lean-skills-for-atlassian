#!/usr/bin/env bash
# Token benchmark: Atlassian MCP vs twg + lean-skills-for-atlassian.
# Runs the same prompts through headless Claude Code in each arm and records
# tokens, cost and turns per run. Runs on your machine, as you. Read-only unless
# you pass --with-writes, which adds create/update/comment/transition/delete
# tasks limited to one test project and/or space you name.
#
# Arms:
#   floor     no MCP, no plugin: baseline for the official and skill arms (idle task)
#   mcp       your Atlassian MCP server only; skills and Bash off
#   mcp-tuned same as mcp, plus the instructions in bench/mcp-tuned.md (opt-in, needs --site)
#   official  twg + Atlassian's official twg skills only; MCP off
#   skill     twg + this plugin only; MCP off
#
# Usage:
#   bench/run.sh [--runs N] [--arms "floor mcp mcp-tuned official skill"] [--tasks "idle jira-mine"]
#                [--model sonnet] [--mcp-name NAME] [--max-turns 15]
#                [--with-writes [--project KEY] [--space KEY]] [--reads-off]
#                [--keys "KAN-1 KAN-2 KAN-3"]   issue keys for the lookup tasks
#                [--epic KEY]                   epic for jira-epic
#                [--site your-site.atlassian.net]  site for the mcp-tuned arm
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
REPO="$(dirname "$HERE")"
RUNS=3
ARMS="floor mcp official skill"
TASKS=""
MODEL=""
MCP_NAME=""
MAX_TURNS=15
WRITE_MAX_TURNS=25
WITH_WRITES=0
READS=1
PROJECT=""
SPACE=""
KEYS=""
EPIC=""
SITE=""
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
    --keys) KEYS="$2"; shift ;;
    --epic) EPIC="$2"; shift ;;
    --site) SITE="$2"; shift ;;
    -h|--help) sed -n '2,21p' "$0"; exit 0 ;;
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
KEYS="$(printf '%s' "$KEYS" | tr ',' ' ' | tr -s ' ' | sed 's/^ //; s/ $//')"
FIRST_KEY="${KEYS%% *}"
KEY_LIST="$(printf '%s' "$KEYS" | sed 's/ /, /g')"

TUNED=""
case " $ARMS " in *" mcp-tuned "*)
  SITE="${SITE#https://}"; SITE="${SITE%%/*}"
  [ -n "$SITE" ] || die "The mcp-tuned arm needs --site your-site.atlassian.net."
  DROP=""; [ -n "$PROJECT" ] || DROP='s/Default Jira project: {PROJECT}\. //'
  TUNED="$(sed -e "$DROP" -e "s/{SITE}/$SITE/g" -e "s/{PROJECT}/$PROJECT/g" "$HERE/mcp-tuned.md")" ;;
esac

case " $ARMS " in *" mcp "*|*" mcp-tuned "*)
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
  # Keep every other MCP server out of the MCP arms so only Atlassian counts.
  MCP_BLOCK=(Bash)
  while IFS= read -r srv; do
    [ -n "$srv" ] && [ "$srv" != "$MCP_NAME" ] && MCP_BLOCK+=("$(prefix "$srv")")
  done <<EOS
$SERVERS
EOS
  echo "MCP server: $MCP_NAME (tools ${MCP_PREFIX}__*); blocked in that arm: ${MCP_BLOCK[*]}"
esac

case " $ARMS " in *" official "*|*" skill "*)
  command -v twg >/dev/null || die "twg not found. Run scripts/setup-twg-mac.sh first." ;;
esac

# The official and skill arms skip user settings, so globally installed skills and
# plugins cannot leak between them. Each loads only its own skills.
ISOLATE=(--setting-sources project,local --strict-mcp-config)

OFFICIAL_DIR=""
case " $ARMS " in *" official "*)
  OFFICIAL_DIR="$(mktemp -d)"
  mkdir -p "$OFFICIAL_DIR/.claude-plugin" "$OFFICIAL_DIR/skills"
  printf '{"name":"twg-official","version":"0.0.0","description":"Official twg skills, for the benchmark"}\n' \
    > "$OFFICIAL_DIR/.claude-plugin/plugin.json"
  for root in "${TWG_SKILLS_DIR:-$HOME/.claude/skills}" "$HOME/.agents/skills"; do
    for d in "$root"/twg*; do
      [ -f "$d/SKILL.md" ] || continue
      [ -e "$OFFICIAL_DIR/skills/${d##*/}" ] || cp -RL "$d" "$OFFICIAL_DIR/skills/${d##*/}"
    done
  done
  [ -f "$OFFICIAL_DIR/skills/twg/SKILL.md" ] \
    || die "Official twg skills not found. Run 'twg skills install --yes', or set TWG_SKILLS_DIR to the folder that holds them."
  echo "Official twg skills: $(ls "$OFFICIAL_DIR/skills" | wc -l | tr -d ' ')"
esac

# Every arm uses the same model. Read the user's default, because the isolated arms skip it.
if [ -z "$MODEL" ] && [ -f "$HOME/.claude/settings.json" ]; then
  MODEL="$(jq -r '.model // empty' "$HOME/.claude/settings.json" 2>/dev/null || true)"
fi
[ -n "$MODEL" ] && echo "Model: $MODEL"
EFFORT=""
[ -f "$HOME/.claude/settings.json" ] && EFFORT="$(jq -r '.effortLevel // empty' "$HOME/.claude/settings.json" 2>/dev/null || true)"

OUT="$HERE/results/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$OUT"
WORK="$(mktemp -d)"   # empty cwd, so no project CLAUDE.md skews any arm
echo "Results: $OUT"

fill() { # text tag
  printf '%s' "$1" | sed -e "s/{KEYS}/$KEY_LIST/g" -e "s/{KEY}/$FIRST_KEY/g" -e "s/{EPIC}/$EPIC/g" -e "s/{PROJECT}/$PROJECT/g" -e "s/{SPACE}/$SPACE/g" -e "s/{TAG}/$2/g"
}

run_one() { # arm task_id prompt run kind
  local arm="$1" id="$2" prompt="$3" n="$4" kind="${5:-read}" file guard turns tag
  file="$OUT/$arm.$id.$n.jsonl"
  if [ "$kind" = write ]; then
    tag="bench${STAMP}${arm//-/}${n}"   # no hyphen: Jira text search would split the tag
    prompt="$(fill "$prompt" "$tag")"; guard="$(fill "$WRITE_GUARD" "$tag")"; turns="$WRITE_MAX_TURNS"
  else
    prompt="$(fill "$prompt" "")"; guard="$READ_GUARD"; turns="$MAX_TURNS"
  fi
  [ "$arm" = mcp-tuned ] && guard="$guard

$TUNED"
  local common=(-p "$prompt" --output-format stream-json --verbose --no-session-persistence
                --max-turns "$turns" --append-system-prompt "$guard")
  [ -n "$MODEL" ] && common+=(--model "$MODEL")
  [ -n "$EFFORT" ] && common+=(--effort "$EFFORT")
  printf '%-9s %-17s run %s ... ' "$arm" "$id" "$n"
  case "$arm" in
    floor)
      (cd "$WORK" && claude "${common[@]}" "${ISOLATE[@]}") < /dev/null > "$file" 2>"$file.err" || true ;;
    mcp|mcp-tuned)
      (cd "$WORK" && claude "${common[@]}" --disable-slash-commands --disallowedTools "${MCP_BLOCK[@]}" \
        --allowedTools "$MCP_PREFIX") < /dev/null > "$file" 2>"$file.err" || true ;;
    official|skill)
      local plugin="$REPO"
      [ "$arm" = official ] && plugin="$OFFICIAL_DIR"
      (cd "$WORK" && TWG_AGENT_DEFAULTS=1 claude "${common[@]}" "${ISOLATE[@]}" --plugin-dir "$plugin" \
        --allowedTools Skill Read Grep Glob "Bash(twg:*)" "Bash(TWG_AGENT_DEFAULTS=1 twg:*)" "Bash(jq:*)" "Bash(awk:*)" "Bash(grep:*)" \
          "Bash(head:*)" "Bash(tail:*)" "Bash(cat:*)" "Bash(wc:*)" "Bash(sed:*)" "Bash(echo:*)" \
          "Bash(printf:*)" "Bash(ls:*)" "Bash(test:*)" "Bash(mktemp:*)") < /dev/null > "$file" 2>"$file.err" || true ;;
    *) die "Unknown arm: $arm" ;;
  esac
  jq -r --arg arm "$arm" --arg srv "$MCP_NAME" '
    select(.type=="system" and .subtype=="init") as $i
    | if ($arm=="mcp" or $arm=="mcp-tuned") then ([$i.mcp_servers[]? | select(.name==$srv) | .status] | first // "missing") as $s
        | if $s=="connected" then empty
          else "WARN mcp server \"\($srv)\" status: \($s); servers this run saw: \([$i.mcp_servers[]? | "\(.name) (\(.status))"] | join(", ") | if . == "" then "none" else . end)" end
      elif $arm=="skill" then
        if ([$i.skills[]? | tostring | select(test("twg-jira-lean"))] | length) == 0 then "WARN twg-jira-lean skill not loaded"
        elif ([$i.skills[]? | tostring | select(test("(^|:)twg(-jira)?$"))] | length) > 0 then "WARN official twg skills leaked into the skill arm"
        else empty end
      elif $arm=="official" then
        if ([$i.skills[]? | tostring | select(test("(^|:)twg$"))] | length) == 0 then "WARN official twg skill not loaded"
        elif ([$i.skills[]? | tostring | select(test("-lean$"))] | length) > 0 then "WARN lean skills leaked into the official arm"
        else empty end
      else empty end' "$file" 2>/dev/null | head -1 | tr '\n' ' '
  jq -r 'select(.type=="result") | "\(.usage.input_tokens + .usage.cache_creation_input_tokens + .usage.cache_read_input_tokens) in / \(.usage.output_tokens) out, $\(.total_cost_usd*1000|round/1000), \(.num_turns) turns\(if .is_error then ", ERROR" else "" end)"' "$file" 2>/dev/null || true
  grep -q '"type":"result"' "$file" || echo "no result (see $file.err)"
}

if [ "$READS" = 1 ]; then
  while IFS="$(printf '\t')" read -r id prompt; do
    case "$id" in ''|'#'*) continue ;; esac
    if [ -n "$TASKS" ]; then case " $TASKS " in *" $id "*) ;; *) continue ;; esac; fi
    case "$prompt" in *"{KEY"*) [ -n "$KEYS" ] || { echo "Skipping $id: pass --keys \"KEY-1 KEY-2\" to run it."; continue; } ;; esac
    case "$prompt" in *"{EPIC}"*) [ -n "$EPIC" ] || { echo "Skipping $id: pass --epic KEY to run it."; continue; } ;; esac
    case "$prompt" in *"{PROJECT}"*) [ -n "$PROJECT" ] || { echo "Skipping $id: pass --project KEY to run it."; continue; } ;; esac
    # Same scope for every arm, so a single-project run compares like with like.
    case "$id" in jira-mine|jira-latest|jira-transitions) [ -z "$PROJECT" ] || prompt="Only use Jira project $PROJECT. $prompt" ;; esac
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
[ -n "$OFFICIAL_DIR" ] && rm -rf "$OFFICIAL_DIR"
"$HERE/summarize.sh" "$OUT"
