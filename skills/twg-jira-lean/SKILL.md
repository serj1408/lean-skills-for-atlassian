---
name: twg-jira-lean
description: >
  Default skill for Jira through the twg CLI. Use it first, instead of `twg` or
  `twg-jira`, for Jira issues (workitems): my issues, an issue's details or
  comments, JQL searches, available transitions, and single creates, updates,
  transitions or comments. Self-contained: do not load `twg` or `twg-jira` for
  these. Not for Confluence, boards, admin, or twg installation.
---

# twg-jira-lean

Each recipe below is one Bash call that prints only the lines the answer needs.
Run the matching recipe first. Do not run `--help`, `help describe` or
`help search` before a first attempt, and do not load other twg skills.

All reads end in `-o json --output-summary none | jq ...`, so JSON goes straight
to `jq` and nothing is written to a file. Never `cat` a twg output file.

## Recipes

My open issues (drop the status filter for "all my issues"):

```bash
twg jira workitem query --jql 'assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC' --fields summary,status,updated --limit 20 -o json --output-summary none | jq -r '.data.issues[] | "\(.key)\t\(.status.name? // .status // .fields.status.name?)\t\(.summary // .fields.summary)"'
```

Any JQL: same command, your JQL, the fields you need. Words but no exact
conditions: `twg jira workitem search "<words>" --limit 10 -o json --output-summary none`.

A list of known issues, one line each (all keys in one call, no descriptions):

```bash
twg jira workitem get <KEY> [<KEY>...] --fields summary,status,assignee -o json --output-summary none | jq -r '.data | (if type == "array" then . else [.items[] | if .ok == false then {key: .input, summary: "ERROR: \(.error.message // .error)"} else .data end] end)[] | "\(.key)\t\(.status.name? // .status // "")\t\(.assignee.displayName? // .assignee // "unassigned")\t\(.summary // "")"'
```

One or more known issues with description and last comments (all keys in one call):

```bash
twg jira workitem get <KEY> [<KEY>...] --comments -o json --output-summary none | jq -r 'def adf: if type == "object" then [.content[]? | [.. | objects | select(.type == "text") | .text] | join("")] | join("\n") else (. // "") end;
  .data | (if type == "array" then . else [.items[].data] end)[]
  | "\(.key) [\(.status.name? // .status)] \(.summary)", (.description | adf),
    (.comments[-2:][]? | "\(.created[:10]) \(.author.displayName): \(.body | adf)")'
```

Leave out `--comments` when the question is not about comments.

My most recently updated issue with description and last comments, without knowing its key (one call):

```bash
twg jira workitem query --jql 'assignee = currentUser() ORDER BY updated DESC' --fields summary,status,description,comment --limit 1 -o json --output-summary none | jq -r 'def adf: if type == "object" then [.content[]? | [.. | objects | select(.type == "text") | .text] | join("")] | join("\n") else (. // "") end;
  if (.data.issues | length) == 0 then "No issues assigned to you." else .data.issues[0] | (.fields // {}) as $f
  | "\(.key) [\(.status.name? // .status // $f.status.name?)] \(.summary // $f.summary)", ((.description // $f.description) | adf),
    ((.comments // .comment.comments? // $f.comment.comments? // [])[-2:][] | "\((.created // "")[:10]) \(.author.displayName // "?"): \(.body | adf)") end'
```

For transitions on that issue, take the key from the first line and use the recipe below.

If nothing is assigned and the user said "my issue" (not "assigned to me"), run
the same command once more with `assignee = currentUser() OR reporter = currentUser()`
and say that you used an issue they reported.

Available transitions (lists only, changes nothing):

```bash
twg jira workitem transition --id <KEY> -o json --output-summary none | jq -r '[.. | objects | select(has("name") and has("to"))] | unique_by(.id)[] | "\(.id)\t\(.name)\t-> \(.to.name? // .to)"'
```

## Rules

- **Empty result:** zero rows is an answer. Report it and stop. Do not widen the
  JQL, guess account IDs, or search other projects unless the user asks. The one
  exception is the reported-issue fallback above.
- **Failure:** keep stderr and the exit code visible; never report a failed call
  as "no results". Auth or permission errors end the task. For a rejected flag,
  run `twg help describe "<exact command>"` once, retry once, then report.
- **Size:** at most 20 rows and 20 keys per call. Ask for only the fields the
  answer needs. Rich text (`description`, comment `body`) is ADF: always flatten
  it with the `adf` function above, never print it raw.
- **Scope:** stay inside the project, filter or keys the user gave. Do not list
  projects first when you already know the key or project.
- `twg` not found: use `$HOME/.local/bin/twg` and tell the user to add it to PATH.
  Use `--site <SITE>` when the request names a site.

## Changes

Before any create, update, transition, comment or delete, read
`references/writes.md` and follow it. For boards, links, admin or rich-text
editing, use the official `twg-jira` skill.
