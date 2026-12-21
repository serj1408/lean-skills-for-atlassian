# Token benchmark: Atlassian MCP vs twg + this plugin

Runs the same read-only Jira and Confluence prompts through headless Claude Code
(`claude -p`) in separate setups and compares token use per run.

| Arm | What Claude Code has |
|---|---|
| `floor` | Built-in tools only. No MCP servers, no skills. Baseline for the `idle` task. |
| `mcp` | Your Atlassian MCP server only. Skills, Bash and your other MCP servers are off. |
| `skill` | twg, this plugin and any other installed skills (the official twg skills included). MCP is off. |

Prompts are in `tasks.tsv`. `idle` ("Reply OK") measures what each setup costs
before any work: tool schemas, server instructions and skill descriptions.

## Before you run it

1. twg signed in, with this plugin installed: `scripts/setup-twg-mac.sh --with-lean`.
2. An Atlassian MCP server in Claude Code, signed in. Either the claude.ai
   Atlassian connector or:
   ```bash
   claude mcp add --scope user --transport http atlassian https://mcp.atlassian.com/v1/mcp
   ```
   Then open `claude`, run `/mcp` and authenticate it once.
3. `jq`.

## Run

```bash
bench/run.sh
```

Defaults: 3 runs per task and arm, all tasks, your default model, 15 turns max.
That is 39 runs. The `idle` runs are cheap, the others make real Atlassian calls.
Options:

```bash
bench/run.sh --runs 5 --model sonnet
bench/run.sh --tasks "idle jira-mine" --arms "mcp skill"
bench/run.sh --mcp-name "claude.ai Atlassian"   # if auto-detect picks the wrong server
```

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
- The `skill` arm also carries your other installed skills and plugins. The
  `idle` row shows how much that adds.
- "Most recent" issues and pages can change between runs if you keep working.
