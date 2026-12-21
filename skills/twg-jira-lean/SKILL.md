---
name: twg-jira-lean
description: >
  Token-lean Jira through the twg CLI: read workitems, search and run JQL,
  create, update, transition, and comment with small outputs and few turns.
  Load with root `twg`. Use instead of `twg-jira` for everyday reads and single
  changes; not for Confluence, cross-product research, or twg installation.
---

# twg-jira-lean

Jira is the source of truth here, or the user wants a Jira change. "Issue" and
"workitem" mean the same object. Leave install, upgrade, and sign-in of `twg`
to the user unless they ask for help with it.

Agents: use host-set `TWG_AGENT_DEFAULTS=1` or `TWG_AGENT_DEFAULTS=1 twg <command>`.
If assignments are blocked, pass `--mode agent` with explicit output flags.
On shell `command not found`, use `$HOME/.local/bin/twg` (macOS/Linux) or
`$env:LOCALAPPDATA\Programs\twg\bin\twg.exe` (PowerShell), then tell the user to
add that directory to PATH. Do not treat auth or command errors as PATH failures.
Use `--site <SITE>` from the request or anchor URL.

## Pick the command

| You have                         | Run                                                                  |
| -------------------------------- | -------------------------------------------------------------------- |
| One or more issue keys           | `twg jira workitem get <KEY> [<KEY> ...] --fields <needed fields>`   |
| Exact conditions (project, status, assignee, dates) | `twg jira workitem query --jql '<JQL>' --fields <needed fields> --limit 20` |
| Words, no exact conditions       | `twg jira workitem search "<words>" --limit 10`                      |
| A concept, wording unknown       | `twg rovo search "<topic>" --app jira`                               |
| A change to make                 | `references/writes.md`                                               |
| Duplicates, admin, boards, links, rich-text editing | The official `twg-jira` skill                     |

Search hits are leads, not answers: confirm final status and fields with `get`
or `query`. All known keys go into one `get`; do not call it once per key. If
`query --fields` already returns what you need, skip the follow-up `get`.
Jira projects are not Atlas projects. For "what should I pick next", query
actual open Jira work or the requested board backlog.

## Context budget

| Limit                                  | Default                                      |
| -------------------------------------- | -------------------------------------------- |
| Rows per list or search page           | 20; up to 100 only when the result goes to a file |
| Keys per `get` call                    | 20                                           |
| Size of one tool result in context     | about 5k tokens                              |
| Help lookups after a rejected command  | 1, for that exact command                    |
| Corrected retries after that lookup    | 1, then stop and report                      |

Name the fields the answer needs. Comments, remote links, and `--full` cost a
lot, so add them only when the question is about them. If you already know the
key or project, go straight to it; do not list projects first.

Add `--output json --output-summary auto --agent-fields @compact` to reads.
`@rows` suits lists where key, summary, status, URL, and updated date are
enough; when they are not, list `data.issues.<field>` paths instead. Use
`--output-summary stats` for results that will clearly exceed the budget, and
`--select` only for paths you have already seen.

Read results in this order and stop as soon as you have the fact:

1. `stdout_inline`, when the summary includes it.
2. The file at `output_files.compact`.
3. A `jq` projection of just the missing paths from `output_files.stdout`.

Keep every response you have fetched and work from it. Fetch again only for a
new page, a field you did not request, a state that may have changed, or to
verify a write. Stay inside the project, filter, or keys the user gave; ask
before widening. When a page hits its limit, carry its cursor forward and say
the coverage is partial until you have read the rest.

Start from this skill's commands rather than from help. Do not list or search
the whole command catalog.

## When a command fails

- Keep stderr and the exit code visible. Never send stderr to `/dev/null`, and
  never report a failed call as "no results".
- An auth or permission error ends the task: report it.
- For a rejected flag or argument, run `twg help describe "<exact command>"`
  once, fix the call, and try one more time. If that fails too, report both errors.
- Follow `error.repair` and `error.retry.guidance` in failed envelopes, and do
  not cut error output short with `head`.

## Rich text

`description` and comment `body` fields are Atlassian Document Format (ADF)
objects, not strings. Never print raw ADF into context. Flatten it to plain text
with this `jq` function, one line per top-level block:

```bash
jq -r 'def adf: if type == "object" then [.content[]? | [.. | objects | select(.type == "text") | .text] | join("")] | join("\n") else (. // "") end;
  .data | (if type == "array" then . else [.items[].data] end)[]
  | "\(.key) [\(.status.name)] \(.summary)", (.description | adf),
    (.comments[-3:][]? | "\(.created[:10]) \(.author.displayName): \(.body | adf)")' "$OUT"
```

`$OUT` is `output_files.stdout` from the `get` call. One key returns `.data` as an
array; several keys return `.data.items[].data`. Comments are present only when
`--comments` was requested. Flattening drops formatting, tables become run-on
text, and mentions and links lose their targets. To edit a description or
comment, read the raw ADF of that one field instead, then follow the official
`twg-jira` skill's `references/rich-content.md`.

## Changes

Before any create, update, transition, comment, or delete, read
`references/writes.md` and follow it. Required field values are the user's
decision: ask rather than pick one. A request to cancel does not imply a
Resolution such as `Won't Do`.

## Handoffs

Load `twg-context-discovery` for dependencies or related docs,
`twg-responsibility-routing` for owners, `twg-status-rollups` for sprint or
project synthesis, `twg-engineering-work` to trace Jira to PRs.
