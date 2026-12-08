# Council Review Loop, Captaincy Fallback, and Severity Calibration Design

**Date:** 2026-12-08
**Branch:** `fix/council-review-loops`
**Risk Tier:** `T2` (standard; delegated design draft)

## Problem

An empirical audit of 253 T3 Code threads (367 PR cycles, 1,160 council rounds, 2,695 seat reviews, 902 captain rulings / 4,684 finding rulings, 4,695 task reviews) uncovered three linked failure modes causing multi-round review loops:

1. **`gpt-6.2-sol` drives non-converging review loops and breaks Captain deferral:**
   - 69.6% overall FAIL rate (64.5% in Round 3, 60.4% in Round 4+), 70.5% of sole-dissenter FAILs, and 64.0% of its unique findings deferred/rejected under Opus Captain.
   - Outside the council, `gpt-6.2-sol` ran task reviews at 66.2% FAIL vs. `gpt-6.1-sol` at 38.0%.
   - When `claude-opus-5-5` exhausts quota (3.7%) and captaincy falls back to `gpt-6.2-sol`, Sol accepts 94.0%, defers 4.8%, and votes `Captain verdict: FAIL` 96.0% of the time. Only Claude models (`claude-opus-5-5` 35.2% defer; `claude-fable-5-2` 57.3% defer) reliably use the backlog deferral valve.
   - `codex/gpt-6.1-sol` (verified live in `orchestrator_capabilities` with `reasoningEffort=xhigh`) converges cleanly (64% -> 52% -> 35% across R1–R3) with 82.6% Opus-Captain acceptance.
2. **Unanimous-PASS T3 rounds bounced by yellow findings (27.3%):**
   - Out of 326 multi-seat rounds where every active seat voted `PASS`, 169 (51.8%) still dispatched a Captain Ruling because `T3` triggers a ruling on any yellow finding, and 89 (27.3%) bounced into an extra fixer + re-review round because `accept` on any yellow forced `Captain verdict: FAIL`.
3. **Severity understatement and Round 2+ re-mining:**
   - `claude-opus-5-5` emitted a 6.76:1 yellow-to-red ratio, with 44.1% of its `FAIL` votes containing zero `red` findings. Under red-only auto-deferral, mislabeling real bugs as yellow risks silently deferring them; conversely, voting `FAIL` without a `red` finding breaks severity-based triggers.
   - In Round 2+, fresh reviewers re-mine unchanged Round 1 code for speculative edge cases rather than focusing on verifying accepted fixes and regressions.

## Goals and Constraints

- **Keep all 3 council seats (`reviewer-a`, `reviewer-b`, `reviewer-c`) intact.**
- **Scope model changes strictly to review roles:** replace `gpt-6.2-sol` with `gpt-6.1-sol` across council rows, council backups, single-provider review, and `task-reviewer` primary/backup; keep `gpt-6.2-sol` on non-review fallbacks (`driver`, `designer`, `planner`, `implementer`, `implementer-deep`) and keep `gpt-6.2-astra` on `task-reviewer` fallback.
- **Keep captaincy fallback on Claude first** (`claude-opus-5-5` -> `claude-fable-5-2` -> `gemini-4-neon`) even when `claude-fable` already has run dispatches from `designer`, `planner`, or `implementer-deep`.
- **Skip Captain Ruling on unanimous PASS in T3** (after driver severity check), auto-deferring valid yellows to backlog, and tighten the Captain Ruling `accept` bar to blocking in-scope defects when a ruling does run.
- **Calibrate reviewer severity and fence Round 2+ scope** without weakening post-escalation full-branch-diff reviews.
- **Hard size cap:** `AGENTS.md` (currently 149 lines / 23,795 bytes) MUST remain `<= 150` lines and `< 24,000` bytes, and rendered `HARNESS.md` MUST remain `< 24,000` bytes.

## Design Decisions and Trade-offs

### 1. Captaincy Fallback vs. Balanced Seat Fallback

