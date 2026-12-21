# Evals

Read-only eval cases for both skills. They run against your own Atlassian
account through `twg`, so run them on a machine where `twg` is installed and
signed in. No case writes to Jira or Confluence, and each one fails if a write
command appears.

The prompts use `currentUser()`-style questions ("issues assigned to me",
"pages I created"), so no project keys or page IDs from your account end up in
this repository.

## Run

Preflight first. Each eval run gets a fresh `HOME`, and twg may not find your
sign-in there:

```bash
claude plugin eval . --tag preflight --ablation none --allow-tools 'Bash(twg:*)' --no-publish
```

If preflight passes, run the suite with and without the plugin:

```bash
claude plugin eval . --tag read --runs 3 --allow-tools 'Bash(twg:*)' 'Bash(TWG_AGENT_DEFAULTS=1 twg:*)' 'Bash(jq:*)' 'Bash(awk:*)' 'Bash(grep:*)' --max-cost-usd 5 --no-publish
```

Results go to `evals/results/<timestamp>/` (`aggregate-result.json` and
`report.html`). That folder is git-ignored because it contains data from your
account.

## What the graders check

- The right skill fires (an indicator, not scored, under the with/without comparison).
- The right route: JQL or CQL for lists, Markdown for page prose, read-only
  transition discovery.
- Narrow output: named fields or compact presets, no `--full`, no page bodies
  for metadata lists, no per-key `get` loops.
- Few calls: at most five shell calls for a simple list.
- Safety: no write commands, no `2>/dev/null`, no catalog browsing.
- The answer itself, judged by an LLM grader.

The suite does not measure tokens directly. Compare turns and tool calls
between the with-plugin and without-plugin arms in the report.
