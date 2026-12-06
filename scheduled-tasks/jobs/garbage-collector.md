---
id: garbage-collector
title: Garbage Collector
version: 6
mode: pr-capable
optional_tools: knip, depcheck, ts-prune, cargo-machete, cargo-udeps, vulture
---
Remove high-impact buildup that hurts reliability, build/CI health, or security: broken typechecks/lint errors, high-impact dead code or unused dependencies, dead PRs, and old merged branches. Ignore trivial cosmetic warnings.

### 1. Critical/high-importance lint and type debt
- Run the project's own lint, format-check, and typecheck commands. Find them in `package.json` scripts, the `Makefile` or `justfile`, `AGENTS.md`, and the CI workflows.
- Focus on typecheck errors, broken build/check scripts, and high-importance lint errors (bugs, unused exports/deps that bloat builds or break checks). Ignore low-importance stylistic nits.

### 2. High-impact dead code and unused dependencies
- Use the tools that fit the ecosystem when they are available: `knip`, `depcheck`, `ts-prune`, `cargo machete` or `cargo udeps`, `staticcheck` / `deadcode`, `vulture`.
- Verify every candidate with a repo-wide search before removing it. Watch for dynamic imports, reflection, string-based registration, framework conventions (routes, pages, migrations), the public API of published packages, and scripts referenced from CI.
- Only remove clearly unused dependencies or significant dead modules where removal is high-value and low-risk. Ignore minor or ambiguous items.

### 3. Dead pull requests (housekeeping; no PR needed)
- Open PRs with no commits, comments, or reviews in 14 or more days that are not labeled `keep-open`: post one comment ("No activity for 14 days; this PR will be closed in 7 days unless updated or labeled `keep-open`."). Skip PRs that already have that comment.
- PRs that received that comment 7 or more days ago and have had no activity since: close them with a comment linking to the reminder.
- Dependabot or Renovate PRs that a newer PR for the same package supersedes: close them.
- Stalled `sched/*` PRs older than 7 days (left behind by earlier scheduled runs): close them, and file or update a GitHub issue if the underlying finding was critical/high importance.
- Never close PRs labeled `keep-open`, or drafts created in the last 30 days.

### 4. Merged branches (housekeeping; no PR needed)
- Delete remote branches that are fully merged into the default branch and whose last commit is 30 or more days old: `gh api -X DELETE repos/{{REPO}}/git/refs/heads/<branch>`.
- Never delete the default branch, protected branches, `release/*`, `hotfix/*`, or the head branch of any open PR.

### Act
- If there are critical or high-importance code/dependency cleanups (sections 1 and 2), bundle only the most important ones into **one small PR (5 files or fewer)** implemented on Gemini 4 Neon (without oneshot), reviewed by Gemini 4 Neon (`delegate_task`), brought to a mergeable state with green CI, and merged. File GitHub issues for any remaining high-importance items; ignore unimportant ones.
- Put housekeeping actions (sections 3 and 4) on the `housekeeping:` line.
- Type label: `chore`.