- **Option A (Profile-only reorder):** Reorder `reviewer-a` ladder and backups only. *Rejected:* in T1, degraded, or single-provider states, `claude-fable` often carries higher `soft_cap_counts` (from `designer`/`planner`/`implementer-deep`), so least-dispatched balanced fallback would skip `claude-fable-5-2` in favor of a non-Claude pool.
- **Option B (Captain ladder precedence — Recommended):** `reviewer-a` walks its own ladder in strict order (`primary -> fallback -> last-resort`), then matching `## Backup ladder` rows in ascending `order`; `soft_cap_counts` never reorders `reviewer-a`. `reviewer-b` and `reviewer-c` keep balanced seat fallback. The same order resolves the captain-ruling rung if the captain's rung becomes ineligible between review and ruling.
- **Option C (Family-affinity step for all seats):** Prefer same-family rungs before balancing on every seat. *Rejected:* alters behavior of custom profiles with same-family seats.

**Why `claude-fable-5-2` works on Opus exhaustion:** In `## Quota pools`, `claude-fable*` maps to `claude-fable`, separate from `claude-code` (`*`). An Opus 429 records only `claude-code`, leaving `claude-fable` eligible for Seat A fallback. Scoping the `claude-fable-5-2` backup row to `reviewer-a` only prevents B/C from occupying Seat A's Claude fallback or draining `claude-fable` away from `implementer-deep`.

### 2. Unanimous-PASS Captain Ruling Skip in T3

- **Option A (Uniform trigger across tiers — Recommended):** In every tier (`T1`, `T2`, `T3`), after the driver verifies finding severity against real code (upgrading any mislabeled in-scope correctness, security, or data-loss yellow to red, and rejecting unsupported findings with evidence), a Captain Ruling runs ONLY if at least one active seat voted `FAIL`, a `red` finding survives, or a previously accepted unresolved finding was re-raised. Otherwise, every active seat voted `PASS` with zero surviving reds: skip the Captain Ruling (costs 0), auto-defer valid remaining yellows to backlog, and conclude the round with `PASS` (requiring green actual checks). When a `T3` ruling DOES run, it still evaluates the merged red/yellow list under the tightened blocking `accept` bar.
- **Option B (Keep T3 ruling on unanimous PASS, forbid `accept`):** *Rejected:* wastes a paid `xhigh` dispatch with no decision power.
- **Option C (Full T1/T2 parity — exclude yellows from all T3 rulings):** *Rejected:* drops T3's captain double-check on yellows during contested rounds and makes backlog supersession dead policy.

### 3. Round 2+ Scope Fence vs. Post-Escalation Full Diff

- **Option A (Fence every Round >= 2):** *Rejected:* conflicts with the Risk Tiers invariant that the first post-escalation T3 round reviews the full branch diff against its base.
- **Option B (Fence keyed on prior full T3 coverage — Recommended):** Every council brief carries `Round scope: full | delta`, reusing the existing condition in `skills/council/SKILL.md`:
  - `full`: Round 1, and any first post-escalation T3 round (prior scope has not yet received full T3 review). Post-escalation full briefs list prior accepted findings and already-backlogged yellows as known (re-raise only if blocking red).
  - `delta`: Round 2+ when the run was already at `T3` and the entire prior branch scope already received full T3 review. Delta briefs focus seats on verifying prior accepted fixes (raising unfixed ones as `red`) and reviewing fix commits (`<reviewed-head>..HEAD`) for regressions; unchanged Round 1 code is reported only for genuine `red` showstopper bugs with a concrete failing scenario, never speculative yellows.

## Concrete Architecture and File Changes

### 1. Provider Profiles (`providers/*.md` — all 6 shipped profiles; `--providers` inherits `providers/quad.md`)

All six files (`antigravity.md`, `claude.md`, `codex.md`, `opencode-go.md`, `quad.md`, `tri.md`) share identical policy tables.

**Role table updates:**

