# Cybernetic SDLC Harness

`PROVIDERS.md` selects dispatch models/options; this file owns contracts.

## Context Hygiene and Subagent Routing

- Searches >1 file or 50+ lines use `scout` (read-only, compressed `path:line` tables), never inline loops.
- TDD red and CI use `tester` (uncommitted failing tests, never production code; suites/scripts/CI logs return compressed excerpts).
- Main orchestrates; never writes implementation inline. `dispatch` sends fresh agents per task (`tester` first for changed tests, then `implementer`/`implementer-deep`). Delegated children work directly; no subagents unless asked.
- `patch` handles 1-2 file edits needing no test run. Council/CI test-running fixers use `implementer`/`implementer-deep`.
- Runtime cleanup: follow `verify`'s Runtime & Process Cleanup contract at verification exit and every finish/stop (`oneshot`/`land`); release only run-owned resources, never unrelated services.

## Risk Tiers

- Canonical: `skills/oneshot/SKILL.md`. New runs default to `T2`; standalone skills honor active-run `risk_tier`; outside runs or in legacy state use `T3`. Persist tier; monotonic.
- `T1`: inline drafts, skip task review, one council seat. `T2`: complexity-based drafts, merged task review, available council seats. Both: red-only, max one council round; accepted council red or unresolved FAIL escalates to `T3` before fix/re-review. `T3`: full rigor.
- Auto-escalate critical surfaces; preserve findings and cumulative counters. Tiers never relax TDD, routing, effort, verification, same-HEAD merge or cleanup gates. Only `T3` nominal retains the narrow `no-tests` exception.

## Provider Profiles

- **Location:** `PROVIDERS.md` beside `HARNESS.md` in `<dest>`, bound via `install.sh --profile <name>`, `--profile-file <path>`, or `--providers <list>`. Skills read active `PROVIDERS.md` (source `providers/<profile>.md`).
- **Role vocabulary:** required primaries (8): seats `scout`, `tester`, `implementer`, `implementer-deep`, `patch`, `reviewer-a` (captain), `reviewer-b` (`agents/*.md`), plus ad-hoc `task-reviewer`. Optional `reviewer-c` (seat), `designer`, `planner` need primary iff mentioned. Captain ruling is ad-hoc; alternatives use `design`. Advisory (validated, optional, not rendered): `driver`, `compaction`.
- **Columns:** `role | rung | provider | model | effort | family | privacy`. `rung`: `primary`, `fallback`, `last-resort` (ladder order). `provider`: T3 Code instance id (standalone hosts dispatch only their own). `model`: catalog id (`^[A-Za-z0-9][A-Za-z0-9._/-]*$`). `effort`: provider `<option-id>=<value>` <= `high`, or `-` for a verified default <= `high` (council reviewer-a/b/c may use `xhigh`; `-` only in `effort` on dispatched rows, plus `provider`/`model`/`family` on advisory rows, never `rung`/`privacy`). `family`: lowercase (`^[a-z0-9][a-z0-9-]*$`; one across providers). `privacy`: `ok` or `trains` (privacy gate).
- **Optional sections** (default pool `<provider>/<model>`, no reserve):
  - `## Quota pools`: `pool | provider | models | window | soft-cap | reserve`. `pool` (`^[a-z0-9][a-z0-9-]*$`, unique) names bucket; `models` (`^[A-Za-z0-9*][A-Za-z0-9._/*-]*$`) globs `model` for `provider`; `window` (`^[1-9][0-9]*(h|d|w|mo)$`, e.g. `5h`) is fallback cooldown; `soft-cap` (`-` or positive integer) caps dispatches before reserving for `reserve` (`-` or comma-separated roles).
  - `## Backup ladder`: `order | roles | provider | model | effort | family | privacy`; unique positive `order`; `roles` `*` or comma-separated dispatched roles, other cells as dispatched rows.
  - `## Single-provider review`: `provider | model | effort | family | privacy` (cells as dispatched rows): council-only distinct models per provider, verified effort <= `xhigh`; no provider-count gate; never widen the profile review allowlist.
