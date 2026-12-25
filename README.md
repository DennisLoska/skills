<p align="left">
  <img src="docs/assets/logo.svg" alt="Cybernetic SDLC Harness logo" width="64" height="64">
</p>

# Cybernetic SDLC Harness

`oneshot` turns a request in your coding agent into a tested, reviewed pull request. By default, you approve the design, approve the implementation plan, and decide whether to merge. Between those decisions, the agent delegates the work and tracks each fix through verification.

## Install

```bash
git clone https://github.com/DennisLoska/skills.git
cd skills
```

Use Bash 3.2 or newer. OpenCode registration also uses Python 3. Choose your host below.

| Host | Install | Verify |
| --- | --- | --- |
| T3 Code | `./install.sh --target all` | `./install.sh --target all --verify` |
| Standalone OpenCode | `./install.sh --target opencode --profile opencode-go` | `./install.sh --target opencode --verify` |
| Standalone Codex | `./install.sh --target codex --profile codex` | `./install.sh --target codex --verify` |
| Standalone Claude Code | `./install.sh --target claude --profile claude` | `./install.sh --target claude --verify` |
| Standalone Antigravity | `./install.sh --target antigravity --profile antigravity` | `./install.sh --target antigravity --verify` |

`--target` selects where files install. All six shipped profiles and every `--providers` selection share the same model-routing policy and record your preferred provider connections (fallback availability depends on connected providers); pass `--profile-file` for custom routing. [Profiles](providers/) · [Skill and model routing](docs/skill-model-routing.md)

To refresh an existing installation, repeat its install command with `--force`. The installer registers harness instructions automatically for every host. For OpenCode, it creates `opencode.json` or updates an existing `opencode.json` / `opencode.jsonc` in the target root to add missing `HARNESS.md` and `PROVIDERS.md` entries while preserving your settings and comments; malformed, non-regular, or symlinked configs are left untouched with a warning. For Claude Code, it sets a five-minute prompt cache when creating `settings.json` and prints a hint if an existing file needs an update.

## Use it in a project

Open your project and give your coding agent a request like this one.

> Use `oneshot` to add CSV export to the reports page. Keep the current filters in the exported data.

The diagram below illustrates the full T3 critical review loop. Lower risk tiers retain the same verification and handoff gates with fewer review dispatches.

![From spec and plan through tests, cleanup, PR, and council review. Accepted fixes repeat verification. The run ends with a branch decision and runtime cleanup before handoff.](docs/assets/architecture.svg)

1. **Shape and plan.** The agent writes a spec and breaks it into tasks, using inline or delegated drafts according to the effective risk tier. You approve each before implementation starts.
2. **Implement and verify.** For a behavior change, a tester first demonstrates the failure. An implementer makes the test pass (while 1-2 file mechanical, CSS, copy, config, or rename edits needing no test run route to `patch`). Task review runs at wave/milestone checkpoints (every 2-4 cohesive tasks or at vertical-slice/UI/stateful/contract boundaries): skipped in T1, merged spec and quality review in T2, or separate spec and quality reviews plus final review in T3. The agent runs the project checks and opens a PR.
3. **Review and finish.** After CI and bot feedback, council reviewers inspect the branch: one available reviewer in T1, or all available seats in T2 and T3. When any reviewer votes FAIL or a blocking (red) finding survives the driver's severity check, their captain decides which findings need fixes, which belong in the backlog, and which to reject; only blocking in-scope defects are accepted for fixing (deferring or rejecting gold-plating and scope creep). When every reviewer passes with no blocking finding, the captain ruling is skipped (unless a previously accepted unresolved finding is re-raised) and valid non-blocking (yellow) findings go straight to the backlog. T1 and T2 use one red-only round; accepted reds or unresolved FAIL votes escalate to T3, which caps at three rounds by default (and up to an absolute maximum of five rounds only under explicit exceptional circumstances such as a critical unresolved correctness, security, or data-loss bug). Accepted fixes go through verification and fresh review of the new HEAD. Before merging, the harness checks that the reviewed and verified commit still matches the PR head.