| role | rung | provider | model | effort | family | privacy |
| --- | --- | --- | --- | --- | --- | --- |
| `task-reviewer` | `primary` | `codex` | `gpt-6.1-sol` | `reasoningEffort=high` | `openai` | `ok` |
| `reviewer-a` | `fallback` | `claudeAgent` | `claude-fable-5-2` | `effort=xhigh` | `anthropic` | `ok` |
| `reviewer-b` | `primary` | `codex` | `gpt-6.1-sol` | `reasoningEffort=xhigh` | `openai` | `ok` |
| `reviewer-c` | `last-resort` | `codex` | `gpt-6.1-sol` | `reasoningEffort=xhigh` | `openai` | `ok` |

All non-review rows (`driver`, `designer`, `planner`, `implementer`, `implementer-deep`, `scout`, `tester`, `patch`, `compaction`), `task-reviewer` fallback (`gpt-6.2-astra`) and last-resort (`claude-fable-5-2`), `reviewer-a` primary (`claude-opus-5-5`) and last-resort (`gemini-4-neon`), `reviewer-b` fallback/last-resort, `reviewer-c` primary/fallback, and `## Quota pools` stay unchanged.

**`## Backup ladder` updates:**

| order | roles | provider | model | effort | family | privacy |
| --- | --- | --- | --- | --- | --- | --- |
| 3 | `task-reviewer` | `codex` | `gpt-6.1-sol` | `reasoningEffort=high` | `openai` | `ok` |
| 4 | `task-reviewer` | `codex` | `gpt-6.2-astra` | `reasoningEffort=high` | `openai` | `ok` |
| 5 | `task-reviewer` | `claudeAgent` | `claude-fable-5-2` | `effort=high` | `anthropic` | `ok` |
| 6 | `reviewer-a,reviewer-b,reviewer-c` | `claudeAgent` | `claude-opus-5-5` | `effort=xhigh` | `anthropic` | `ok` |
| 7 | `reviewer-a` | `claudeAgent` | `claude-fable-5-2` | `effort=xhigh` | `anthropic` | `ok` |
| 8 | `reviewer-a,reviewer-b,reviewer-c` | `codex` | `gpt-6.1-sol` | `reasoningEffort=xhigh` | `openai` | `ok` |
| 9 | `reviewer-a,reviewer-b,reviewer-c` | `antigravity` | `gemini-4-neon` | `thinking_level=xhigh` | `google` | `ok` |

**`## Single-provider review` updates:**

| provider | model | effort | family | privacy |
| --- | --- | --- | --- | --- |
| `claudeAgent` | `claude-opus-5-5` | `effort=xhigh` | `anthropic` | `ok` |
| `claudeAgent` | `claude-fable-5-2` | `effort=xhigh` | `anthropic` | `ok` |
| `codex` | `gpt-6.1-sol` | `reasoningEffort=xhigh` | `openai` | `ok` |
| `antigravity` | `gemini-4-neon` | `thinking_level=xhigh` | `google` | `ok` |

Prose in `## Single-provider review` and `## Role distribution` notes that `claude-fable-5-2` in council is `reviewer-a` captaincy recovery only (keeping Claude-only hosts in `mode=single` rather than spinning up a second concurrent Fable seat), and distinguishes `GPT 6.2 Sol` (driver/draft/implementation fallbacks) from `GPT 6.1 Sol` (council and task review).

**Installer (`install.sh`):** No validation code changes required. `validate_profile` already allows `effort=xhigh` on `reviewer-a` rows, `reviewer-a`-only backup rows (`^reviewer-[abc](,reviewer-[abc])*$`), and `## Single-provider review` rows; primary council models (`claude-opus-5-5`, `gpt-6.1-sol`, `gemini-4-neon`) remain pairwise distinct; and `generate_dynamic_profile` copies `providers/quad.md`.

### 2. `AGENTS.md` (Byte-Budgeted In-Place Edits)

