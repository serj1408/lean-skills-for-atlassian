# Jira changes

Follow the official `twg-jira` skill for field and transition semantics. This
file adds the token and safety rules for a single change.

Simple creates, updates, transitions and comments run straight from `SKILL.md`.
The steps below are for everything else.

## Steps

1. **Current state.** For an existing issue, `get` only the fields you will
   change, plus status.
2. **Metadata.** A create with only project, type, summary and description
   skips this step: create it directly. For a create that sets any other field,
   run `twg jira workitem field create-metadata --space <PROJECT> --type <TYPE>`.
   Before an update, run `twg jira workitem field update-metadata --id <KEY>`
   (add `--include-system-fields` to change built-in fields such as Priority).
   Use the returned `customfield_*` IDs. Skip this step only for a comment.
3. **Transitions.** To change status, run
   `twg jira workitem transition --id <KEY> -o json` without `--transition-id`.
   This lists the allowed transitions and their required fields and changes
   nothing. Do not set status as a plain field.
4. **The change.** One command for one change. Keep field edits, transitions,
   links, and comments as separate commands so each result can be checked.
5. **Check.** `get` the changed fields only, then report the key and URL.

Add `--output json --output-summary auto --agent-fields @compact` to every
command so a write returns its key and outcome, not the whole issue.

## Values in commands

Pass each user-supplied value as its own argument and single-quote it. In a JQL
string, escape backslashes and double quotes inside the quoted value. Use
`--fields-json` or a file for multi-line or structured values; never give the
same field through both `--field` and `--fields-json`.

## No duplicate creates

A create runs once. The one exception: Jira rejects it with a validation error
that names a field or issue type, so nothing was created. Then run
`create-metadata`, fix the input and create once more, asking the user for any
required value you do not have.

Otherwise, if it returns no issue key, or the result is unclear, do not run it
again. Check for it with a single query:

```sh
twg jira workitem query --jql 'project = <PROJECT> AND creator = currentUser() AND created >= -15m AND summary ~ "\"<exact summary>\"" ORDER BY created DESC' --limit 3 --output json --output-summary auto --agent-fields @rows
```

Exactly one issue with the same summary means the create worked: continue with
that key. None, or more than one, means you report the create as unconfirmed
and let the user decide. Treat any other unclear write the same way: check once,
then report, never repeat.

Stop on an auth or permission error. These flags follow the public skills for
TWG 1.4.x. If the CLI refuses a flag, fall back to the one help lookup that
SKILL.md allows.
