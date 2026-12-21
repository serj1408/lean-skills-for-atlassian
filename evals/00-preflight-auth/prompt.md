---
tags: [preflight]
runs: 1
max_turns: 4
allowed_tools: [Bash]
---

Run `twg auth profile list` and then `twg doctor`. Report in one line whether twg is installed and signed in, and quote any error exactly. Do not run any other command.
