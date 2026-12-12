@AGENTS.md

## Claude Code lane
- Execute routed tasks with the superpowers:subagent-driven-development skill.
- Never invoke writing-plans or brainstorming for a feature that has a specs/ folder.
- Do not finish, merge, or open a PR until the human confirms converge is clean.

## Claude GitHub Action (claude[bot]; only when GITHUB_ACTIONS=true)
- The owner starts a run by mentioning @claude. That request is the go-ahead the lane rules ask for.
- Commit only for tasks routed to the claude lane. For anything else, answer in a comment.
- The workflow sets GIT_AUTHOR_NAME/GIT_AUTHOR_EMAIL to the agent identity. The Action's git commit
  takes only -m, so put the trailers in a last -m:
  git commit -m "T00x: <summary>" -m "Agent: claude-code/<model>
  Lane: claude
  Task: <feature>/T00x"
- Exception to AGENTS.md "Never push": push only the branch the Action gave you. For a new branch,
  open its PR yourself with `gh pr create --base main --fill`, so claude[bot] is its author and the
  human can approve it. Never push to main, merge, approve, or open a PR from a spike/* branch.
