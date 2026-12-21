---
type: regex
pattern: '"type"\s*:\s*"(paragraph|doc|text)"'
match: not_contains
target: last_message
weight: 1
---
No raw ADF in the reply.
