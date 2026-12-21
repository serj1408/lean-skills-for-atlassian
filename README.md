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
- The official `twg` skills, installed with `twg skills install --yes`. These
  skills build on the root `twg` skill and hand off to `twg-jira` and
  `twg-confluence`.
- `jq`, `awk`, and `grep` on PATH.

Set `TWG_AGENT_DEFAULTS=1` in the environment your agent runs in.

## Install in Claude Code

```text
/plugin marketplace add serj1408/lean-skills-for-atlassian
/plugin install lean-skills-for-atlassian@lean-skills-for-atlassian
```

If both these skills and the official `twg-jira` or `twg-confluence` skills
trigger on the same request, quarantine the official one with `twg skills`.

## Testing

- `tests/validate-commands.sh`: read-only check that twg accepts every command and
  flag the skills use. See `tests/README.md`.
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
