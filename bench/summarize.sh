#!/usr/bin/env bash
# Summarize a bench/run.sh results folder: medians per task and arm.
# Usage: bench/summarize.sh bench/results/<timestamp>
set -euo pipefail
DIR="${1:?usage: summarize.sh <results dir>}"

for f in "$DIR"/*.jsonl; do
  b="$(basename "$f" .jsonl)"           # arm.task.run
  jq -s -c --arg arm "${b%%.*}" --arg task "$(echo "$b" | cut -d. -f2)" '
    (map(select(.type=="result")) | first) as $r
    | if $r == null then {arm: $arm, task: $task, ok: false} else
      ($r.usage) as $u
      | {arm: $arm, task: $task, ok: ($r.is_error | not),
         input: ($u.input_tokens + $u.cache_creation_input_tokens + $u.cache_read_input_tokens),
         output: $u.output_tokens,
         peak: ([$u.iterations[]? | .input_tokens + .cache_creation_input_tokens + .cache_read_input_tokens] | max // 0),
         cost: $r.total_cost_usd,
         turns: $r.num_turns,
         tools: ([.[] | select(.type=="assistant") | .message.content[]? | select(.type=="tool_use")] | length),
         result_chars: ([.[] | select(.type=="user") | .message.content[]? | select(type=="object" and .type=="tool_result")
                         | .content | if type=="string" then length else tostring | length end] | add // 0),
         denials: ($r.permission_denials // [] | length),
         answer: $r.result}
      end' "$f"
done > "$DIR/runs.ndjson"

jq -s -r '
  def med: sort | if length == 0 then 0 else .[(length - 1) / 2 | floor] end;
  def n: (round | tostring) as $s | [range(0; ($s | length); 3)] | map($s[([0, ($s|length) - . - 3] | max):(($s|length) - .)]) | reverse | join(",");
  group_by(.task, .arm)
  | map({task: .[0].task, arm: .[0].arm, runs: length, failed: (map(select(.ok | not)) | length)}
        + (map(select(.ok)) as $ok | {
            input: ($ok | map(.input) | med), output: ($ok | map(.output) | med),
            peak: ($ok | map(.peak) | med), cost: ($ok | map(.cost) | med),
            turns: ($ok | map(.turns) | med), tools: ($ok | map(.tools) | med),
            result_chars: ($ok | map(.result_chars) | med), denials: ($ok | map(.denials) | add // 0)}))
  | (["| task | arm | runs (failed) | input tokens | output | peak context | cost $ | turns | tool calls | tool result chars | denials |",
      "|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|"]
     + map(if .runs == .failed then "| \(.task) | \(.arm) | \(.runs) (\(.failed)) | - | - | - | - | - | - | - | - |"
           else "| \(.task) | \(.arm) | \(.runs) (\(.failed)) | \(.input | n) | \(.output | n) | \(.peak | n) | \(.cost * 1000 | round / 1000) | \(.turns) | \(.tools) | \(.result_chars | n) | \(.denials) |" end))
    as $table
  | (map(select(.task != "idle")) as $rows
     | ($rows | map(.arm) | unique) as $arms
     | ($rows | group_by(.task) | map(select((map(select(.runs > .failed)) | length) == ($arms | length)) | .[0].task)) as $both
     | ($rows | map(.task) | unique - $both) as $skipped
     | ($rows | map(select(.task as $t | $both | index($t))) | group_by(.arm)
        | map("- **\(.[0].arm)**: \(map(.input) | add | n) input tokens, \(map(.output) | add | n) output tokens, $\(map(.cost) | add * 1000 | round / 1000) across \(length) tasks (sum of medians)"))
       + (if ($skipped | length) > 0 then ["- Left out because an arm had no successful run: \($skipped | join(", "))"] else [] end))
    as $totals
  | (["# Token benchmark", "", "Medians per task and arm. Input tokens = uncached + cache write + cache read, summed over all model calls in the run. Peak context = largest single model call.", ""]
     + $table + ["", "## Totals (excluding idle)", ""] + $totals) | join("\n")
' "$DIR/runs.ndjson" > "$DIR/summary.md"

jq -s -r 'sort_by(.task, .arm) | map("## \(.task) / \(.arm)\n\n\(.answer // "(no result)")\n") | join("\n")' \
  "$DIR/runs.ndjson" > "$DIR/answers.md"

cat "$DIR/summary.md"
echo
echo "Answers for a quality check: $DIR/answers.md"
