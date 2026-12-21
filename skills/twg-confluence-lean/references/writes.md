# Confluence writes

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

Add `-o json --output-summary auto --agent-fields @compact` to writes and read-backs.
