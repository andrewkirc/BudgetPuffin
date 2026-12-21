---
name: budgetpuffin-open-pr
description: Open or update a BudgetPuffin pull request, including “open PR” and “create PR” requests in this repo. Check whether the change ships, synchronize app versions and the in-app changelog, verify builds, and summarize changes for users.
---

# Open a BudgetPuffin PR

Work from the repository root. Check the branch, working tree, existing PR for this head,
and the full intended diff (including new files). Preserve unrelated work. Default to
`main` and a ready-for-review PR unless the user specifies otherwise.

## Decide what ships

- Fetch `git fetch origin main --tags`. Inspect both plists on `origin/main`, the branch,
  `git tag --sort=-version:refname --list 'v*'`, and GitHub releases. Check for pending
  releases or competing PRs using the same version. Compare numeric components.
- Ship app features, fixes and other changes to what people install. For docs, site,
  tests or tooling alone, leave both app versions and the bundled history unchanged.
  For a mixed PR describe only the app changes in the changelog.
- Honor an explicit release version if available. Otherwise use the higher of main's
  version and the latest published or tagged X.Y.Z as the baseline. Increment patch
  for fixes, minor for new features (including before 1.0), major for a planned breaking
  release. Reset lower components to zero.
- Reuse a suitable unpublished version already prepared on the branch, including on
  follow-up pushes. If main moved or the number was taken, reconcile with main first,
  preserve shipped notes, and move the pending changes to one available newer version.
  Never increment just because the skill ran again.

## Prepare and check

1. For an app release edit only `CFBundleShortVersionString` in both
   `app/Config/Info.plist` and `app/Config/Simulator.plist` to the same X.Y.Z.
   Leave `CFBundleVersion` to CI. Prepend or update one matching entry in
   `app/Resources/Changelog.json`. Write short, concrete changes in plain language.
   Keep older entries in descending order. Don't invent dates or include internal tasks.
2. Run `python3 app/scripts/check_release.py --base origin/main` for a release.
   Run `make test-app` and package into a fresh directory on Apple Silicon with Xcode.

   ```sh
   mkdir -p .build
   build=$(mktemp -d "$PWD/.build/pr.XXXXXXXX") && BUDGETPUFFIN_BUILD_DIR="$build" make package
   ```

   Exercise changed UI with isolated fixtures (`REVIEW=1` for local review builds).
   Run `make test-site` for site changes. For docs alone verify links and the diff.
   Fix failures and report any unverified steps. Check `git diff --check` and review
   the staged diff before committing only the requested work.
3. Recheck main and version availability before pushing. Push the topic branch and
   create or update its existing PR using the host's PR tools. Lead with what users
   can do, include the proposed version and release impact or why no bump applies,
   and list actual checks, limitations and manual test steps. Return the PR URL.

[Distribution](../../../docs/distribution.md) and the [workflow](../../../.github/workflows/budgetpuffin.yml)
describe the release path. PR checks build test packages. A qualifying push to main
can publish the plist version after checks if neither its tag nor release exists.
A pushed version tag also triggers distribution. Opening a PR ends with the PR open.
Merging, tagging and publishing require separate authorization.