Keep `<= 150` lines and `< 24,000` bytes (current: 149 lines, 23,795 bytes; target: ~23,870 bytes, 149 lines). Update in place:
- **Balanced seat fallback:** specify that `reviewer-a` walks its ladder in order, then backups by `order`; other council seats select the least-dispatched pool.
- **Findings rule:** note that `FAIL` requires a `red` finding.
- **Captain ruling trigger:** uniform across every tier — after the driver's severity check, dispatch a captain ruling if any seat voted `FAIL` or any `red` exists (else skip; valid yellows auto-defer to backlog).
- **`accept` definition:** tighten from `(any severity)` to `(blocking in-scope defect)` and keep `defer` for valid non-blocking findings.
- **Backlog:** generalize `or tier-policy auto-deferral` to `or auto-deferral`.

Verify both `AGENTS.md` and rendered `HARNESS.md` (`.gemini/config/rules/HARNESS.md`, `.config/opencode/HARNESS.md`) stay strictly `< 24,000` bytes.

### 3. `skills/council/SKILL.md` and `skills/oneshot/SKILL.md`

- **Severity calibration in reviewer instruction block (`skills/council/SKILL.md`):** apply to every tier: `FAIL` only for `red` blocking findings; any in-scope functional bug, broken guardrail, or spec violation is `red`, never `yellow`; a yellow-only review returns `PASS`; never vote `FAIL` with zero `red` findings.
- **Round scope fence (`skills/council/SKILL.md`):** add `Round scope: full | delta` brief instructions after Step 5:
  - `delta` rounds (Round 2+ after prior full T3 coverage) supply prior accepted findings, `<reviewed-head>..HEAD` fix range, and branch diff context; seats verify accepted fixes, check fix commits for regressions, and report unchanged Round 1 code only for genuine `red` showstoppers with a concrete failing scenario.
  - `full` rounds (Round 1 and first post-escalation T3 round) review the full branch diff; post-escalation full briefs list prior accepted findings and backlogged yellows as known.
- **Captain ladder precedence (`skills/council/SKILL.md` Fallback mechanics):** insert `Captain ladder precedence (reviewer-a only)` ahead of balanced seat fallback (`reviewer-b`, `reviewer-c`), note the same precedence for ruling-rung recovery, and state single-provider Fable is captain-seat recovery only.
- **Merge phase & Captain ruling (`skills/council/SKILL.md`, `skills/oneshot/SKILL.md`):**
  - Apply driver severity verification against code in every tier (`T1`, `T2`, `T3`).
  - When every active seat voted `PASS` and zero `red` findings survive (and no re-raised previously accepted finding exists), skip the Captain Ruling and auto-defer valid yellows:
    - T1/T2: `backlog: <finding line> (auto-deferred: T<1|2> red-only review)` (unchanged)
    - T3: `backlog: <finding line> (auto-deferred: T3 unanimous PASS)`
  - When a ruling runs (`FAIL` vote, surviving `red`, or re-raised accepted finding): T1/T2 rules blocking reds and FAIL causes only; T3 rules the merged red/yellow list with tightened blocking `accept` bar (`accept` = blocking in-scope bug, regression, broken guardrail, or spec violation with a concrete failure; `defer` = default for valid non-blocking yellows; delta-round unchanged code is `accept` only as a `red` showstopper).
  - Preserve backlog supersession for both T1/T2 and T3 auto-deferrals accepted in a later round, and clarify `Captain verdict: PASS` + green checks cleanly ends the review loop.
  - Update `skills/oneshot/SKILL.md` Phase Matrix (T3 council cell), Risk Tiers narrative, and Phase 6 steps 3–5 to match.

### 4. Reviewer Contracts (`agents/reviewer-a.md`, `agents/reviewer-b.md`, `agents/reviewer-c.md`)

- Add a concise **Severity calibration** rules block to all three contracts:
  - `red`: any in-scope functional bug, regression, broken guardrail, security/data-loss defect, or spec/plan violation introduced by this diff; never label these `yellow`.
  - `yellow`: valid non-blocking risk; never justifies `FAIL`.
  - Vote `FAIL` iff at least one `red` survived verification; never vote `FAIL` with zero `red` findings.
  - If you cannot state a concrete failing scenario from reading the code, label it `yellow`.
  - Obey `Round scope: full | delta` from the dispatch brief.
