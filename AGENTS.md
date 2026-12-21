# BudgetPuffin pull requests

For “open PR”, “create a pull request”, or updating a PR in this repository, use
[$budgetpuffin-open-pr](.agents/skills/budgetpuffin-open-pr/SKILL.md). Read that local
file directly if the skill catalog hasn't refreshed. It takes precedence here over
any global open-pr workflow.

# SimpleFIN testing

Use offline fixtures by default. For a developer-requested live test, read
[the live testing guide](docs/simplefin-testing.md) and run
`sh app/Tests/feed.sh --live status` first on the developer's Mac.
Reuse saved access with `sh app/Tests/feed.sh --live check`. Worktrees on
the same Mac login share this test connection. A rebuild, timeout or Keychain
prompt does not require another token.

Only if no connection exists and the developer wants to set one up, use
`--live connect` with hidden terminal input or private secret-file stdin.
Never put a token in chat, command arguments, environment variables or git.
The default `--live check` shows full institution and account names with
classifications. Use `--live names` for just the unclassified accounts and
`--live counts` for a summary without names when sharing output.
Keep real data out of fixtures, commits, CI, logs and PRs. Only forget or
revoke a connection on explicit request.
