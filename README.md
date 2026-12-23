# Lean Skills for Atlassian

Two agent skills that make coding agents use fewer tokens when they work with
Jira and Confluence through the Teamwork Graph CLI (`twg`):

- `twg-jira-lean`: workitem reads, JQL queries, creates, updates, transitions
  and comments, with field selection, batch limits, an ADF-to-text filter for
  descriptions and comments, and single-shot writes.
- `twg-confluence-lean`: page reads as Markdown, CQL search, comments, and
  single creates or updates, with helpers to list results and pull one section
  out of a long page.

Both skills route anything outside their scope (whiteboards, databases, exports,
permissions, Jira administration, duplicates) to the official `twg` skills.

> Community project. Not affiliated with, endorsed by, or supported by
> Atlassian. Jira, Confluence, and Atlassian are trademarks of Atlassian Pty Ltd.

## Requirements

- `twg` installed and signed in. Atlassian's installer is described at
  https://developer.atlassian.com/cloud/twg-cli/ and the official plugin is at
  https://github.com/atlassian-labs/twg-plugins.
- Optional: the official `twg` skills (`twg skills install --yes`). These skills
  are self-contained for everyday reads and single changes; they hand off to
  `twg-jira` and `twg-confluence` only for the out-of-scope cases above.
- `jq`, `awk`, and `grep` on PATH.

Set `TWG_AGENT_DEFAULTS=1` in the environment your agent runs in.

## Install in Claude Code

```text
/plugin marketplace add serj1408/lean-skills-for-atlassian
/plugin install lean-skills-for-atlassian@lean-skills-for-atlassian
```

The skill descriptions ask Claude to prefer them over the root `twg`,
`twg-jira` and `twg-confluence` skills. If Claude still picks an official skill
for everyday Jira or Confluence reads, quarantine that skill with `twg skills`.

Or run `scripts/setup-twg-mac.sh --with-lean` on macOS.

## Default project

If most of your work is in one Jira project, give `twg-jira-lean` its key when it
asks, or say "set my default Jira project to KAN". It is saved on your machine
in `~/.config/lean-skills-for-atlassian/config`, outside the plugin folder, so
updates keep it:

```text
jira_project=KAN
```

Lists and searches are then limited to that project and new issues go into it.
Naming another project or saying "all projects" overrides it. Delete the file to
be asked again.

## Update check

When Claude Code starts, the plugin runs `twg upgrade --check` at most once a
day and tells you if a newer stable `twg` exists. It never upgrades by itself.
`twg upkeep status` shows whether twg's own scheduled check is also on.

## Testing

- `tests/validate-commands.sh`: read-only check that twg accepts every command and
  flag the skills use, and that each recipe's `jq` filter (read from the
  SKILL.md files) works on your real output. See `tests/README.md`.
- `bench/`: token benchmark against the Atlassian MCP server. See `bench/README.md`.
- `evals/`: behaviour checks with `claude plugin eval`. See `evals/README.md`.

## Status

Not yet tested against a live `twg` install. Try one write in a sandbox project
before relying on the write rules.

## Credits and license

Copyright 2026 Sergey Abramov. Licensed under the Apache License 2.0. See
`LICENSE` and `NOTICE`.

If you build on these skills, please credit Sergey Abramov and link back to
https://github.com/serj1408/lean-skills-for-atlassian.

Based on Atlassian's `twg` skills (Apache-2.0):
https://github.com/atlassian/twg-cli/tree/main/skills
