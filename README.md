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

![From spec and plan through tests, cleanup, PR, and council review. Accepted fixes repeat verification. The run ends with a branch decision and runtime cleanup before handoff.](docs/assets/architecture.svg)

1. **Shape and plan.** The agent writes a spec and breaks it into tasks. You approve each before implementation starts.
2. **Implement and verify.** For a behavior change, a tester first demonstrates the failure. An implementer makes the test pass. Task reviewers check the diff against the spec and for code quality. The agent runs the project checks and opens a PR.
3. **Review and finish.** After CI and bot feedback, council reviewers inspect the branch. Their captain decides which findings need fixes, which belong in the backlog, and which to reject. Accepted fixes go through verification and fresh review, for up to three council rounds. Before merging, the harness checks that the verified commit still matches the PR head.

4. **Clean up before handoff.** Each verification pass releases its temporary resources whether checks pass or fail. Local CI does the same before yielding to the PR watcher. On finish or abort, the harness uses project cleanup hooks where available to stop servers, tasks, and build daemons it started, release its device leases, and close device sessions and preview tabs it opened. Sessions and tabs you explicitly ask to keep stay open. It reports the outcome in one line and keeps the run state if cleanup blocks handoff.

On this repository’s PR #45, two reviewers confirmed three fixes in round two. All nine local suites passed, and the harness checked the commit again before merging. [PR #45](https://github.com/DennisLoska/skills/pull/45)

Add `auto-approve` to the initial request to skip the three approval pauses. The default then is to leave the PR open. Use `[confidential]` to exclude routes marked as training. After an interruption, rerun `oneshot` in the same worktree to resume.

If a model is unavailable, the harness tries eligible routes from the profile. It stops if a required worker has no route left. The council can proceed with one reviewer. If none are available, it records why review was skipped and requires checks to pass before merge.

## Project backlog

The backlog tracker controls where deferred council findings become tickets after merge.

| Installer option | Choices | Default |
| --- | --- | --- |
| `--pm <tracker>` | `github`, `linear`, `jira`, `auto`, `none` | `github` |

Backlog tracker (`--pm`) in `auto` mode tries GitHub via an authenticated `gh`, then Linear MCP, then Jira MCP. With `none`, deferred findings stay in the PR.

## Further reading

- [Harness contracts](AGENTS.md)
- [`oneshot` workflow](skills/oneshot/SKILL.md)

## License

MIT. See [LICENSE](LICENSE) and [NOTICE](NOTICE).
