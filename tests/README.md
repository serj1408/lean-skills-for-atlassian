# Tests

`validate-commands.sh` checks that every twg command and flag the skills
recommend is accepted by your installed twg and returns the shape the skills'
jq snippets expect. It only reads: queries, gets, metadata lookups, and help.

Run it on a machine where twg is installed and signed in:

```bash
tests/validate-commands.sh
```

Options:

- `--site SITE` to target a site other than your default.
- `--with-transitions` to also run transition discovery on one of your issues.
  The official skill documents this call as read-only.
- `--with-rovo` to also run `twg rovo search`, which may use Rovo credits.
- `--keep` to keep the raw outputs for inspection. They contain data from your
  account, so do not commit them.

Each line is PASS, FAIL (twg rejected the call, or the output shape differs
from what the skill expects), WARN (twg accepted it but warned, for example a
`--select` path that matched nothing), or SKIP. The exit code is non-zero when
anything fails.

For behaviour checks (does an agent following the skills use these commands
and stay within the limits), see `../evals/README.md`.

The "Recipes" section runs each recipe's twg command and then the recipe's own
`jq` filter, read from the SKILL.md files, on your real output. A FAIL there
means the skill text and twg's actual output shape disagree.