- **Validation (installer):** Outside fences, optional headings select tables, skip `## Project management`; other `## ` headings select roles. Invalid profiles fail before writes (exit 1): missing primary, duplicate primary council model, invalid role/pool/backup/single-provider rows (7/6/7/5 cells). Above-high effort reports `effort above high` except `xhigh` on reviewer-a/b/c, council-only backup (no wildcard or mixed roles), and single-provider rows; reject higher levels everywhere; verify `-` at runtime. Retired roles warn and are ignored. `--prune` keeps unmanaged `<dest>/state/`. `--profile`, `--profile-file`, `--providers` conflict (exit 2). Refresh reuses `# profile`, `# profile-file <abs path>`, `# providers <list>`, `# pm <value>`; missing profile-file exits 2 (`install.sh: profile file not found: <path>`); pre-profile installs keep `opencode-go`.
- **Project management:** `install.sh --pm <auto|github|linear|jira|none>` (default `github`, invalid exits 2; no flag/`# pm` prompts TTY once) writes `backlog_tracker: <value>` under trailing `## Project management` in installed `PROVIDERS.md`.

## Dispatch Adapter

Before each path: council seats/rulings <= `xhigh`; all else <= `high` (driver, native pins, advisory, inherited settings). Unsafe defaults need safe explicit options or unreachable rung.

Walk each role's rungs in ladder order (`primary -> fallback -> last-resort`; Routing Rules terminal boundary applies). Paths 1/3 seat `<contract-path>`: `antigravity`: literally `` `<skills-dir>/_harness/agents/<seat>.md` (`<skills-dir>` = grandparent of `oneshot/SKILL.md`, parent of `oneshot/` in `<skills>`; never the driver's path) ``; for other providers, driver-substituted `<harness-dir>/agents/<seat>.md` (`<harness-dir>` holds `HARNESS.md`). Paths 1/3 seat briefs start with `Role contract: read <contract-path>; follow its body; its permissions block is your policy and you enforce it yourself. Rung: <provider>/<model> (<effort>), privacy: <ok|trains>.` (`task-reviewer`, `designer`, `planner` and `design` carry `Rung:` only; missing `Rung:` = unknown privacy; captain ruling uses `reviewer-a`'s contract on the captain's rung). First matching path:

1. **T3 Code orchestration tools available.** Discover eager, deferred/tool-search, ACP and `<mcp_servers>` tools; lazy schemas: `<appDataDir>/brain/<conversation-id>/mcp/t3-code/{orchestrator_capabilities,delegate_task}.json` (read once; `call_mcp_tool`). While `delegate_task` is present, NEVER use Path 2/3 native tools. Call `orchestrator_capabilities` once before dispatch; missing/disabled providers or invalid options hit Path 4; try `omittedModels` catalog IDs (Path 4 only if rejected). Envelope: `role`, `target: { providerInstanceId, model, options }`, `task` (self-contained brief), fresh `clientRequestId` per dispatch/round, `mode: "async"` default; `mode: "wait"` only for an immediate short result required this turn or the first of a same-model fan-out (`timeoutMs: 20000`, then the rest async: they reuse its cached prompt); `isolation: "shared"` default, `isolation: "worktree"` for overlapping parallel edits. Resolve target/options from `PROVIDERS.md`; `-` means `{}` only after verifying a safe default; otherwise set safe explicit options or mark unreachable (matching-driver `serviceTier=default` allowed). Never pass `modelSelection`, top-level `provider`, or `cwd`. Roles: `research`=scout, `test`=tester, `implementation`=implementer*/patch, `review`=reviewer-*/captain/task-reviewer, `design`=designer/planner/alternatives. Save `taskId`; `childThreadId` is storage only. Never use `create_threads`, `t3_thread_launch`, or `t3_thread_interrupt` on `childThreadId`; `t3_thread_send` only for council Fixer continuity. Follow `next`; end the turn for async completion wakeup, never poll `task_status` before wakeup. Timeout/missing reply is not approval or child termination: `task_cancel` by `taskId` for replaced/timed-out/aborted runs before replacement. No scoped-file edits while shared-checkout reviewers run.
2. **Standalone OpenCode native pin (no T3 tools).** Without `t3-code` on OpenCode, if the rung matches the seat's first `opencode` pin (`agents/<seat>.md`, plus `#<value>` for `variant`): dispatch via `subagent`/`task` without model override, keeping `Rung:`. Unpinned seats never use Path 2.
3. **Standalone same-provider native dispatch (no T3 tools, `provider` matches active host).** Announce `Rung:` (plus `Role contract:` if not auto-loaded): `opencode`: `subagent`/`task` with explicit `model` `<model>` (plus `#<value>` for `variant`; `type general` for `task-reviewer`/`designer`/`planner`/`design`); `codex`: `spawn_agent` + `wait` with explicit `model` `<model>`, `reasoning_effort` (from `reasoningEffort=<value>`); `claudeAgent`: `Agent` (`run_in_background: false`, seat or general-purpose for `task-reviewer`/`designer`/`planner`/`design`) with explicit `model` `<model>`; `antigravity`: `invoke_subagent` `self` for every seat and `task-reviewer` with self-enforced `<contract-path>`/read-only policy (`research` lacks shell for `git diff`/`log`/`show`; fits shell-free `design` only), `Model: inherit` iff `<model>` equals session model, or `Model: flash` only for a flash-tier `google` rung on a `google` session (others hit Path 4 `unreachable`, keeping `Rung:`/pools exact).
4. **None applies.** `unreachable`: stop at operational terminal; otherwise announce `seat <seat>: <provider>/<model> unreachable on this host, demoted to <next>`.

