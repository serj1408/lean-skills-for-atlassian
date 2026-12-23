# Token benchmark: Atlassian MCP vs twg + this plugin

Runs the same read-only Jira and Confluence prompts through headless Claude Code
(`claude -p`) in separate setups and compares token use per run.

| Arm | What Claude Code has |
|---|---|
| `floor` | No MCP servers, no plugin. Baseline for `official` and `skill` on the `idle` task. |
| `mcp` | Your Atlassian MCP server only. Skills, Bash and your other MCP servers are off. |
| `mcp-tuned` | Same as `mcp`, plus the short instructions in `mcp-tuned.md`. Opt-in, needs `--site`. |
| `official` | twg and Atlassian's official twg skills only. MCP is off. |
| `skill` | twg and this plugin only. MCP is off. |

Prompts are in `tasks.tsv`. `idle` ("Reply OK") measures what each setup costs
before any work: tool schemas, server instructions and skill descriptions.

## Before you run it

1. twg signed in, with the official twg skills installed: `scripts/setup-twg-mac.sh`
   (or `twg skills install --yes`). This plugin is loaded from the repo checkout.
2. Atlassian MCP v2 added to Claude Code itself and signed in. The claude.ai
   Atlassian connector may not load in headless `claude -p` runs, so add the
   server directly:
   ```bash
   claude mcp add --scope user --transport http atlassian https://mcp.atlassian.com/v2/mcp
   claude mcp login atlassian
   ```
   v1 (`/v1/mcp`) is being replaced; v2 is a separate OAuth resource, so sign in
   again even if v1 was signed in. See Atlassian's
   [upgrade guide](https://support.atlassian.com/atlassian-ai-gateway/docs/how-to-upgrade-from-atlassian-mcp-v1-to-atlassian-mcp-v2/).
3. `jq`.
4. Data the prompts can find: a few Jira issues assigned to you (one with
   comments) and a few Confluence pages you edited. With nothing assigned,
   both arms spend their turns searching and the numbers mostly measure that.

## Run

```bash
bench/run.sh
```

Defaults: 3 runs per task and arm, all tasks, your default model, 15 turns max.
That is 57 runs. The `idle` runs are cheap, the others make real Atlassian calls.
Options:

```bash
bench/run.sh --runs 5 --model sonnet
bench/run.sh --tasks "idle jira-mine" --arms "mcp official skill"
bench/run.sh --mcp-name atlassian   # if auto-detect picks the wrong server
```

### One project

`--project KAN` also limits `jira-mine`, `jira-latest` and `jira-transitions`
to that project, in every arm.

### Tuned MCP

Shows how much of the gap to `mcp` a few lines of instructions close, without
this plugin:

```bash
bench/run.sh --arms "mcp mcp-tuned skill" --site your-site.atlassian.net --project KAN
```

`mcp-tuned.md` is added to the system prompt, with your site and project filled
in. In normal use the same text would go in `CLAUDE.md` or `AGENTS.md`. Both MCP
arms load your user settings, so keep Atlassian instructions out of
`~/.claude/CLAUDE.md` during a run, or the plain `mcp` arm gets them too.

### Filtered lists

`jira-filter` needs `--project`; `jira-epic` needs `--epic KEY`.

### Lookup by key

```bash
bench/run.sh --keys "KAN-1 KAN-2 KAN-3"
```

`jira-get` shows the first key; `jira-get-many` lists all of them. Without
`--keys` both tasks are skipped.

### Write tasks (opt-in)

```bash
bench/run.sh --with-writes --project KAN --space TEST --reads-off
```

Adds two tasks from `tasks-write.tsv`, run in each arm:

- `jira-create`: create a Task and leave it. Issues still there at the end are
  listed for you to delete.
- `jira-update`, `jira-transition`: add a label and a comment, and move that same
  Task to In Progress.
- `jira-delete`: delete the Task that `jira-create` made for the same arm and
  run. Run both in one call: `--tasks "jira-create jira-update jira-transition jira-delete"`.
- `jira-crud`: create a Task, rename it, comment, transition it, delete it.
- `conf-crud`: create a page, append a paragraph, add a comment, trash it.

Each run works on its own item, titled `bench<timestamp><arm><run>`, and is told
to touch nothing else. Use a test project and space. Write tasks get 25 turns.
At the end the script lists any items a run left behind (for example when
delete is not permitted), so you can remove them by hand. Drop `--reads-off` to
run the read tasks too, and pass only `--project` or only `--space` to run one
product.

Each run prints its tokens. The end prints `summary.md`. Everything is saved in
`bench/results/<timestamp>/` (git-ignored, since it holds your Jira and
Confluence data):

- `summary.md`: medians per task and arm, and totals.
- `answers.md`: each run's final answer. Check that both arms actually answered
  the question; fewer tokens for a wrong answer is not a win.
- `*.jsonl`: full transcripts. `runs.ndjson`: one line of numbers per run.

## Reading the numbers

- **input tokens**: everything the model read, summed over every model call in
  the run (uncached + cache write + cache read). This is the main number.
- **peak context**: the largest single model call. Shows how full the context
  window got.
- **tool result chars**: how much Jira or Confluence data entered the context.
- **cost $**: depends on cache state (the first run of a setup pays for cache
  writes), so compare tokens first.
- **denials**: tool calls the run's permission list refused. A non-zero value in
  the `skill` arm means a command the skill uses is missing from the allow list
  in `run.sh`, which inflates that arm.
- A `WARN` during a run means the arm was not set up as intended (MCP server not
  connected, or the lean skill not loaded). Discard those runs.

## Limits

- Both arms are told not to change anything, but the `mcp` arm can call any tool
  of the server and the `skill` arm can run any `twg` command.
- Other MCP servers are blocked in the `mcp` arm by tool name; they still start,
  and their server instructions may still be in context. If your other servers
  are large, remove them for the run or note the `idle` difference.
- `official`, `skill` and `floor` skip your user settings, so your other skills,
  plugins and hooks are not loaded. `mcp` keeps them (your MCP server is defined
  there), with all skills disabled, including Claude Code's built-in ones, which
  the other setups carry. Compare `official` and `skill` with `floor` to see
  what each plugin adds.
- "Most recent" issues and pages can change between runs if you keep working.
