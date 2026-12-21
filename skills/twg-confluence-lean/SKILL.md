---
name: twg-confluence-lean
description: >
  Use with root `twg` for Confluence page, live doc, and blog post reads, CQL
  searches, comments, and single creates or updates with small outputs and few
  turns. Use instead of `twg-confluence` for everyday reads and single changes;
  not for Jira, whiteboards, databases, space creation, exports, permissions,
  or twg installation.
---

# twg-confluence-lean

Use with the root `twg` skill when Confluence is the source of truth or a
Confluence write is required. Leave install, upgrade, and sign-in of `twg` to
the user unless they ask for help with it.

Agents: use host-set `TWG_AGENT_DEFAULTS=1` or `TWG_AGENT_DEFAULTS=1 twg <command>`.
If assignments are blocked, pass `--mode agent` with explicit output flags.
On shell `command not found`, use `$HOME/.local/bin/twg` (macOS/Linux) or
`$env:LOCALAPPDATA\Programs\twg\bin\twg.exe` (PowerShell), then tell the user to
add that directory to PATH. Do not treat auth or command errors as PATH failures.
Use `--site <SITE>` from the request or anchor URL.

## First route

| Intent                          | Command                                                                  |
| ------------------------------- | ------------------------------------------------------------------------ |
| Known page, prose question      | `twg confluence content get <id-or-url> --detail full --format md -o json` |
| Several known pages (max 25)    | One `content get <id-or-url...>` call with all of them                   |
| Exact filters (space, title, label, creator, date) | `twg confluence search query --cql '<CQL>'`           |
| Fuzzy topic, location unknown   | `twg rovo search "<topic>" --app confluence --limit 10`, then native get |
| Comments                        | `twg confluence content comments list --id <id> --body-format md`        |
| Access-link URL (`/wiki/access-link/`) | Official `twg-confluence` skill, `references/content.md#access-links` |
| Whiteboard, database, embed, export, permissions, space work | Load the official `twg-confluence` skill |

CQL shapes: `space = "ENG" AND type = page ORDER BY lastmodified DESC`,
`type in (page, blogpost) AND space = ENG AND lastmodified >= now("-7d")`,
`title ~ "release" AND type in (page, blogpost)`. `content list` has no date filter.
Search snippets are candidates: read the selected page before summarizing or editing it.

## Read narrowly

- Read prose with `--format md`. Use `--format html` only to edit, or when you
  need status markers, macros, or table details. If `data.body.lossyConversion`
  is true and a needed detail is missing, fetch `--format html` once.
- Bodies are the expensive part. Pull full text only for the handful of pages
  the answer rests on; lists and metadata come from CQL alone. If you have an
  ID, URL, or space key, go straight to it instead of walking spaces or trees.
- To confirm a title or location, add `--agent-fields data.title` and leave the
  body out. Comments, versions, and permissions are extra calls: make them only
  when the question is about them.
- The body lands in `data.body.outputFile` when present, otherwise in
  `data.body.value`. Batches return `data.items[]` with `input`, `ok`, and
  `data` or `error`; check failures before using results.
- A question about one part of a page needs only that part: pull the section
  or the matching lines from the saved body (see Extract).

## Context budget

| Limit                                  | Default                                  |
| -------------------------------------- | ---------------------------------------- |
| Results per search page                | 25                                       |
| Pages per `content get` call           | 25                                       |
| Size of one tool result in context     | about 5k tokens                          |
| Help lookups after a rejected command  | 1, for that exact command                |
| Corrected retries after that lookup    | 1, then stop and report                  |

Stay inside the space, label, parent, or pages the user named; ask before
searching wider. To page through results, pass the returned `nextCursor` as
`--cursor` with the same filters, and stop when it is missing or comes back
unchanged. Until you have read every page, say the coverage is partial.

Keep the bodies you have saved and work from them. Fetch again only for a new
page of results, content you did not request, a page that may have changed, or
to verify a write. If a result is too big for the budget, cut it down locally
with the Extract commands rather than fetching or printing it again.

Start from this skill's commands rather than from help. Do not list or search
the whole command catalog.

## When a command fails

- Keep stderr and the exit code visible. Never send stderr to `/dev/null`, and
  never report a failed call as "no results".
- An auth or permission error ends the task: report it.
- For a rejected flag or argument, run `twg help describe "<exact command>"`
  once, fix the call, and try one more time. If that fails too, report both errors.
- Follow `error.repair` and `error.retry.guidance` in failed envelopes.

## Extract

List what a `content get` returned, one line per page, without printing bodies:

```bash
jq -r '.data | (if has("items") then .items[] else {ok: true, data: .} end)
  | if .ok then "\(.data.title)\t\(.data.body.outputFile // "inline, \(.data.body.value | length) chars")"
    else "FAILED \(.input): \(.error.message // .error)" end' "$OUT"
```

Print one Markdown section by heading text (case-insensitive), stopping at the
next heading of the same or higher level:

```bash
awk -v h="rollout" '/^#+ /{ if (p && length($1) <= lvl) exit;
  if (!p && index(tolower($0), tolower(h))) { p = 1; lvl = length($1) } } p' "$BODY"
```

For a term search inside a saved body, use `grep -n -C 3 '<term>' "$BODY"`.
`$OUT` is `output_files.stdout`; `$BODY` is `data.body.outputFile` or a file you
saved from `data.body.value`.

## Write once

- Supply the title with the title option; do not repeat it as the first body heading.
- Before writing any page or live doc body, run
  `twg confluence content body-formats html` once per session and follow it.
- Pick the content type by job: `live_doc` for narrative and bare "page" or
  "doc" requests, `page` only for explicit classic or KB intent. For whiteboards
  or databases, load the official `twg-confluence` skill.
- Identify the destination space and parent before create, move, or copy.
- Edit by: read with `--format html --body-only --output-file <path> -o json`
  (add `--draft` for classic pages), keep `data.snapshotToken`, edit the file
  locally, update from the file with the token, then read back. Prefer an
  advertised granular edit operation over rewriting the whole body.
- On a stale snapshot token, refetch and rebase once. Never retry with
  `data.currentSnapshot.token`. If the retry is also stale, report active editing.
- A create runs once. If it returns no page ID or URL, or the result is
  unclear, do not run it again. Look for it with one CQL search:
  `space = <KEY> AND title = "<exact title>" AND creator = currentUser() AND created >= now("-15m")`.
  Exactly one hit means it worked; otherwise report the create as unconfirmed
  and let the user decide. Treat any other unclear write the same way.
- A single change is: one read, the change, one read-back (plus the
  body-formats load for new bodies). Add `--agent-fields @compact` to writes so
  they return the ID and outcome, not the whole page.
- Archive, trash, and purge need the user to name the action and exact targets;
  `--yes` is not that authorization. Trash never authorizes purge.
- Report the resulting URL. For full editing rules, use the official
  `twg-confluence` skill's `references/editing.md`.

## Handoffs

Load `twg-context-discovery` for related Jira work or dependencies,
`twg-responsibility-routing` for owners, `twg-status-rollups` when pages feed a
status report, `twg-space-creation` to create or clone a space.