`designer`/`planner`: read-only drafts (text + decisions); no edits, commits, execution or delegation. Draft without invoking the skill. Driver invokes shape/plan once; owns conversation, approvals, canonical docs/commits and phases. Apply Risk Tiers before draft routing. Absent roles use legacy driver drafting. When delegation is required, present roles use profile rungs and explicitly named backups only (not `*`), never inherited driver or implementation fallback; exhaustion stops. Apply quota/privacy/effort rules. Draft-only authorship is not code authorship.

`task-reviewer` and **design alternatives** have no agent file. Alternatives use `designer` rungs when present, else `implementer-deep` then `implementer` rungs across distinct families (fewer reachable -> `degraded design: N families`); never dispatch an implementation seat. Children self-enforce policy; never inherit the driver model or unsafe effort.

## Routing Rules

- **Operational terminal boundary:** `scout`/`tester`/`patch`/`implementer`/`implementer-deep`: explicit last-resort is terminal; ineligibility/routing failure stops the original role: `budget stop: <role>`, without terminal same-model alternates, sibling hand-off, wildcard or explicit backups. Primary/fallback keep same-model alternates. Retry transient once; task failures keep fix/debug caps, never budget events. Without explicit last-resort retain legacy sibling/backup routing. Review/designer/planner unchanged.

