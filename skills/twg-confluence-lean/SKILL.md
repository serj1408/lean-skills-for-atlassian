---
name: twg-confluence-lean
description: >
  Default skill for Confluence through the twg CLI. Use it first, instead of
  `twg` or `twg-confluence`, for Confluence pages, live docs and blog posts:
  my recent pages, CQL searches, reading a page or one section of it, comments,
  and single creates or updates. Self-contained: do not load `twg` or
  `twg-confluence` for these. Not for Jira, whiteboards, databases, exports,
  permissions, spaces, or twg installation.
---

# twg-confluence-lean

Each recipe below is one Bash call that prints only the lines the answer needs.
Run the matching recipe first. Do not run `--help`, `help describe` or
`help search` before a first attempt, do not use `twg docs`, and do not load
other twg skills. Never `cat` a twg output file.

## Recipes

My recent pages (lists come from CQL alone, no bodies):

```bash
twg confluence search query --cql 'type = page AND contributor = currentUser() ORDER BY lastmodified DESC' --limit 10 -o json --output-summary none | jq -r 'if .ok == false then error(.error.message // "twg failed") else . end
  | (.data.results? // .data.items? // null) as $r
  | if ($r | type) == "array" then $r[] | (.content // .) as $c
      | [$c.id, ($c.title // .title), ($c.space.key? // .space.key? // $c.spaceKey // .resultGlobalContainer.title? // ""), (.lastModified // $c.version.when // "")]
    else [.. | objects | select(has("id") and has("title"))] | unique_by(.id)[]
      | [.id, .title, (.space.key? // (.space | strings) // .spaceKey // ""), (.lastModified // .version.when // "")] end
  | map(. // "" | tostring) | "\(.[0])\t\(.[1])\t\(.[2])\t\(.[3])"'
```

The last column is the page's last change **by anyone**, and `contributor` matches
pages you created or edited. Say both when the user asks what *they* edited, and
show the times. Do not fetch version history unless they ask who edited last.

Other filters use the same command. CQL shapes:
`space = "ENG" AND type = page ORDER BY lastmodified DESC`,
`type in (page, blogpost) AND lastmodified >= now("-7d")`,
`title ~ "release" AND type in (page, blogpost)`. Use `creator = currentUser()`
for pages I created.

Read one page, or one section of it, as Markdown (one call; this prints the title, then the first section):

```bash
twg confluence content get <ID-or-URL> --detail full --format md -o json --output-summary none | jq -r 'if .ok == false then "ERROR: \(.error.message // .error)" else .data.title, "", (.data.body.value // "BODY_FILE \(.data.body.outputFile)") end' | awk 'NR <= 2 || /^(ERROR|BODY_FILE) / { print; next } /^#{1,6} / { if (lvl && length($1) <= lvl) exit; if (!lvl) lvl = length($1) } { print }' | head -c 6000
```

Same command, other cuts: for a named section use
`awk -v h="<heading words>" 'NR <= 2 { print; next } /^#+ / { if (p && length($1) <= lvl) exit; if (!p && index(tolower($0), tolower(h))) { p = 1; lvl = length($1) } } p'`;
for a term use `grep -n -C 3 '<term>'`; for the whole page drop `awk` and keep
`head -c`. If the output says `BODY_FILE <path>`, run the same cut on that path.

Comments on a page:

```bash
twg confluence content comments list --id <ID> --body-format md --limit 10 -o json --output-summary none | jq -r 'if .ok == false then error(.error.message // "twg failed") elif .data.ok? == false then error(.data.guidance // .data.reason) else . end | [.. | objects | select(has("body"))][] | "\(.author.displayName // .version.by.displayName // "?"): \(.body.value? // .body | tostring | .[:400])"'
```

Fuzzy topic, location unknown: `twg rovo search "<topic>" --app confluence --limit 10`,
then read the chosen page with the recipe above.

## Rules

- **Empty result:** zero rows is an answer. Report it and stop. Do not widen the
  CQL or search other spaces unless the user asks.
- **Failure:** run recipes exactly as written, without `echo $?`, `PIPESTATUS` or
  other additions: permission checks can reject them, and a failure already shows
  as an error. Keep stderr visible; never report a failed call
  as "no results". Auth or permission errors end the task. For a rejected flag,
  run `twg help describe "<exact command>"` once, retry once, then report.
- **Size:** at most 25 results per search. Read full bodies only for the pages
  the answer rests on. Use `--format html` only to edit.
- **Extra calls:** versions, comments and permissions only when the question is
  about them.
- **Scope:** stay inside the space, label, parent or pages the user named.
- `twg` not found: use `$HOME/.local/bin/twg` and tell the user to add it to PATH.
  Use `--site <SITE>` when the request names a site.

## Changes

Before any create, update, move, archive or delete, read `references/writes.md`
and follow it. For whiteboards, databases, exports, permissions or space work,
use the official `twg-confluence` skill.
