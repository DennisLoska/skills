---
id: project-board-inspector
title: Project Board Inspector
version: 6
mode: issues-only
optional_tools: jq
---
GitHub issues in `{{REPO}}` are always the project board for this project (never Linear or any other external tracker). Compare the current default (`main`) branch of `{{REPO}}` against all open GitHub issues so the issue board accurately reflects the real state of the codebase and active work. This job writes to GitHub issues only (comments, labels, closes, one triage issue). It never changes code, so it never opens a PR. If you spot critical or high-importance code work, file an issue; ignore unimportant items. There is no weekly status update or report post: the run summary in this thread is the report.

### 1. Gather reality from the default (`main`) branch and recent activity
- Inspect the latest remote default branch (`<remote>/<default-branch>`, e.g. `origin/main` or `upstream/main` after `git fetch --all --prune`): current codebase, docs, workflows, dependencies, and recent git history (`git log <remote>/<default-branch> -n 50 --oneline`).
- Merged PRs (last 7 days): `gh pr list --repo {{REPO}} --state merged --search "merged:>=<date-7d>" --json number,title,headRefName,body,mergedAt,url,closingIssuesReferences`.
- Open PRs, including drafts, their review state and `closingIssuesReferences`, plus CI status on the default branch.
- Releases and tags.
- Issue references in branch names (`<type>/<n>-<slug>`), PR titles and bodies (`Closes #<n>`, `Fixes #<n>`, `Refs #<n>`, `#<n>`), and commit messages.

### 2. Gather all open GitHub issues
- Open issues (with bodies): `gh issue list --repo {{REPO}} --state open --limit 200 --json number,title,body,labels,assignees,milestone,createdAt,updatedAt,url`.
- Issues closed in the last 7 days (`--state closed --search "closed:>=<date-7d>"`, include `stateReason`).
- Open milestones and their due dates (`gh api repos/{{REPO}}/milestones?state=open`).
- Read an issue's full comments (`gh issue view <n> --repo {{REPO}} --comments`) before changing or closing it.

### 3. Compare default (`main`) branch against open issues and reconcile
Every change or close needs concrete, verifiable evidence from the default (`main`) branch, git history, or PRs. Post a concise comment with that evidence (`path:line`, commit SHA, or PR link) on each issue you change or close.

- **Already implemented on the default (`main`) branch:** compare each open issue's goal and acceptance criteria against the current default branch codebase (not just the last 7 days of PRs). When the code on the default branch clearly fulfills the issue (whether from a recent PR, an older commit, or unlinked work), close it as completed (`gh issue close <n> --repo {{REPO}} --reason completed`) with a comment citing the evidence (`path:line`, commit SHA, or PR link).
- **Deprecated, superseded, or irrelevant issues:** you have full authority to close open issues that are deprecated, obsolete, superseded by a newer design/implementation on the default branch, target removed files/features/dependencies/workflows, or are otherwise no longer relevant to the current codebase. Verify directly against the default branch, then close with `gh issue close <n> --repo {{REPO}} --reason "not planned"` and a comment citing concrete evidence (`path:line`, commit SHA, or PR link) explaining why the issue is deprecated or irrelevant.
- **Ambiguous status:** only when evidence on the default branch is genuinely inconclusive or requires a human product/architecture decision, leave the issue open and post a comment noting what you found (and escalate critical/high-importance ambiguities to the triage issue).
- **Open PR implements an issue but does not link it:** comment on the issue with the PR link. Never edit a human's PR body.
- **Assigned issue or open PR with no commit, comment, or review activity for 14 or more days:** add the label `stale` and comment asking for status. Skip this if the issue already has that comment and nothing has changed since. Remove `stale` when activity resumed.
- **Merged PRs with no linked issue:** list them in the run summary. Do not create issues for them after the fact.
- **`sched:*` issues whose finding is fixed or obsolete** (the fix is merged or the evidence is gone on the default branch): close them with evidence (`--reason completed` if fixed, `--reason "not planned"` if obsolete).
- **Clear-cut duplicates** (same root cause, same scope): close the newer one with `gh issue close <n> --repo {{REPO}} --duplicate-of <older>` and a one-line comment.
- **Hygiene:** open issues that lack the repo's required labels (see `AGENTS.md` and any issue skill under `.agents/skills/`, typically a type and a priority label) get the label `needs-triage` and one comment listing what is missing. Do not edit a human-written title or body.
- **Milestones at risk** (due date within 7 days and less than 70% of their issues closed): flag them in the triage issue.
- Never change assignees, never delete issues, and never edit an issue body that a human wrote.

### 4. Report
- Critical or high-importance gaps that need a human decision (scope conflicts, priority clashes, milestones at risk, orphaned work, ambiguous deprecated issues) go into one triage issue labelled `sched:project-board-inspector` and `triage`. Create a new one only when no open triage issue exists; otherwise, update the existing one (edit the body you wrote, or add a comment). Close it when every gap in it is resolved. Ignore trivial or low-importance gaps.
- Put issue changes (comments, labels, closes) on the `housekeeping:` line.
- If you made no changes and there is no triage issue, use `outcome: clean` and list what you checked.
- Type label: `triage`.