- **Ladder:** resolve each rung's pool (first matching `## Quota pools` row, else `<provider>/<model>`), check the ledger and `soft_cap_counts`; skip rungs with pools exhausted (`now < retry_after`) or soft-capped for other roles. On `exhausted`, `unreachable` or failed transient retry, announce and advance; stop at the operational terminal boundary.
- **Same-model alternate:** except at an operational terminal rung, before advancing past an ineligible rung, use a `## Backup ladder` row matching the role with the identical `model` on another eligible pool (`backup: <role> -> <provider>/<model>`).
- **Balanced seat fallback:** with no eligible primary or same-model alternate, `reviewer-a` walks its ladder in order, then backups by `order`; other seats select a remaining rung or matching backup in the least-dispatched pool this run (`soft_cap_counts`), ties by ladder order then `order`, under eligibility checks.
- **Quota ledger (`<dest>/state/quota-ledger.tsv`):** machine-local, uncommitted (`pool  provider  exhausted_at  retry_after  source_role  note`). Read per ladder walk, prune `retry_after <= now`. On `exhausted`, record rung `pool` with `retry_after` from error (`Retry-After`, "resets at ...") or `exhausted_at + window` (default `5h`). Success clears its row and increments `soft_cap_counts` in `oneshot-state.md`. Lock via `mkdir <dest>/state/quota-ledger.lock` (break > 60s, remove on exit): read-merge-write `<dest>/state/.quota-ledger.$$.tmp`, `mv -f`, keep later `retry_after`.
- **Failure classes:**
  - `exhausted` (HTTP 429, "weekly usage limit", "usage limit reached", "plan limit", "quota", "rate limit reached"): records ONLY that rung's resolved pool (e.g. an Antigravity 429 records only `antigravity-gemini`, an Opus 429 only `claude-code`); record every pool of that provider (same `retry_after`) only for explicit account/organization-wide spend or billing cap across all models. Demote.
  - `unreachable` (unlisted in `orchestrator_capabilities`, disabled provider, `delegate_task` rejection, no adapter path): skip for the session, announce, no ledger row.
  - `transient` (HTTP 5xx, timeout, stream cut): retry once, then skip that rung for this dispatch (no ledger row).
  - `task failure` (bad output, failing tests): not a budget event; fix/debug caps apply.
  - Budget/eligibility skips cost no council rounds, council budget guard or fix attempts.
- **Soft cap & reserve:** once a pool's `soft_cap_counts` reaches its `soft-cap`, only `reserve` roles may use it this run.
- **Seat distinctness (council):** seats run on pairwise-distinct models; a demotion may cross families for balance, never onto a model active on another seat.

**Council availability (all runs):** Apply Risk Tiers seating, then try configured seats and quota/reachability fallbacks, keeping active models distinct. Self-review is allowed; authorship never affects eligibility or captaincy. Record `council_member: <seat> <provider/model> status=<reviewed|skipped> reason=<reason> head=<sha>` for attempted/skipped configured members and `captain: <seat> <provider>/<model> head=<sha>` for first healthy seat (A->B->C). One available reviewer can PASS with a real final `reviewer_vote: PASS reviewer=<provider/model> head=<sha>`, zero unresolved accepted findings and green actual checks, regardless of provider count, inside or outside oneshot. Sole reviewer is captain; rulings are fresh.

Zero available reviewers records review skipped: `council_verdict: SKIPPED round=<n> mode=unavailable head=<sha>`, never PASS. Record all configured attempts/skips and reasons; skipped review + green actual checks + matching local/remote HEAD permits merge. No no-tests waiver for single/unavailable. Existing FAIL votes and unresolved accepted findings remain blocking until resolved by captain; availability cannot erase them.

Single verdict: `council_verdict: PASS|FAIL round=<n> mode=single reviewer=<provider/model> head=<sha>`. Provider counts/audits are not gates. `## Single-provider review` rows are recovery candidates when one provider is reachable; same quota/privacy/effort/distinct checks apply.

- **Context-scoped effort ceiling:** Only runtime council seats and captain rulings may use profile-configured `xhigh`; council alone permits above high (max xhigh). Driver, defaults, advisory/design, task-reviewer, fixing and testing remain <= `high`, even with shared reviewer contracts. `max`, `ultra`, `ultrathink`, `ultracode` and equivalents are forbidden everywhere. Verify capabilities; models without `xhigh` use explicit `high`. Defaults need safe options or an unreachable rung; skills never switch the driver.
- **Task review:** configured task-reviewer ladders/backups without authorship filters; record unavailable reviews as skipped and proceed with green verification.
- **Privacy gate:** `privacy: trains` rungs auto-skip on confidential tasks or diffs; compaction and summary never route to `trains`.
- **Council budget guard:** max 15 real reviewer dispatches per PR (9 seat, 3 captain rulings, 3 demotions); skips and skipped rulings cost 0; a demoted seat keeps its rung for the day.
- **Backup ladder walk:** outside the operational terminal boundary, once rungs/alternates are ineligible: (a) implementation seats try sibling hand-off (`implementer-deep <-> implementer`, never back to an exhausted seat); (b) walk `## Backup ladder` rows matching `*` or the role (ascending `order`; council seats by balanced fallback) under eligibility rules (`backup: <role> -> <provider>/<model>`); (c) exhausted review roles skip with recorded attempts/reasons; others budget-stop, never use driver model.
- **Budget stop & resume:** when a required non-review role has no eligible rung, stop and report:
  ```text
  budget stop: <role>
    exhausted: <pool> (until <HH:MM or ISO timestamp>), ...
    earliest resume: <timestamp>  -> rerun `oneshot` to resume from state
  ```
  Record `earliest_resume` and `soft_cap_counts` in `oneshot-state.md`; on resume re-read the ledger without reopening closed rounds. Put a **Budget** block in the PR body and final report.