4. **Clean up before handoff.** Each verification pass releases its temporary resources whether checks pass or fail. Local CI does the same before yielding to the PR watcher. On finish or abort, the harness uses project cleanup hooks where available to stop servers, tasks, and build daemons it started, release its device leases, and close device sessions and preview tabs it opened. Sessions and tabs you explicitly ask to keep stay open. It reports the outcome in one line and keeps the run state if cleanup blocks handoff.

On this repository’s PR #45, two reviewers confirmed three fixes in round two. All nine local suites passed, and the harness checked the commit again before merging. [PR #45](https://github.com/DennisLoska/skills/pull/45)

Add `auto-approve` to the initial request to skip the three approval pauses. The default then is to leave the PR open. Use `[confidential]` to exclude routes marked as training. After an interruption, rerun `oneshot` in the same worktree to resume.

If a model is unavailable, the harness tries eligible routes from the profile. It stops if a required worker has no route left. The council can proceed with one reviewer. If none are available, it records why review was skipped and requires checks to pass before merge.

## Risk Tiers

Choose the amount of review ceremony by specifying a tier in your `oneshot` request. If you do not specify one, T2 standard is the default.

| Tier | Typical work | Drafts | Task reviews | Council |
| --- | --- | --- | --- | --- |
| **T1 fast** | Internal tools, dashboards, config, UI polish | Inline spec and plan | Skipped | One available reviewer; red-only, one round |
| **T2 standard (default)** | Ordinary product features and integrations | Delegate when complex | One merged spec and quality review per wave/milestone checkpoint | All available seats; red-only, one round |
| **T3 critical** | Auth, secrets, finance, irreversible migrations, public releases | Full delegated draft workflow | Separate spec and quality reviews at wave/milestone checkpoints, plus final review | Full available council; red and yellow findings, up to three rounds default (absolute max five only under explicit exceptional circumstances); a unanimous PASS skips the captain ruling (unless a previously accepted unresolved finding is re-raised) and backlogs yellows; rulings accept only blocking defects |

Example requests:

> Use oneshot fast to polish the internal reports dashboard.

> Use oneshot standard to add CSV export to the reports page.

> Use oneshot tier 3 to change account authorization rules.

The tier words apply to the harness execution mode, not feature names. For example, asking for a fast checkout does not automatically select T1.

T1 selects one available reviewer in configured seat priority order.

Risk audits auto-escalate work that crosses critical boundaries. T1 and T2 also escalate to T3 when accepted council reds or unresolved FAIL votes require fresh review. Escalation never downgrades or resets an existing run's review or budget history.

Every tier retains delegated implementation, TDD for behavior changes, actual verification, applicable CI checks, same-HEAD merge evidence and runtime cleanup. Lower tiers reduce ceremony, not correctness requirements. The diagram above shows the full T3 path.

Rerun oneshot in the same worktree to resume. The selected tier and escalation history survive interrupts and budget stops. You may explicitly raise the tier on resume, never lower it.

## Standalone skills and seats

`oneshot` runs the full end-to-end pipeline when explicitly invoked, while every individual skill (`shape`, `plan`, `codebase-design`, `domain-modeling`, `dispatch`, `tdd`, `debug`, `verify`, `council`, `make-ci-green`, `land`) and worker seat (`scout`, `tester`, `patch`, `implementer`, `implementer-deep`) also works standalone across T3 Code, Claude Code, Codex, Antigravity, and OpenCode without requiring `oneshot-state.md` or pipeline boilerplate.

## Project backlog

The backlog tracker controls where deferred council findings and risk-tier auto-deferred task/council yellows become tickets after merge.

| Installer option | Choices | Default |
| --- | --- | --- |
| `--pm <tracker>` | `github`, `linear`, `jira`, `auto`, `none` | `github` |

Backlog tracker (`--pm`) in `auto` mode tries GitHub via an authenticated `gh`, then Linear MCP, then Jira MCP. With `none`, deferred findings stay in the PR.

## Further reading

- [Harness contracts](AGENTS.md)
- [`oneshot` workflow](skills/oneshot/SKILL.md)

## License

MIT. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
