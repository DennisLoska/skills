# Scheduled Tasks

Weekly unattended maintenance prompts for T3 Code `schedule_task`.

## Jobs

| Job | Template | Mode | Primary output |
| --- | --- | --- | --- |
| Security Vulnerability Inspector | `jobs/security-inspector.md` | `pr-capable` | Small merged fix PR (Gemini 4 Neon + fresh Neon review) or `priority:critical`/`priority:high` GitHub issue |
| Codestyle Inspector | `jobs/codestyle-inspector.md` | `pr-capable` | Small merged high-importance convergence PR or migration issue |
| Garbage Collector | `jobs/garbage-collector.md` | `pr-capable` | Small merged high-impact cleanup PR, plus closed dead PRs and deleted merged branches |
| Project Board Inspector | `jobs/project-board-inspector.md` | `issues-only` | Reconciled GitHub issues compared against default (`main`) branch (comments, labels, closes including deprecated/irrelevant) and one triage issue |

Every rendered prompt is `preamble.md` followed by the job body. The preamble holds the shared contract:

- runs on **Gemini 4 Neon** (`antigravity/gemini-4-neon`);
- **standardized v6 `preflight:` YAML contract** executed before any discovery or edits;
- **no `oneshot` harness**: implementation is done directly on Gemini 4 Neon, and code review is delegated to a fresh **Gemini 4 Neon** (`antigravity/gemini-4-neon`) reviewer via `delegate_task`;
- **only critical and highly important findings** are fixed or ticketed (unimportant findings are ignored);
- **small PR scope**: at most 1 PR per run, capped at 5 files, brought into a mergeable state (green CI + passing Gemini 4 Neon review) and merged;
- GitHub issues in the project repo are always the project board and only tracker (Linear is retired; jobs never touch it);
- dedupe through the `sched:<job-id>` GitHub issue label and the `sched/<job-id>/...` branch prefix;
- the `outcome:` line.

## Preflight contract (v6)

Every job starts with Ground Rule 1 (**Preflight**) and emits a machine-readable `preflight:` YAML block in its final report before the summary and `outcome:` line:

- **Required vs optional CLI probing:** verifies required CLIs (`git`, `gh`) via `command -v` (`tools_required`: `present|missing`) and probes each job's front matter `optional_tools` (`tools_optional`: `present|missing`, including workspace-local binaries such as `node_modules/.bin`). Missing optional tools never block a run; the job falls back to native project tooling and manual review.
- **GitHub access (required):** verifies `gh auth status` and `gh repo view <repo> --json nameWithOwner,defaultBranchRef,visibility`.
- **Repository & branch state (required):** runs `git fetch --all --prune`, detects the default branch on the remote tracking `<repo>` (handling forks), and records the tracking remote tip SHA.
  - `pr-capable` jobs require a clean checkout before branching.
  - `issues-only` jobs record `clean` or `dirty` and inspect `<remote>/<default-branch>` directly when dirty.
- **Toolchain & dependencies:**
  - `pr-capable` jobs verify pinned toolchain files (`.mise.toml`, `.tool-versions`, `.nvmrc`, `package.json`, `rust-toolchain.toml`, `pyproject.toml`), required runtimes, and installed dependencies (plus any optional `toolchain` note from column 3 of `projects.tsv`).
  - `issues-only` jobs ignore column 3 and record `toolchain: n/a`.
- **Configured provider reachable:** calls `orchestrator_capabilities` once to check `antigravity/gemini-4-neon` (`thought_level: "high"`). Required for `pr-capable` jobs (for mandatory fresh review); non-blocking for `issues-only` jobs.
- **Outstanding work reconciliation:** lists open `head:sched/<job-id>` PRs and open `sched:<job-id>` issues before starting work so existing items are updated instead of duplicated.
- **Fast-fail & blocker tokens:** if any required check fails, the run stops immediately, emits `preflight:` with `status: blocked` (recording `not-checked` for any check skipped after fast-failing), and ends with `outcome: blocked <blocker-token>`:
  - All jobs (`issues-only` and `pr-capable`): `missing-cli-<tool>`, `gh-auth-failed`, `gh-repo-inaccessible`, `git-remote-unreachable`.
  - Additional `pr-capable` blocker tokens: `dirty-working-tree`, `toolchain-mismatch`, `missing-dependencies`, `review-model-unreachable`.

## Job front matter

Each file in `jobs/*.md` defines YAML front matter consumed by `render.sh`:

- `id`: job identifier (matches filename stem; `render.sh` validates that front matter `id` matches the `<job-id>` argument).
- `title`: human-readable job title.
- `version`: template version (`6`).
- `mode`: `pr-capable` or `issues-only` (controls checkout, toolchain, provider reachability, and fast-fail blocker tokens).
- `optional_tools`: comma-separated list of optional CLI tools probed during preflight.

## Placeholders and registry

| Placeholder | Source |
| --- | --- |
| `{{PROJECT}}` | `projects.tsv` column 1 |
| `{{REPO}}` | `projects.tsv` column 2 (`owner/name`) |
| optional `toolchain` hint | `projects.tsv` column 3 (appended literally to `TOOLCHAIN_RULE` for `pr-capable` jobs; ignored for `issues-only`) |
| `{{JOB_ID}}`, `{{JOB_TITLE}}`, `{{TEMPLATE_VERSION}}` | job front matter |
| `{{OPTIONAL_TOOLS}}`, `{{TOOLS_OPTIONAL_YAML}}` | derived from job front matter `optional_tools` |
| `{{TOOLS_REQUIRED_RULE}}`, `{{TOOLS_REQUIRED_YAML}}`, `{{CHECKOUT_RULE}}`, `{{TOOLCHAIN_REQUIREMENT}}`, `{{TOOLCHAIN_RULE}}`, `{{TOOLCHAIN_YAML}}`, `{{PROVIDER_REQUIREMENT}}`, `{{PROVIDER_RULE}}`, `{{BLOCKER_TOKENS}}` | derived by `render.sh` from job `mode` (and optional `projects.tsv` column 3) |

`projects.tsv` is gitignored because this repo is public. Copy `projects.example.tsv` and fill in your projects. The file is tab-separated (`<project>\t<owner/repo>[\t<toolchain>]`).

## Render and schedule

```sh
scheduled-tasks/render.sh security-inspector acme scheduled-tasks/projects.example.tsv
```

When using your local `scheduled-tasks/projects.tsv`, omit the third argument:

```sh
scheduled-tasks/render.sh security-inspector <project>
```

Pass the output as the `prompt` to T3 Code `schedule_task`, with these settings:

- the project's `projectId` (create the scheduled task from an `antigravity/gemini-4-neon` session so T3 Code binds it to Gemini 4 Neon);
- the target machine's `environmentId`;
- `schedule: {type: "fixed_time", timeOfDay: "HH:MM", weekdays: [5]}`;
- `bindToCurrentThread: false`, so each run gets its own thread.

When you change a template, bump `version` in its front matter, re-render, and update the existing task by `scheduledTaskId` (or delete and recreate it from an `antigravity/gemini-4-neon` thread when changing the task's execution model). Do not leave duplicate tasks.

## Default weekly slots (Fridays)

Slots are staggered so runs do not compete for the same quota pools. The board inspector runs last, so it sees the tickets and PRs from the Friday runs.

| Job | project-a | project-b | project-c |
| --- | --- | --- | --- |
| security-inspector | 01:00 | 01:20 | 01:40 |
| codestyle-inspector | 02:30 | 02:50 | 03:10 |
| garbage-collector | 04:00 | 04:20 | 04:40 |
| project-board-inspector | 06:00 | 06:20 | 06:40 |