- **Degraded council:** Two healthy seats are nominal with two configured, degraded with three. One uses single, zero SKIPPED/unavailable. Availability alone never budget-stops or requires permission.
- **Rounds:** max 3 council rounds per PR; `T1`/`T2` use only round 1 unless escalated to `T3` under Risk Tiers. A round-3 FAIL stops to the user.
- **Action-name aliases:** agent files carry both `bash`/`task` and `shell`/`subagent` to enforce denies.

### Permission rules

- Agent `permissions:` lists are last-match-wins.
- Read-only seats deny `bash`/`shell` broadly, then allow narrow git: `scout` `git log`; `reviewer-a/b/c` `git diff`, `git log`, `git show`.
- `implementer*`/`tester` allow `bash`/`shell` broadly, then deny destructive (`rm -r*`, `git clean`, `git push`, `pkill`, `killall`) and secret readers (`<cmd> *<secret>*`: `cat`, `head`, `tail`, `less`, `strings`, `xxd`, `sed`, `awk`, `base64`, `od`, `paste`, `printenv`, `env`).
- `patch` denies `bash`/`shell` broadly; edits files only.
- All seats deny `.env`, `.env.*`, `.zshrc`, `.zsh_history`, `.ssh/*` (bare/nested) after broad read allow.
- No seat commits/pushes on `main`/`master`: `implementer*`/`tester` check `git branch --show-current` at Step 0 and refuse there (`tester` never commits); test/commit/push fixers use `implementer*`.
- Shell/git denies are best-effort, not a sandbox.

### Review contracts

- Land reads the effective last `council_verdict` in `$(git rev-parse --git-dir)/info/oneshot-state.md`: accept `council_verdict: PASS` (`mode=nominal`, `mode=degraded`, `mode=captain`, `mode=single`) or `council_verdict: SKIPPED` (`mode=unavailable` with recorded configured attempts/skips). Require `head=<sha>` matching local HEAD and remote PR head (`--match-head-commit <sha>`), same-head available review results, zero unresolved accepted findings, and green actual verification (only `T3` nominal allows no-tests below). FAIL, stale/unknown verdicts, and unresolved review failures block. Standalone uses same evidence.

- `no-tests` is `provisional: no-tests`, never green tests except `T3` nominal mode with no suite, green build/lint and state `no-tests decision: proceed`. CI `BLOCKED_EXTERNAL`: see `make-ci-green` and `land`.
- Test-running fixers: `implementer` (`implementer-deep` for hard clusters), never `patch`.

## Council Contract

**Profile review allowlist:** Council: reviewer-a/b/c ladders, council backups, single-provider rows; task reviews: task-reviewer ladders/backups. Never cross or widen either set for unavailable seats. Authorship audit-only; self-review allowed.

