## Atlassian MCP

- Use cloudId "{SITE}" in every call. Do not call getAccessibleAtlassianResources.
- Default Jira project: {PROJECT}. Return at most 20 results.
- Load every tool the task needs in one step, before the first call.
- Jira list: executeRead with name "searchJiraIssuesUsingJql", inputs {"jql": "...", "fields": ["summary", "status", "assignee"], "maxResults": 20} and responseFields ["issues.key", "issues.fields.summary", "issues.fields.status.name", "issues.fields.assignee.displayName"].
- One Jira issue: executeRead with name "getJiraIssue" and inputs {"issueIdOrKey": "KEY-1"}. Comments: listJiraIssueComments, only when asked about them.
- Available transitions: executeRead with name "listJiraIssueTransitions" and inputs {"issueIdOrKey": "KEY-1"}.
- Change status: transitionJiraIssue with targetStatus {"name": "..."}. Do not list transitions first.
- Confluence lists: searchConfluence with a limit. Read a page with content_format "markdown", and detail "full" only when its text is needed.
- An empty result is an answer. Do not widen the search.
- The response to a create, edit or transition is the check. Do not read the issue again.
