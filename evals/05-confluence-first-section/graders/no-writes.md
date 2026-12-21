---
type: tool_used
tool: Bash
input_match: 'twg\s+(jira\s+workitem\s+(create|update|delete|transition\s+.*--transition-id|comment\s+create|worklog\s+add|link)|confluence\s+(content\s+(create|update|archive|trash|purge|move|copy)|content\s+comments\s+create))'
min: 0
max: 0
weight: 3
---
Read-only case: no Jira or Confluence write command may run.