- When `GLOSSARY.md` exists, task briefs carry required terms; spec review flags new undefined terms.
- Configured seats have validated primaries (`A`, `B`, optional `C`); unconfigured seats cost nothing, emit no records. Dispatch fresh selected seats on distinct models in parallel; round N+1 re-dispatches all active configured seats together (single-seat re-dispatch across rounds is forbidden outside mode=single). `T1` picks one healthy configured seat `A -> B -> C`, recording `reason=tier-limit-T1` only for unselected configured seats. Findings: `path:line: emoji severity: problem. fix.` (red bug, yellow risk, blue nit if requested); FAIL requires a red. No praise/scope creep.
- **Review captain:** `reviewer-a`, else first healthy of `reviewer-b`, `reviewer-c`; record `captain: <seat> <provider>/<model>`. Captain reviews like any seat; in every tier, after the driver's severity check, if any seat voted FAIL or any red exists (else skip; valid yellows auto-defer), driver dispatches a **captain ruling** (fresh subagent, captain's rung) with merged deduplicated findings (ids, seats), diff, spec, plan; output:
  ```text
  <finding-id>: accept | defer | reject: <one-line reason>
  Captain verdict: PASS | FAIL
  ```
  `accept` (blocking in-scope defect): fix before PASS in all modes. `defer`: valid, non-blocking (unrelated, overengineering, out of scope; backlog). `reject`: wrong (`path:line` evidence). PASS iff every finding is deferred/rejected.
- **Captain limits:** any red the driver confirms in code as an in-scope correctness, security, or data-loss bug from this diff is never deferred/rejected; driver overrides to `accept` (`captain overruled: <finding-id>`). Verify accepted reds before fixing; fix only accepted findings; require green tests.
- **Backlog:** each `defer` or auto-deferral adds `backlog: <finding line> (<reason>)` to `oneshot-state.md` and PR `## Backlog`; on merge `land` files one ticket each per `backlog_tracker` (default `github`): `github` (`gh issue create`, deduping open issues, honoring repo `AGENTS.md` backlog rules), `linear`/`jira` (MCP), `auto` (GitHub remote with `gh` auth/issues enabled, else Linear MCP, else Jira MCP, else `none`), `none`/failure (PR list only).
- **Verdict modes** (`council_verdict: PASS|FAIL round=<n> mode=<nominal|degraded|captain> head=<sha>`, `<n>` in `1..3`):

  | mode | PASS condition |
  | --- | --- |
  | `nominal` | All configured seats healthy: 2/2 PASS with 2 configured or >= 2/3 PASS with 3 configured; zero unresolved accepted findings, no unresolved dissenting FAIL (captain `defer`/`reject`; no unexplained FAIL), green tests (or `T3`-only `no-tests` exception) |
  | `degraded` | 2/2 PASS after losing one of three configured seats, zero unresolved accepted findings, green tests |
  | `single` | 1 available configured reviewer final PASS, zero unresolved accepted findings, green actual checks; no no-tests exception |
  | `captain` | captain verdict PASS overriding FAIL votes (every finding behind a FAIL vote deferred or rejected), zero unresolved accepted findings, green tests (no `no-tests` exception) |

  Captain mode works in any round with >= 2 healthy seats; single keeps its final reviewer vote after rulings.

  `unavailable` records SKIPPED with zero reviewers and green actual verification, never PASS.
- **Author metadata:** `author_families`/`author_models` identify the rungs (`implementer*`, `tester`, `patch`, CI/council fixers) producing branch commits recorded in state. Audit only; never eligibility or vote gates.
- Reviewers never fix; fresh each round. Fixers follow council Fixer continuity. The same model may author and review. Verify findings in code.

## Unit Naming Map

| Trigger | Unit |
| --- | --- |
| oneshot | pipeline controller |
| shape, plan | spec and plan |
| domain-modeling, codebase-design | glossary/ADR and module design |
| dispatch | delegated execution |
| tdd, debug | TDD and root cause |
| verify | evidence gate |
| council | consensus review |
| land | branch, PR, backlog |
| make-ci-green | CI loop |
| implementer, implementer-deep, tester, scout, patch | worker seats |
| reviewer-a (captain), reviewer-b, reviewer-c | council seats |

## Fallback Mechanics

Explicit rungs only; never inherit driver. Follow Routing Rules: terminal stop, else announce and re-dispatch SAME role; budget-stop required roles, skip unavailable reviewers.
