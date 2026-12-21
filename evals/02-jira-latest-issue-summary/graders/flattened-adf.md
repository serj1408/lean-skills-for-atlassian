---
type: tool_used
tool: Bash
input_match: 'jq[^\n]*(def\s+adf|select\(\.type\s*==\s*"text"\))'
min: 1
weight: 2
---
ADF was flattened with jq instead of read raw.