- Tighten `agents/reviewer-a.md` **Captain ruling mode**:
  - `accept`: blocking in-scope bug, regression, broken guardrail, or spec/plan violation introduced by this diff (state the concrete failure; a `yellow` qualifies only when it is a mislabeled blocking defect).
  - `defer`: valid non-blocking finding (default for valid yellows, risk/hardening, unrelated, overengineering, out of scope); becomes a backlog ticket.
  - Explicit limits: accept only what must block this merge; `Captain verdict: PASS` ends the review loop (do not hold `FAIL` for optional improvements).

### 5. Docs (`README.md`, `docs/skill-model-routing.md`, `docs/assets/architecture.svg`)

- Update `README.md` step 3 and Risk Tiers table (T3 council cell) to reflect unanimous-PASS ruling skip and blocking-defect ruling bar.
- Update `docs/skill-model-routing.md` role table, skill table, Risk Tiers note, and Closed review set section (`gpt-6.1-sol` for review roles, `claude-fable-5-2` Seat A captaincy fallback & single-provider recovery, keeping `gpt-6.2-sol` on non-review fallbacks).
- Inspect `docs/assets/architecture.svg` and update wording only if it contradicts the unanimous-PASS skip.

### 6. Test Plan

Update existing policy assertions and add new contract/regression tests across:
- `test/all-profile-policy.sh`: update `ALLOWED_REVIEW_MODELS`, `TASK_MODELS`, `CODEX_MODELS`, Seat B primary, task-reviewer primary, single-provider set, and council tuple set; assert `reviewer-a` fallback is `claude-fable-5-2` (`effort=xhigh`), Fable review rows are scoped to `reviewer-a` only, zero `gpt-6.2-sol` in review rows, and zero `gpt-6.1-sol` in non-review rows.
- `test/claude-provider-routing.sh`: update review/task model sets, Seat A fallback pool (`claude-fable`), and ascending backup order for Seat A (Opus, Fable, Sol, Neon).
- `test/universal-routing.sh`: update fixtures, distinct-primary diagnostic (`gpt-6.1-sol`), and review/task/single-provider sets while keeping non-review `gpt-6.2-sol`.
- `test/council-effort.sh`: shift conflicting backup fixture order from `9` to `19`, update to `gpt-6.1-sol`, and add an accept case for `reviewer-a`-only Fable `xhigh` backup.
- `test/single-reviewer-council.sh`: update `gpt-6.1-sol` expectations, verify Fable single-provider row, and verify `AGENTS.md` byte cap.
- `test/install.sh`: update profile policy assertions, Claude council row count, Seat A/B/C ladders, whitelists, and `claude-fable` pool assertions.
- `test/risk-tiers.sh`: update T3 phase-matrix / ruling assertions to cover unanimous-PASS ruling skip, `(auto-deferred: T3 unanimous PASS)`, tightened blocking `accept` wording, `Round scope: full | delta`, and preserved post-escalation full-diff requirement.
- Contract assertions (in `test/risk-tiers.sh` or `test/install.sh`): verify all three reviewer contracts enforce `Never vote FAIL with zero red findings`, `skills/council/SKILL.md` defines `Captain ladder precedence`, and `AGENTS.md` enforces `reviewer-a` strict ladder order while remaining `<= 150` lines and `< 24,000` bytes.
- Run every `test/*.sh` script in Phase 4 (`verify`).

## Assumptions and Verified Facts

- **Verified via `orchestrator_capabilities`:** `codex/gpt-6.1-sol` (`reasoningEffort=xhigh`) and `claudeAgent/claude-fable-5-2` (`effort=xhigh`) are both live catalog models supporting `xhigh`.
- **Verified via SHA-256 table check:** all 6 `providers/*.md` files currently share identical policy tables.
- **Assumption:** `task-reviewer` fallback remains `gpt-6.2-astra` (untouched per prompt scope), and non-review fallbacks remain `gpt-6.2-sol`.
- **Assumption:** On Claude-only hosts, `claude-fable-5-2` in `## Single-provider review` is captain-seat recovery only (keeps `mode=single` rather than opening a second concurrent Fable seat).
