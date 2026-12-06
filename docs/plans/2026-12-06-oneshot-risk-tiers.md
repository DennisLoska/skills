# Oneshot Risk Tiers Implementation Plan

> **For agentic workers:** REQUIRED SKILL: invoke the dispatch skill via the skill tool to implement this plan task-by-task. Execution is subagent-driven only: never execute inline. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Introduce three risk-adjusted execution tiers that reduce unnecessary orchestration for ordinary changes while retaining the existing safety and verification gates for every run.

**Auto-approved:** auto-approve: true

**Architecture:** Establish `skills/oneshot/SKILL.md` as the canonical Risk Tiers policy, with a compact binding contract in `AGENTS.md`. Each owning skill consumes the persisted effective tier and adapts its draft delegation, review frequency, or verdict handling without altering provider routing or verification requirements.

**Tech Stack:** Markdown skill contracts, Bash installer, Python 3 contract assertions, existing harness regression suites.

**Design:** `docs/specs/2026-12-06-oneshot-risk-tiers-design.md`

---

## Execution constraints

- Execute all four tasks sequentially. They share a growing `test/risk-tiers.sh` contract suite and therefore must not run in parallel.
- Dispatch `tester` before each implementation task. The tester writes only the indicated uncommitted failing assertions and confirms their failure against the pre-task implementation.
- Dispatch implementation through `implementer` or `implementer-deep`. Tasks 1 and 3 warrant `implementer-deep` because they reconcile safety-critical contracts across multiple phases.
- Preserve provider profiles, existing routing rules, privacy requirements, role permissions, lifecycle contracts, and effort ceilings.
- No changes to `install.sh`, `providers/*.md`, or `agents/*.md` are required.
- Never relax an existing assertion to make a regression suite pass. The only existing test modification is the intentional addition of new coverage in `test/t3-harness-alignment.sh`.
- Commit each task's tests and implementation together.
- Treat all tests in this plan as contract tests of the natural-language harness. They establish the presence and consistency of policy instructions, not proof that every agent will follow those instructions at runtime.

### File ownership

| Task | Implementation files | Test files |
|---|---|---|
| 1 | `AGENTS.md`, `skills/oneshot/SKILL.md` | Create `test/risk-tiers.sh` |
| 2 | `skills/dispatch/SKILL.md`, `skills/dispatch/merged-reviewer-prompt.md`, `skills/shape/SKILL.md`, `skills/plan/SKILL.md` | Extend `test/risk-tiers.sh`, `test/t3-harness-alignment.sh` |
| 3 | `skills/council/SKILL.md`, `skills/verify/SKILL.md`, `skills/land/SKILL.md` | Extend `test/risk-tiers.sh` |
| 4 | `README.md`, `docs/skill-model-routing.md` | Extend `test/risk-tiers.sh` |

The only intentional overlap between tasks is the incrementally expanded test suite.

---

## Task 1: Core Harness and Oneshot Risk Tiers

**Implementation seat:** `implementer-deep`

**Files:**

- Modify: `AGENTS.md`
- Modify: `skills/oneshot/SKILL.md`
- Create: `test/risk-tiers.sh`

**Contract:** Risk tier selection, persistence, escalation, and phase ownership.

### Step 1: Write failing contract tests

- [ ] Create `test/risk-tiers.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

python3 - <<'PY'
from pathlib import Path
import re

def read(path):
    return Path(path).read_text(encoding="utf-8")

def require(condition, message):
    if not condition:
        raise AssertionError(message)

def contains(text, literals, context):
    for literal in literals:
        require(
            literal in text,
            f"{context}: missing {literal!r}",
        )

def section(text, heading):
    match = re.search(
        rf"^{re.escape(heading)}\s*$",
        text,
        re.MULTILINE,
    )
    require(match is not None, f"missing heading {heading}")
    remaining = text[match.end():]
    next_section = re.search(r"^## ", remaining, re.MULTILINE)
    return remaining[:next_section.start()] if next_section else remaining

agents = read("AGENTS.md")
oneshot = read("skills/oneshot/SKILL.md")

require(len(agents.encode("utf-8")) < 23800,
        "AGENTS.md exceeds Risk Tiers byte budget")
require(len(agents.encode("utf-8")) < 24000,
        "AGENTS.md exceeds installer byte limit")
require(len(agents.splitlines()) <= 150,
        "AGENTS.md exceeds installer line limit")

contains(section(agents, "## Risk Tiers"), (
    "T1",
    "T2",
    "T3",
    "default",
    "risk_tier",
    "monotonic",
    "same-HEAD",
    "cleanup",
    "accepted council red",
    "skills/oneshot/SKILL.md",
), "harness risk contract")

risk = section(oneshot, "## Risk Tiers")

contains(risk, (
    "`T1`",
    "`T2`",
    "`T3`",
    "fast",
    "standard",
    "critical",
    "default to `T2`",
    "case-insensitively",
    "tier 1 risk level",
    "tier 2 risk level",
    "tier 3 risk level",
    "only when they qualify the `oneshot` execution mode",
    "fast checkout",
    "standard export format",
    "choose the higher tier",
    "legacy `T3`",
), "tier selection")

contains(risk, (
    "Authentication",
    "authorization",
    "permission enforcement",
    "security/trust boundaries",
    "Secrets",
    "credentials",
    "Payments",
    "billing",
    "trading execution",
    "Irreversible",
    "Public releases",
    "high-impact architectural",
    "High-risk-adjacent",
    "`T1` -> `T2`",
    "not filename alone",
    "escalate conservatively to `T3`",
    "Phase 1 intake",
    "Phase 2 plan completion",
    "Phase 3 mid-dispatch",
    "Pre-Phase 4",
    "Pre-Phase 5",
    "Pre-Phase 6",
    "unchanged HEAD",
    "announce escalation immediately",
    "never downgrade",
), "risk escalation and audits")

contains(risk, (
    "| 1. Shape |",
    "| 2. Plan |",
    "| 3. Dispatch |",
    "| 4. Verify |",
    "| 5. Land (PR) |",
    "| 6.5. CI |",
    "| 6. Council |",
    "| 7. Finish |",
    "1 merged Spec + Quality pass",
    "1 fix + fresh re-check",
    "max 1 round",
    "max 3 rounds",
    "reason=tier-limit-T1",
    "red-only blocking",
    "same-HEAD",
    "runtime cleanup",
), "tier phase matrix")

state = section(oneshot, "## State Artifact")
contains(state, (
    "risk_tier_requested",
    "risk_tier",
    "risk_tier_escalation:",
    "risk_tier_audit:",
    "risk_tier_requested: <T1|T2|T3>",
    "risk_tier: <T1|T2|T3>",
    'risk_tier_escalation: from=<T1|T2> to=<T2|T3> phase=<n> reason="<reason>" head=<sha>',
    'risk_tier_audit: phase=<n> head=<sha> result=<ok|escalated> [reason="<reason>"]',
    "task_review: skipped reason=risk-tier-T1 task=<task-id> head=<sha>",
    "immutable",
    "append-only",
    "Never re-apply the `T2` default",
    "never downgrade",
    "legacy `T3`",
    "Never overwrite the state artifact with a truncated summary",
), "tier state and resume")

for heading in (
    "## Phase 1: SHAPE",
    "## Phase 2: PLAN",
    "## Phase 3: DISPATCH",
    "## Phase 4: VERIFY",
    "## Phase 5: LAND - push and file the PR",
    "## Phase 6: COUNCIL (consensus with review captain, max 3 rounds)",
    "## Phase 7: FINISH",
):
    contains(
        section(oneshot, heading),
        ("risk_tier",),
        heading,
    )

contains(section(oneshot, "## Phase 5: LAND - push and file the PR"), (
    "## Risk tier",
    "requested tier",
    "effective tier",
    "escalation events",
), "PR risk reporting")

contains(section(oneshot, "## Phase 7: FINISH"), (
    "Risk tier: <effective> (<name>)",
    "verification SHA",
    "Council verdict",
    "Runtime cleanup:",
    "## Risk tier",
    "## Budget",
    "`T3`",
    "mode=nominal",
), "final risk reporting")

print("PASS: core Risk Tiers contracts")
PY
```

Make the test executable, matching the repository's shell test convention.

### Step 2: Confirm red

- [ ] Run:

```bash
bash test/risk-tiers.sh
```

Expected: exit status 1. The first failure should be the new `< 23800` byte budget or missing `## Risk Tiers` heading.

Do not change production documents during the red step.

### Step 3: Add the compact `AGENTS.md` contract

- [ ] Insert immediately before `## Provider Profiles`:

```markdown
## Risk Tiers

- Canonical policy: `skills/oneshot/SKILL.md`. New runs default to `T2`; standalone/legacy runs retain `T3`. Persist `risk_tier`; it is monotonic.
- `T1`: inline drafts, skip task review, one council seat. `T2`: complexity-based drafts, merged task review, available council seats. Both: red-only, max one council round; accepted council red or unresolved FAIL escalates to `T3` before fix/re-review. `T3`: full rigor.
- Auto-escalate critical surfaces; preserve findings and cumulative counters. Tiers never relax TDD, routing, effort, verification, same-HEAD merge or cleanup gates. Only `T3` nominal retains the narrow `no-tests` exception.
```

This compact section is the binding summary, not a second implementation of the full taxonomy.

### Step 4: Reconcile and compress `AGENTS.md`

- [ ] Make the following targeted replacements.

**Draft-role paragraph:** replace the sentence pair beginning `Absent roles use legacy driver drafting` with:

```text
Apply Risk Tiers before draft routing. Absent roles use legacy driver drafting. When delegation is required, present roles use profile rungs and explicitly named backups only (not `*`), never inherited driver or implementation fallback; exhaustion stops.
```

This preserves the existing distinction between an intentional tier-policy skip and exhaustion of a required draft ladder.

**Council availability:** after the heading `**Council availability (all runs):**`, start with:

```text
Apply Risk Tiers seating, then try configured seats and quota/reachability fallbacks, keeping simultaneously active models distinct.
```

Retain the existing member receipt, captain receipt, single-reviewer vote, and SKIPPED evidence formats verbatim.

**Rounds clause:** replace:

```markdown
- **Rounds:** max 3 council rounds per PR; a round-3 FAIL stops to the user.
```

with:

```markdown
- **Rounds:** max 3 council rounds per PR; `T1`/`T2` use only round 1 unless escalated to `T3` under Risk Tiers. A round-3 FAIL stops to the user.
```

**Review captain:** replace the unconditional trigger with:

```text
Captain reviews like any seat; under `T3`, if any seat voted FAIL or any red/yellow finding exists, and under `T1`/`T2`, if any seat voted FAIL or any red exists, driver dispatches a **captain ruling**
```

Retain the complete ruling output format and captain limits.

**Backlog clause:** qualify the beginning as:

```text
- **Backlog:** each `defer` or tier-policy auto-deferral adds `backlog: <finding line> (<reason>)` to `oneshot-state.md` and PR `## Backlog`;
```

Retain the tracker options and ticket-filing requirements.

**No-tests clause:** retain the existing marker strings but qualify the exception:

```markdown
- `no-tests` is `provisional: no-tests`, never green tests except `T3` nominal mode with no suite, green build/lint and state `no-tests decision: proceed`. CI `BLOCKED_EXTERNAL`: see `make-ci-green` and `land`.
```

In the land evidence paragraph change the parenthetical to:

```text
(only `T3` nominal retains the no-tests exception below)
```

In the nominal verdict-table row change the parenthetical to:

```text
(or the `T3`-only `no-tests` exception)
```

**Normal seating clause:** retain the existing parallel-review invariant and add:

```text
In `T1`, select one healthy seat A -> B -> C; record unselected seats with `reason=tier-limit-T1`.
```

#### Compression budget

The starting file is approximately 23,837 bytes. The new compact contract and qualifiers add approximately 1,000 bytes, so target gross savings of at least 1,200 bytes.

First apply these low-risk prose reductions:

1. Replace the final `## Fallback Mechanics` paragraph with:

   ```text
   Dispatch explicit profile rungs; never inherit the driver. Operational terminal failures stop; otherwise re-dispatch the SAME role under Routing Rules, budget-stop required roles, and skip unavailable reviewers.
   ```

2. Replace the final council availability sentence explaining single-provider recovery with:

   ```text
   `## Single-provider review` rows remain configured recovery candidates when one provider is reachable; apply all eligibility and active-model checks.
   ```

3. Replace the description of the author metadata clause with:

   ```markdown
   - **Author metadata:** `author_families`/`author_models` record commit-producing rungs (`implementer*`, `tester`, `patch`, CI/council fixers). Audit only; never eligibility or vote gates.
   ```

4. Compact `## Unit Naming Map` descriptions without removing trigger names or rows:

   ```markdown
   | Trigger | Unit |
   | --- | --- |
   | oneshot | controller |
   | shape, plan | spec and plan |
   | domain-modeling, codebase-design | glossary/ADR and module design |
   | dispatch | task execution |
   | tdd, debug | red-green-refactor and root cause |
   | verify | completion gate |
   | council | review and captain |
   | land | PR, merge, backlog |
   | make-ci-green | CI loop |
   | implementer, implementer-deep, tester, scout, patch | workers (`PROVIDERS.md`) |
   | reviewer-a (captain), reviewer-b, reviewer-c | reviewers (`PROVIDERS.md`) |
   ```

5. Compact the Council Contract backlog tracker enumeration, preserving its operational meaning:

   ```text
   after merge `land` files one ticket each per `backlog_tracker` (default `github`): `github` (`gh issue create`, dedupe and repo backlog rules), `linear`/`jira` (MCP), `auto` (authenticated GitHub with issues, else Linear, Jira, or `none`), `none`/failure (PR list only).
   ```

6. Consolidate duplicate Council availability prose while retaining all receipt formats, actual-green requirements, real vote requirements, and the explicit rule that availability cannot erase unresolved failures.

7. Remove explanatory duplication from the provider-profile validation and eligibility descriptions only where the meaning remains intact. Preserve literal role names, provider field names, validation messages, effort vocabulary, commands, routing markers, and policy tables.

Measure after the edits:

```bash
wc -lc AGENTS.md
```

Acceptance:

- At most 150 lines.
- Strictly fewer than 23,800 bytes.
- No policy clause removed to meet the byte budget.
- All installer and routing assertions pass.

If further compression is needed, have the implementer shorten redundant explanatory wording rather than delete contracts or modify tests.

### Step 5: Establish the canonical `oneshot` policy

- [ ] Insert the following section immediately after the Pipeline Overview and before Phase 1.

```markdown
## Risk Tiers

Risk Tiers adjust ceremony, not safety gates. Every tier runs the full pipeline with feature-branch discipline, delegated implementation, TDD for behavior changes, profile routing, effort ceilings, deterministic verification, same-HEAD merge evidence and runtime cleanup.

### Selection

| Tier | Aliases | Intended work |
| --- | --- | --- |
| `T1` (fast) | fast, tier 1, tier 1 risk level | Internal dashboards, personal tools, config/CI rollouts, UI polish, test harnesses |
| `T2` (standard, default) | standard, tier 2, tier 2 risk level | Ordinary features, integrations, moderate refactoring |
| `T3` (critical) | critical, tier 3, tier 3 risk level | Auth, secrets, financial execution, irreversible migrations, public releases, high-risk architecture |

For a new run, default to `T2` when no tier is specified. Normalize explicit tier selections case-insensitively. Interpret tier words only when they qualify the `oneshot` execution mode: `oneshot T1`, `oneshot fast`, `use oneshot with tier 1 risk level`, `oneshot standard`, `oneshot tier 3 / critical`. Feature phrases such as `fast checkout` and `standard export format` never select or override a tier. For conflicting mode selections, choose the higher tier and record the resolution.

Persist the requested and effective tiers before Phase 1 chooses draft delegation. Standalone skills honor the persisted `risk_tier` inside an active run; otherwise retain legacy `T3` behavior. Resolve legacy active state without tier keys to `T3`, not the new-run default. On resume never downgrade; an explicit higher tier may raise the effective tier.

### Automatic escalation

Classify the actual intended behavior or diff, not filename alone. A comment-only edit to an auth module does not change an auth boundary. If uncertain whether a critical boundary changes, escalate conservatively to `T3`.

| Surface | Escalation |
| --- | --- |
| Authentication, authorization, permission enforcement, security/trust boundaries | `T1`/`T2` -> `T3` |
| Secrets, credentials, key management, rotation, secret access control | `T1`/`T2` -> `T3` |
| Payments, billing logic, financial mutations, trading execution | `T1`/`T2` -> `T3` |
| Irreversible, destructive or breaking database/schema migrations | `T1`/`T2` -> `T3` |
| Public releases, high-impact architectural boundary changes | `T1`/`T2` -> `T3` |
| High-risk-adjacent non-boundary work, such as read-only billing display or non-secret auth config plumbing | `T1` -> `T2` |

Audit at these checkpoints:

1. Phase 1 intake, before choosing draft delegation.
2. Phase 2 plan completion, inspecting planned files and interfaces.
3. Phase 3 mid-dispatch when discovered implementation scope crosses a risk surface.
4. Pre-Phase 4 / Pre-Phase 5 / Pre-Phase 6, inspecting the branch diff against its base. Reuse a valid diff-audit receipt on unchanged HEAD; re-audit changed HEAD after implementation, CI or council fixes.

Append a `risk_tier_audit:` receipt at each required checkpoint. For escalation, append `risk_tier_escalation:`, update `risk_tier:`, and announce escalation immediately. Escalation is monotonic and needs no extra approval. Remaining work adopts the higher tier. Preserve completed artifacts, author history, standing findings, review rounds and all budget receipts. Re-open the spec or plan only if escalation invalidates its assumptions. If escalation occurs during dispatch, apply the higher tier's review rules to affected tasks before proceeding.

### Phase matrix

| Phase | `T1` fast | `T2` standard | `T3` critical |
| --- | --- | --- | --- |
| 1. Shape | Concise driver spec; no designer dispatch | Inline for cohesive single-feature changes; delegate for multi-module/interface/architecture changes | Full shape; profile-driven designer when configured |
| 2. Plan | Concise driver plan; no planner dispatch | Inline for cohesive single-feature changes; delegate for multi-module/interface/architecture changes | Full plan; profile-driven planner when configured |
| 3. Dispatch | Tester red and implementer green; skip task reviews | Tester red and implementer green; 1 merged Spec + Quality pass per task; red-only blocking; yellow auto-deferral; max 1 fix + fresh re-check; no final task review | Tester red and implementer green; separate sequential Stage 1 and Stage 2; final task review |
| 4. Verify | Full deterministic verification and cleanup | Same | Same |
| 5. Land (PR) | Push, PR, Risk tier and Budget sections, verification evidence | Same | Same |
| 6.5. CI | Existing make-ci-green and same-HEAD freshness/cleanup | Same | Same |
| 6. Council | One healthy configured reviewer; `reason=tier-limit-T1` for unselected seats; red-only blocking; max 1 round while T1 | All available configured seats; red-only blocking; max 1 round while T2 | All available configured seats; red and yellow findings; max 3 rounds total |
| 7. Finish | Same-HEAD council verdict, green actual verification, backlog filing and cleanup | Same | Same; existing narrow T3 nominal no-tests exception |

Inline draft means driver-authored spec or plan text only, never driver implementation. T2 required draft delegation uses the configured ladder and normal budget-stop rules; exhaustion does not permit driver substitution.

For T1 task reviews record an explicit policy skip per task. For T2 use `dispatch/merged-reviewer-prompt.md`; validate severity against code, upgrade confirmed correctness/security/data-loss bugs to red, and auto-defer valid yellows. A persistent red after the single fix and fresh re-check cannot pass; route to debug or stop with evidence.

For T1/T2 council, verify severity before verdict. Valid yellow-only PASS results auto-defer to backlog and skip captain ruling. Reds or an actual FAIL vote require a fresh captain ruling. An accepted red or an unresolved real FAIL at the end of round 1 requires escalation to T3 before fixes or another review. Preserve the FAIL and review receipts, and run round 2 under T3 with all configured available seats. Round and dispatch counts remain cumulative; maximum 3 rounds and 15 real council dispatches per PR. Never treat escalation as approval to merge without fresh same-HEAD evidence.
```

### Step 6: Integrate policy into each owning phase in `oneshot`

- [ ] Update Phase 1 step 1 to initialize or resume `risk_tier_requested` and `risk_tier` immediately after establishing feature-branch state, before invoking shape.

Append:

```text
Resolve the requested and effective `risk_tier` under Risk Tiers, preserve existing run state on resume, and complete the Phase 1 intake audit before choosing draft delegation.
```

In step 2 preserve the literals `Invoke the shape skill exactly once`, `shape alone delegates`, and `does not separately dispatch a designer`, including their existing Markdown formatting. Qualify delegation with:

```text
The effective `risk_tier` determines whether shape delegates its draft or uses a concise driver-authored spec; shape alone delegates when required.
```

- [ ] Update Phase 2 step 1:

```text
The effective `risk_tier` determines whether Plan alone delegates its implementation-plan draft to the configured optional `planner` or uses a concise driver-authored plan.
```

Preserve `Oneshot does not separately dispatch a planner`.

After the plan artifact is complete and before Phase 3, add:

```text
Complete the Phase 2 risk audit against planned files and interfaces. Apply any higher `risk_tier` before dispatch.
```

- [ ] Update Phase 3 step 3 by retaining the tester/implementer clauses and replacing the unconditional task-review sequence with:

```text
After each task commit, apply the current `risk_tier` through dispatch's Review Stages. T1 explicitly records a task-review policy skip. T2 dispatches one merged Spec + Quality review with red-only blocking, yellow auto-deferral and at most one fresh fix plus re-check. T3 dispatches Stage 1 spec compliance (`dispatch/spec-reviewer-prompt.md`), then Stage 2 code quality (`dispatch/quality-reviewer-prompt.md`), and after all tasks runs final `task-reviewer` review. In T3, Stage 1 and Stage 2 are separate, sequential dispatches; never combine their prompts. Await Stage 1 completion and resolve findings or record configured unavailability before Stage 2. Audit newly discovered risk surfaces mid-dispatch and adopt the escalated review contract for affected tasks before proceeding.
```

Keep the glossary, profile-routing and author-audit clauses.

Qualify the existing fix-loop cap:

```text
Fix-loop caps: general implementation failures retain at most 3 implementer fix attempts per task, then debug. The T2 merged-review loop has its separate one-fix-and-fresh-re-check cap; persistent red findings cannot silently pass.
```

- [ ] Add to Phase 4 before verification:

```text
Complete the pre-Phase 4 risk audit and read the effective `risk_tier`. All tiers execute the same verification and cleanup gates.
```

- [ ] Add to Phase 5 before PR push:

```text
Complete the pre-Phase 5 audit for the current HEAD. Include `## Risk tier` in the PR body: requested tier, effective tier, and escalation events. Refresh this section whenever `risk_tier` changes, preserving the existing Summary, Changes, Test plan, Budget and Backlog sections. No emdash in PR text.
```

- [ ] In Phase 6.5, add:

```text
CI and bot fixes that change HEAD invalidate the previous diff-audit receipt. Re-audit before council and apply a higher effective tier if required.
```

- [ ] In Phase 6, qualify the seating, ruling, and round-loop steps:

```text
Complete the pre-Phase 6 risk audit and resolve the effective `risk_tier`. In T1, try configured A -> B -> C seats until one is healthy; record remaining seats as skipped with `reason=tier-limit-T1`. T2/T3 try all configured seats using existing availability routing.
```

```text
For T1/T2, validate finding severity before the ruling decision, auto-defer valid yellows, and skip the captain ruling when no reds or FAIL votes exist. T3 retains the full red/yellow ruling contract.
```

Insert before the existing FAIL-to-fixer clause:

```text
If T1/T2 round 1 ends with any accepted red or unresolved real FAIL, record the FAIL, escalate to `T3` before dispatching any fixer, preserve counters and findings, and use the existing cumulative round-2 path. Verify and refresh Phase 6.5 CI against the new HEAD before final review evidence can satisfy land.
```

For the no-tests step, replace its mode restriction with:

```text
The `no-tests` exception is available only under effective `T3` and `mode=nominal`; T1/T2 and degraded/captain/single/unavailable modes require green actual verification.
```

- [ ] In Phase 7 step 1, add the effective-tier check without removing the existing verdict, vote, reviewer allowlist, or same-HEAD rules.

```text
Read the effective `risk_tier` immediately before evaluating merge evidence. Only `T3` mode=nominal may use the existing narrow no-tests exception. T1/T2 require green actual verification.
```

In step 2 add:

```text
Refresh `## Risk tier` alongside `## Budget`. Include `Risk tier: <effective> (<name>)`, the requested tier and escalation reasons when escalated, Council verdict, verification SHA, Budget summary and Runtime cleanup in the final report.
```

Preserve the complete existing PR watcher, cleanup, branch-choice, and state-removal instructions.

### Step 7: Extend canonical state and resume rules

- [ ] In the existing **Lossless state updates** paragraph under `## State Artifact`, add to the list of canonical keys:

```text
`risk_tier_requested`, `risk_tier`, `risk_tier_escalation:`, `risk_tier_audit:`
```

Add the following paragraph after the lossless-state paragraph:

```markdown
**Risk Tier records:**

- `risk_tier_requested: <T1|T2|T3>`: immutable original selection or resolved default.
- `risk_tier: <T1|T2|T3>`: effective tier, updated monotonically.
- `risk_tier_escalation: from=<T1|T2> to=<T2|T3> phase=<n> reason="<reason>" head=<sha>`: append-only escalation event.
- `risk_tier_audit: phase=<n> head=<sha> result=<ok|escalated> [reason="<reason>"]`: append-only audit receipt.
- `task_review: skipped reason=risk-tier-T1 task=<task-id> head=<sha>`: intentional policy skip, distinct from unavailability.

Preserve these records through interrupts, reactive wakeups, budget stops and keyed state updates. Never re-apply the `T2` default over an existing effective tier. Explicit user promotion of an active run may raise its effective tier; never downgrade. Pre-upgrade state lacking tier records retains legacy `T3` behavior. Initialize missing legacy records to T3 when adopting the new policy; preserve every other state key. Do not reset review rounds, standing findings or quota receipts on promotion.

If an effective tier changes after review has already completed, retain the closed round and obtain any additional review evidence required by the higher tier before merge, within the remaining cumulative round and dispatch budgets. If no budget remains, stop with evidence rather than reuse insufficient lower-tier review.
```

Also qualify the diagram's council label:

```dot
council [label="6 COUNCIL\nRisk-tier seating and rounds"];
```

And use tier-aware edge labels:

```dot
council -> finish [label="tier-appropriate PASS"];
council -> ruling [label="tier-blocking findings or FAIL"];
ruling -> council [label="FAIL -> escalate if needed -> fix -> re-review"];
```

### Step 8: Verify green

- [ ] Run:

```bash
bash test/risk-tiers.sh &&
bash test/t3-harness-alignment.sh &&
bash test/install.sh
```

Expected: all three exit 0, including:

```text
PASS: core Risk Tiers contracts
```

Additionally verify the compression against the related policy suites:

```bash
bash test/single-reviewer-council.sh &&
bash test/council-availability.sh &&
bash test/claude-provider-routing.sh &&
bash test/council-effort.sh &&
bash test/all-profile-policy.sh &&
bash test/design-planner-routing.sh
```

Expected: all exit 0.

If a protected literal is reported missing, restore compatible wording in `AGENTS.md` and obtain the necessary byte savings elsewhere. Do not change those suites.

### Step 9: Commit Task 1

- [ ] Commit:

```bash
git add AGENTS.md skills/oneshot/SKILL.md test/risk-tiers.sh
git commit -m "feat: define monotonic oneshot risk tiers"
```

Expected: one task commit including contract tests and implementation.

---

## Task 2: Draft Delegation and Task Review Tiers

**Implementation seat:** `implementer`

**Files:**

- Create: `skills/dispatch/merged-reviewer-prompt.md`
- Modify: `skills/dispatch/SKILL.md`
- Modify: `skills/shape/SKILL.md`
- Modify: `skills/plan/SKILL.md`
- Modify: `test/t3-harness-alignment.sh`
- Modify: `test/risk-tiers.sh`

**Contract:** One draft delegation adapter, tier-conditioned draft delegation, and tier-specific task review modes.

### Step 1: Extend failing tests

- [ ] Add the following before the closing `PY` delimiter in `test/risk-tiers.sh`:

```python
dispatch = read("skills/dispatch/SKILL.md")
shape = read("skills/shape/SKILL.md")
plan = read("skills/plan/SKILL.md")

draft = section(dispatch, "## Draft Delegation Adapter (shape/design/plan only)")
contains(draft, (
    "risk_tier",
    "T1",
    "T2",
    "T3",
    "cohesive single-feature",
    "module interfaces/seams",
    "multiple independent modules",
    "architectural decisions",
    "before walking the role ladder",
    "no silent driver fallback",
    "legacy driver drafting path",
    "codebase-design",
    "domain-modeling",
), "draft tier adapter")

for skill, text, role in (
    ("shape", shape, "designer"),
    ("plan", plan, "planner"),
):
    handoff = section(text, "## Profile-driven draft handoff")
    contains(handoff, (
        "risk_tier",
        "`T1`",
        "`T2`",
        "`T3`",
        f"for `{role}` from the active `PROVIDERS.md`",
        "Draft Delegation Adapter",
        "legacy driver path",
        "Worker recursion guard",
        "canonical docs",
    ), f"{skill} tier handoff")

reviews = section(dispatch, "## Review Stages")
contains(reviews, (
    "### T1",
    "### T2",
    "### T3",
    "task_review: skipped reason=risk-tier-T1 task=<task-id> head=<sha>",
    "skip the final task review",
    "merged-reviewer-prompt.md",
    "yellow-only",
    "backlog: <finding line> (auto-deferred: T2 task review)",
    "at most 1 fresh fixer + 1 fresh merged re-check",
    "persistent red",
    "debug",
    "Stage 1",
    "Stage 2",
    "separate, sequential",
    "Never combine",
    "final task review",
    'role: "review"',
    'mode: "async"',
    "shared-checkout",
), "tier task review")

t1_reviews = reviews.split("### T1", 1)[1].split("### T2", 1)[0]
t2_reviews = reviews.split("### T2", 1)[1].split("### T3", 1)[0]
t3_reviews = reviews.split("### T3", 1)[1]

contains(t1_reviews, (
    "skip per-task",
    "skip the final task review",
    "risk-tier-T1",
), "T1 task review skip")

contains(t2_reviews, (
    "merged-reviewer-prompt.md",
    "auto-deferred: T2 task review",
    "at most 1 fresh fixer + 1 fresh merged re-check",
    "persistent red",
    "omit the separate final task review",
), "T2 review cap")

contains(t3_reviews, (
    "Stage 1",
    "spec-reviewer-prompt.md",
    "Stage 2",
    "quality-reviewer-prompt.md",
    "separate, sequential",
    "Never combine",
    "final task review",
), "T3 review ordering")
require(
    t3_reviews.index("spec-reviewer-prompt.md")
    < t3_reviews.index("quality-reviewer-prompt.md"),
    "T3 spec review must precede quality review",
)

require(Path("skills/dispatch/merged-reviewer-prompt.md").is_file(),
        "merged task reviewer prompt is missing")
merged = read("skills/dispatch/merged-reviewer-prompt.md")
contains(merged, (
    "task-reviewer",
    "`high`",
    'role: "review"',
    'mode: "async"',
    'isolation: "shared"',
    "fresh clientRequestId",
    "tester-written",
    "GLOSSARY.md",
    "security",
    "data integrity",
    "spec compliance",
    "code quality",
    "FAIL only for red",
    "yellow-only review returns PASS",
    "path:line: emoji severity: problem. fix.",
    "Tests status:",
    "Never edit",
), "merged reviewer prompt")

templates = section(dispatch, "## Prompt Templates")
contains(templates, (
    "merged-reviewer-prompt.md",
    "spec-reviewer-prompt.md",
    "quality-reviewer-prompt.md",
), "task reviewer templates")

print("PASS: tier draft delegation and task review contracts")
```

Extend `test/t3-harness-alignment.sh` in two places.

In the existing `contains(reviews, (...))` tuple, add:

```python
    "merged-reviewer-prompt.md",
    "risk-tier-T1",
    "at most 1 fresh fixer + 1 fresh merged re-check",
```

Keep `Stage 1`, `Stage 2`, `separate, sequential`, `Never combine`, and the ordering assertion unchanged.

After the existing canonical state checks, add:

```python
contains(section(oneshot, "## State Artifact"), (
    "risk_tier_requested",
    "risk_tier",
    "risk_tier_escalation:",
    "risk_tier_audit:",
), "oneshot canonical risk tier state")
```

Council's state-policy extension belongs to Task 3 and receives separate coverage there. Do not introduce a premature assertion requiring Task 3 implementation.

### Step 2: Confirm red

- [ ] Run:

```bash
bash test/risk-tiers.sh
```

Expected: core Risk Tiers checks pass; draft adapter or merged-review assertions fail.

Run:

```bash
bash test/t3-harness-alignment.sh
```

Expected: exit 1 because the merged-review mode has not yet been implemented.

### Step 3: Implement the new merged-review prompt

- [ ] Create the complete `skills/dispatch/merged-reviewer-prompt.md`:

````markdown
# Merged Spec + Quality Reviewer Prompt Template

Use this template only for a T2 task review under the canonical Risk Tiers policy in `skills/oneshot/SKILL.md`.

**Context-scoped effort ceiling:** This is a non-council `task-reviewer` dispatch. Request or inherit no effort above `high`. Resolve the explicit permitted rung from the active `PROVIDERS.md` using HARNESS.md's Dispatch Adapter. Do not inherit the driver model or widen the task-reviewer allowlist. Self-review is allowed; authorship is audit-only.

**Dispatch:** A fresh read-only `task-reviewer`, not a council seat. In T3 Code use `delegate_task` with `role: "review"`, `mode: "async"`, `target: { providerInstanceId, model, options }`, `isolation: "shared"`, a fresh clientRequestId and a self-contained task. Save `taskId` and follow the dispatch skill's lifecycle. Never pass `modelSelection`, top-level `provider`, or `cwd`. Record configured unavailability as skipped; existing findings and deterministic verification remain required.

Supply the reviewer with:

- Task ID and task requirements from the approved plan/spec.
- The task's base SHA and current HEAD SHA.
- Tester red-step report, including tester-written test changes.
- Implementer report and relevant glossary terms.
- The task diff and exact relevant file scope.

Reviewer instruction:

```text
Adversarial merged reviewer. Independently inspect the task's code and tests.
Do not trust the implementer's account of what changed.

Check spec compliance:
- Every requested behavior is implemented.
- No unrelated, unrequested or over-engineered behavior was added.
- Actual changes match the approved plan and task boundaries.
- tester-written tests remain intact unless the implementer gives a valid
  reason for changing them.

Check code quality:
- Correctness, regressions, edge cases, error handling and test coverage.
- Security, permissions and data integrity.
- Interfaces, maintainability and responsibilities within changed modules.
- Performance issues introduced by this task.
- If GLOSSARY.md exists, flag terminology drift or undefined new terms.

Severity:
- red = blocking bug, missing requirement or behavior-breaking change.
- yellow = valid non-blocking risk or maintainability concern.
- blue = nit, only when explicitly requested.
- Never classify a confirmed correctness, security or data-loss bug as yellow.

FAIL only for red blocking findings; a yellow-only review returns PASS.
Report all valid yellows even when the verdict is PASS.

Output:
  Verdict: PASS | FAIL
  One line per finding: path:line: emoji severity: problem. fix.
  Tests status: green | red | no-tests

Never edit files, run fixers, delegate children or invoke the council skill.
No praise, no scope creep, and no claims unsupported by code inspection.
```

The driver verifies every finding against the actual code, upgrades any mislabeled blocking bug to red, and handles fixes, deferrals and fresh re-checks under dispatch's T2 review contract.
````

### Step 4: Make draft delegation tier-aware

- [ ] In `skills/dispatch/SKILL.md`, under `## Draft Delegation Adapter (shape/design/plan only)`, extend the driver procedure before its current role lookup:

```markdown
### Risk-tier gate

Read the effective `risk_tier` using the canonical oneshot Risk Tiers policy before walking the role ladder. This gate applies to calls from shape, plan, codebase-design and domain-modeling.

- `T1`: return to the owning driver's concise draft path without dispatching designer or planner.
- `T2`: use the driver draft path for cohesive single-feature work; delegate when the change alters module interfaces/seams, spans multiple independent modules, or requires architectural decisions.
- `T3`: use the full existing profile-driven draft procedure. Standalone and pre-upgrade runs retain this behavior.

When the tier calls for delegation, an absent optional role retains the legacy driver drafting path. A present role must be dispatched through its configured ladder and explicitly named backups; there is no silent driver fallback on exhaustion. A tier-policy skip is not an unavailable rung or a budget event.

The tier changes whether delegation is required, not the allowed role/model routes, permissions, effort, worker recursion guard, or who owns canonical docs and approvals. Do not repeat a draft for the same design scope when another owning skill has provided it. An explicit design-alternatives request retains its applicable design-it-twice contract.
```

Adjust driver procedure step 1 to begin:

```text
After the Risk-tier gate selects delegation,
```

Retain its entire existing profile lookup, absent-role behavior, and present-role obligation.

Retain all existing adapter literals:

- `role: "design"`
- `target.providerInstanceId`
- `target.model`
- `target.options`
- `Rung: <provider>/<model> (<effort>)`
- `no Role contract:` with existing Markdown formatting
- `OpenCode general task`
- `Claude general-purpose`
- `` Codex `spawn_agent` ``
- `explicitly name this role`
- `` `*` generic backups ``
- `stop with the role`
- `` does not enter code `author_models` ``

### Step 5: Implement tier-specific task review stages

- [ ] Replace `## Review Stages` in `skills/dispatch/SKILL.md` with the following. Retain the preceding shared-scope and delegate lifecycle sections.

```markdown
## Review Stages

Resolve the effective `risk_tier` before each task review and final review. If Phase 3 discovers a higher-risk surface, use the escalated tier for affected tasks before completing them. Standalone dispatch without active tier state retains T3 behavior.

All selected task reviews use configured `task-reviewer` rungs at no more than high effort. Self-review is allowed. Never widen the profile allowlist. Existing findings remain blocking where applicable; configured unavailability is recorded as skipped and is not PASS.

### T1: Policy skip

After the tester/implementer task completes, skip per-task Stage 1 and Stage 2 reviews. Record:

`task_review: skipped reason=risk-tier-T1 task=<task-id> head=<sha>`

Also skip the final task review. This is a policy skip, not provider unavailability, and does not waive deterministic verification.

### T2: Merged review

After each task commit, dispatch one fresh task-reviewer using `merged-reviewer-prompt.md` to check spec compliance and code quality together.

A clean or yellow-only result may PASS. Verify findings against actual code. Upgrade any yellow that is a real in-scope correctness, security or data-loss bug to red. Reject unsupported findings with evidence. Auto-defer valid yellows using:

`backlog: <finding line> (auto-deferred: T2 task review)`

Confirmed reds block. Resolve them with at most 1 fresh fixer + 1 fresh merged re-check. The re-check reviews the new integrated HEAD using the same merged prompt and a new task/request ID. A persistent red after that loop routes to debug or an explicit failed-task stop; never silently pass or start a second ordinary merged-review fix loop. A missing or unavailable re-check cannot erase a standing red.

Run one merged review per task and omit the separate final task review. On configured reviewer unavailability, record the skip and retain existing findings and full deterministic verification.

### T3: Full sequential task review

Both review stages dispatch fresh reviewer subagents that follow the council review contract. Use the reviewer instruction block from `skills/council/SKILL.md` verbatim for each single reviewer; never invoke the council skill itself for a task review. Verify findings against actual code before dispatching fixes.

- **Stage 1, spec compliance:** dispatch a fresh task-reviewer using `spec-reviewer-prompt.md`; verify the implementer built what was requested, nothing more, nothing less, and preserved tester-written tests unless the report supplies a valid reason.
- **Stage 2, code quality:** after Stage 1 passes or is explicitly recorded unavailable, dispatch another fresh task-reviewer using `quality-reviewer-prompt.md`; verify the implementation is well-built. Unresolved Stage 1 findings block Stage 2.

In T3 two-stage mode these are separate, sequential dispatches. Never combine Stage 1 and Stage 2 into one prompt or launch them concurrently. After all tasks complete, run the separate final task review.

### Review transport and lifecycle

For every selected review, in T3 Code use `delegate_task` with `role: "review"`, `mode: "async"`, `target: { providerInstanceId, model, options }`, a fresh `clientRequestId`, a self-contained `task` and `isolation: "shared"`. Apply the saved `taskId`/`task_cancel` lifecycle above to every initial review and re-check.

No scoped-file edits while shared-checkout reviewers run. Reviewers do not edit; driver and implementation delegates also wait until all reviewers of that scope finish or are cancelled. Re-checks and fixes use fresh dispatches, including fresh task IDs and request IDs. The same model may author and review. Record unavailable selected stages as skipped after configured fallbacks; unresolved blocking findings still block.
```

Update `## Prompt Templates` to include:

```markdown
- `merged-reviewer-prompt.md` - template for the T2 combined spec compliance and code quality review; red-only blocking
```

Keep the existing spec and quality template entries.

### Step 6: Reconcile dispatch process diagram and handoff

- [ ] In `## The Process`, add an introductory sentence:

```text
This diagram illustrates the full T3 two-stage task-review path. T1 bypasses task reviews; T2 uses the merged review path defined under Review Stages. Tester and implementer steps are unchanged.
```

Qualify the existing handoff text:

```text
Final handoff: return to the controller with the tier-appropriate task-review result, including explicit T1 policy skips or T2 merged-review receipts. Inside oneshot, the controller moves to verify (Phase 4) and then land (Phase 5). Do not call land from inside dispatch when running as Phase 3.
```

Preserve the standalone full-review handoff.

In examples showing separate spec and quality dispatches, label them as T3 examples rather than universal requirements.

### Step 7: Update shape and plan handoffs

- [ ] In `skills/shape/SKILL.md`, under `## Profile-driven draft handoff`, retain the worker recursion guard verbatim.

Replace the unconditional mandatory-delegation sentence with:

```text
The Draft Delegation Adapter first resolves the effective `risk_tier`: `T1` uses a concise driver-authored draft, `T2` delegates when the complexity threshold is met, and `T3` uses full profile-driven delegation. When the adapter says delegation is required and the role exists, it is mandatory, not an advisory recommendation or a session switch. A tier-directed driver draft or an absent role uses the legacy driver path; unavailable required configured rungs do not.
```

Keep:

```text
for `designer` from the active `PROVIDERS.md`
```

and all requirements for approaches, approval, self-review, canonical docs and single-owner handoff.

- [ ] Apply the corresponding change to `skills/plan/SKILL.md`:

```text
The Draft Delegation Adapter first resolves the effective `risk_tier`: `T1` uses a concise driver-authored plan, `T2` delegates when the complexity threshold is met, and `T3` uses full profile-driven delegation. When the adapter says delegation is required and the role exists, it is mandatory, not an advisory recommendation or a session switch. A tier-directed driver draft or an absent role uses the legacy driver path; unavailable required configured rungs do not.
```

Keep:

```text
for `planner` from the active `PROVIDERS.md`
```

Preserve the plan header requirements and execution handoff. Qualify the standalone dispatched-mode description as full T3-equivalent review outside an active oneshot run.

### Step 8: Verify green

- [ ] Run:

```bash
bash test/risk-tiers.sh &&
bash test/design-planner-routing.sh &&
bash test/t3-harness-alignment.sh
```

Expected: all exit 0, including:

```text
PASS: core Risk Tiers contracts
PASS: tier draft delegation and task review contracts
```

There must be no changes to the existing two-stage review prompt files.

### Step 9: Commit Task 2

- [ ] Commit:

```bash
git add \
  skills/dispatch/SKILL.md \
  skills/dispatch/merged-reviewer-prompt.md \
  skills/shape/SKILL.md \
  skills/plan/SKILL.md \
  test/risk-tiers.sh \
  test/t3-harness-alignment.sh

git commit -m "feat: adapt draft delegation and task reviews to risk tier"
```

---

## Task 3: Council, Verify and Land Risk Tier Enforcement

**Implementation seat:** `implementer-deep`

**Files:**

- Modify: `skills/council/SKILL.md`
- Modify: `skills/verify/SKILL.md`
- Modify: `skills/land/SKILL.md`
- Modify: `test/risk-tiers.sh`

**Contract:** Tier-conditioned review ceremony without weakening same-HEAD landing, accepted-findings, verification, or cleanup requirements.

### Step 1: Extend failing tests

- [ ] Add the following before the closing `PY` delimiter in `test/risk-tiers.sh`:

```python
council = read("skills/council/SKILL.md")
verify = read("skills/verify/SKILL.md")
land = read("skills/land/SKILL.md")

request = section(council, "## Request phase")
contains(request, (
    "risk_tier",
    "T1",
    "A -> B -> C",
    "one healthy configured reviewer",
    "reason=tier-limit-T1",
    "T2/T3",
    "all available configured seats",
    "reviewer_vote: PASS|FAIL reviewer=<provider/model> head=<sha>",
), "tier council seating")

merge = section(council, "## Merge phase")
contains(merge, (
    "T1/T2",
    "upgrade",
    "correctness",
    "security",
    "data-loss",
    "backlog: <finding line> (auto-deferred: T<1|2> red-only review)",
), "tier council severity classification")

ruling = section(council, "## Captain ruling")
contains(ruling, (
    "T1/T2",
    "zero reds",
    "skip the captain ruling",
    "FAIL vote",
    "T3",
    "red/yellow",
    "captain overruled:",
), "tier council captain")

verdict = section(council, "## Verdict phase")
contains(verdict, (
    "`T3`",
    "mode=nominal",
    "green actual checks",
    "unresolved",
    "zero reviewers",
), "tier council verdict")

rounds_heading = "## Round loop (max 3 review rounds total)"
rounds = section(council, rounds_heading)
contains(rounds, (
    "max 1 round",
    "accepted red",
    "unresolved real FAIL",
    "before dispatching any fixer",
    'risk_tier_escalation: from=T<1|2> to=T3 phase=6 reason="Accepted council red requires fresh review after fix" head=<sha>',
    "round 2 under T3",
    "all available configured seats",
    "cumulative",
    "15 real reviewer dispatches",
    "Phase 6.5",
    "same-HEAD",
    "round-3 FAIL",
), "council tier escalation")

contains(section(council, "## No test suite"), (
    "`T3`",
    "`mode=nominal`",
    "T1/T2",
    "provisional: no-tests",
    "no-tests decision: proceed",
), "council no-tests tier gate")

contains(council, (
    "Preserve all canonical keys",
    "risk_tier_requested",
    "risk_tier",
    "risk_tier_escalation:",
    "risk_tier_audit:",
    "Never overwrite the state artifact with a truncated summary",
), "council tier state preservation")

contains(section(verify, "## Pipeline Integration"), (
    "`T1`",
    "`T2`",
    "`T3`",
    "risk_tier",
    "never relax",
    "test suite, lint, typecheck, build",
    "verification exit gate",
    "unresolved cleanup",
    "`mode=nominal`",
    "no-tests",
), "verification tier invariants")

pr = section(land, "## Part 1 - File the PR (oneshot Phase 5)")
contains(pr, (
    "## Risk tier",
    "requested tier",
    "effective tier",
    "escalation events",
    "auto-deferred yellows",
    "## Budget",
    "## Backlog",
    "No emdash anywhere",
), "PR tier and backlog reporting")

backlog = section(land, "## Part 4 - Backlog tickets (after merge)")
contains(backlog, (
    "auto-deferred yellows",
    "backlog:",
    "backlog filed:",
    "## Backlog",
    "deduplicated",
), "auto-deferred ticket filing")

rules = section(land, "## Rules")
contains(rules, (
    "risk_tier",
    "`T3`",
    "`mode=nominal`",
    "T1/T2",
    "green actual verification",
    "--match-head-commit <sha>",
    "zero unresolved accepted findings",
    "reviewer_vote: PASS reviewer=<provider/model> head=<sha>",
    "reason=tier-limit-T1",
    "SKIPPED",
    "final cleanup gate",
), "risk-tier land merge gate")

print("PASS: tier council, verification and land contracts")
```

### Step 2: Confirm red

- [ ] Run:

```bash
bash test/risk-tiers.sh
```

Expected: Tasks 1 and 2 assertions pass. Exit 1 on the missing tier-conditioned council seating instructions.

### Step 3: Implement tier-aware council seating

- [ ] In `skills/council/SKILL.md`, under `## Request phase`, replace the beginning of step 2 with:

```text
Resolve the effective `risk_tier` from active oneshot state using the canonical Risk Tiers policy. Outside active oneshot, use legacy T3 behavior. For T1 try seats A -> B -> C and their configured ladders until one healthy configured reviewer is seated. Record every remaining unselected configured seat as `council_member: <seat> <provider/model> status=skipped reason=tier-limit-T1 head=<sha>`; this is an intentional policy cap, not provider unavailability or a budget event. T2/T3 try all available configured seats under the existing availability routing.
```

Retain the `## Single-provider review` recovery rules, attempts/skips evidence and profile allowlist requirements.

If a T1 selected reviewer becomes unavailable during its dispatch, finish its configured fallback handling first and then proceed to the next seat. Record actual attempt failures separately from the intentional policy skips.

If no reviewer can be seated, retain:

```text
council_verdict: SKIPPED round=1 mode=unavailable head=<sha>
```

with actual attempt/skip reasons. Do not use `reason=tier-limit-T1` to justify zero available reviewers.

- [ ] After the existing reviewer instruction block, add:

```text
Add a tier-specific instruction to T1/T2 seat briefs: FAIL only for red blocking findings; valid yellow risks are non-blocking and a yellow-only review returns PASS. Report the findings regardless of verdict. T3 retains the full existing reviewer instruction. The driver's receiving-side severity checks still apply to every tier.
```

Do not modify the common instruction block itself. This keeps existing T3 task-review reuse intact.

### Step 4: Implement red-only finding processing

- [ ] Under `## Merge phase`, add:

```markdown
For T1/T2, verify finding severity against actual code before deciding whether a ruling is needed. Upgrade any mislabeled yellow that is an in-scope correctness, security or data-loss bug introduced by this diff to red. Reject unsupported findings with an evidence-backed reason. Auto-defer valid remaining yellows:

`backlog: <finding line> (auto-deferred: T<1|2> red-only review)`

Use the actual effective tier in the recorded reason, deduplicate entries, and synchronize the PR body's `## Backlog` section. Exclude auto-deferred yellows from the blocking ruling list. Never auto-defer a previously accepted unresolved finding.

T3 retains the existing handling of red and yellow findings.
```

### Step 5: Implement tier-aware captain decisions

- [ ] Replace the **When** paragraph under `## Captain ruling` with:

```markdown
**When:** after all selected seat verdicts arrive:

- T1/T2: after driver severity verification and yellow auto-deferral, if there are zero reds and every real seat vote is PASS, skip the captain ruling (costs 0). Any red or actual FAIL vote requires a fresh captain ruling.
- T3: if any seat voted FAIL or any red/yellow finding exists, dispatch the existing fresh captain ruling. If every seat voted PASS with no red/yellow findings, skip it.

A required unavailable ruling retains FAIL and unresolved findings; reviewer availability cannot dismiss them. An unexplained FAIL is not a clean result merely because its supplied findings were yellow.
```

Maintain the complete captain ruling prompt and the override rule for confirmed correctness, security and data-loss defects.

Qualify the existing backlog prose:

```text
Captain `defer` rulings and T1/T2 auto-deferred yellows share the same canonical backlog receipt and PR-body synchronization; all valid entries are deduplicated across rounds.
```

### Step 6: Enforce verdict rules and the cumulative round cap

- [ ] In `## Verdict phase`, retain all existing modes and conditions. Change the nominal-mode exception to:

```text
green tests (or the `T3`-only `no-tests` exception)
```

Add:

```markdown
T1/T2 require green actual checks in every mode. A clean or yellow-only PASS can satisfy round 1 without a captain ruling after valid yellow auto-deferrals. T1 uses `mode=single` for its selected reviewer and must retain that reviewer's real final PASS. T2 uses nominal, degraded, single or captain mode according to the existing verdict rules. Zero reviewers records SKIPPED/unavailable, never PASS.

When a captain rejects or defers all reds, T2 may use the existing captain verdict mode if its conditions are met. In single mode, a captain ruling cannot replace the sole reviewer's actual final vote. If that vote is FAIL, the round remains FAIL.
```

- [ ] Insert the following before the existing diagram in `## Round loop (max 3 review rounds total)`:

```markdown
T1/T2 use max 1 round while their effective tier remains T1/T2. A round-1 PASS ends review. For an accepted red or unresolved real FAIL, record the canonical round-1 FAIL before dispatching any fixer, escalate `risk_tier` to T3 and append:

`risk_tier_escalation: from=T<1|2> to=T3 phase=6 reason="Accepted council red requires fresh review after fix" head=<sha>`

Use the actual old tier and reviewed HEAD in the receipt. When escalation results solely from an unresolved real FAIL without an accepted red, use the truthful reason `"Unresolved council FAIL requires fresh critical review"` instead.

Announce the escalation immediately and refresh the PR's `## Risk tier` section. Preserve accepted findings, real FAIL votes, requested tier, existing review receipts, and counters. Fix accepted findings through the existing Fixer continuity mechanism. If there is no accepted finding to fix, do not invent an edit to obtain a fresh review.

Run deterministic verify checks on the final integrated HEAD. Re-enter Phase 6.5 where required so CI evidence is fresh. Run round 2 under T3 with all available configured seats, even if round 1 was T1 single mode. Use fresh dispatches, with cumulative counts against max 3 rounds and 15 real reviewer dispatches. Apply the full T3 ruling rules in rounds 2-3. No reset of the round or budget counter is permitted.

If CI repairs or later edits change the reviewed HEAD, audit the new diff and obtain fresh same-HEAD council evidence within the remaining round budget. If no round remains, stop. The existing round-3 FAIL stop is unchanged.
```

Preserve the existing round-loop diagram and lifecycle, but qualify the FAIL branch so the promotion clause executes before its fixer step.

This resolves the tension between one round at lower risk and mandatory fresh review of a fixed commit.

### Step 7: Restrict the council no-tests exception

- [ ] Update `## No test suite`:

```markdown
The canonical `no-tests` exception is restricted to effective `T3` and `mode=nominal`. T1/T2 and all degraded, captain, single and unavailable modes require green actual verification.

In the permitted T3 nominal case, follow HARNESS.md's existing gate: label the result `provisional: no-tests`, require the reviewer to flag the missing suite, require green build/lint, and record `no-tests decision: proceed`. A `no-tests` result is never actual green tests. Never invent a test suite in council; test creation belongs to tdd.
```

### Step 8: Preserve tier state in council

- [ ] Extend the existing council lossless state paragraph's canonical key list with:

```text
`risk_tier_requested`, `risk_tier`, `risk_tier_escalation:`, `risk_tier_audit:`
```

Add:

```text
Preserve requested tier, monotonic effective tier, append-only escalation events and audit receipts through every round, ruling, fallback, fixer and standalone state merge. Do not reopen completed rounds or erase lower-tier FAIL evidence during escalation.
```

Keep the existing `Preserve all canonical keys` and `Never overwrite the state artifact with a truncated summary` literals unchanged.

### Step 9: Make verification invariants explicit

- [ ] Add the following bullet to `skills/verify/SKILL.md`, under `## Pipeline Integration`:

```markdown
- Resolve the effective `risk_tier` from active oneshot state, defaulting to legacy `T3` for standalone verification. `T1`, `T2` and `T3` never relax deterministic verification, evidence freshness or runtime cleanup: run the same applicable test suite, lint, typecheck, build and project scripts. The `no-tests` provisional exception applies only to `T3` `mode=nominal`, under the existing HARNESS.md evidence conditions. T1/T2 require green actual verification. The verification exit gate applies on both pass and fail; unresolved cleanup remains a separate blocker.
```

Do not change the Iron Law, Gate Function, runtime ownership rules, scoped teardown, or cleanup receipts.

### Step 10: Make land consume effective tier and backlog policy

- [ ] In `skills/land/SKILL.md`, Part 1 PR body rules, insert:

```markdown
   - `## Risk tier` - report the requested tier, effective tier and escalation events from the lossless state artifact. Refresh after every effective-tier change; standalone or legacy full-rigor work reports T3. Include the requested/effective distinction even when unchanged.
   - `## Budget` - report exhausted pools, demotions, backup rungs and degraded or intentionally capped seats from current state.
```

Update the existing Backlog rule:

```text
findings the council captain deferred, or valid auto-deferred yellows from T2 task review and T1/T2 council
```

Maintain the no-emdash rule and existing body-file update/recovery flow.

- [ ] In Part 4, extend the collection paragraph:

```text
Collect every `backlog:` line, including captain deferrals and auto-deferred yellows from the tier-aware task-review and council contracts.
```

Update references to a captain's deferral reason when constructing tickets:

```text
the recorded captain or tier-policy deferral reason
```

Do not change the existing deduplication, file-based shell safety, tracker selection, or post-merge recording mechanism.

- [ ] In `## Rules`, extend the main merge gate without removing existing exact-head, mode, reviewer-vote, allowlist, or CI requirements:

```text
Read the effective `risk_tier` immediately before merge; standalone and legacy state retain T3. T1/T2 require green actual verification and never use a no-tests waiver. Only effective `T3` with `mode=nominal` retains the narrow HARNESS.md no-tests exception.

In T1 single mode, distinguish intentional unselected seats recorded with `reason=tier-limit-T1` from unavailable attempted seats. A real final same-head PASS from the selected reviewer is still required. Tier-limited skips are not reviewer votes and cannot manufacture SKIPPED/unavailable or erase existing FAIL evidence.

If the effective tier escalated, require the applicable fresh review evidence under the escalated tier and cumulative round budget. A lower-tier FAIL followed by a fix is insufficient: require the new HEAD's review verdict, green actual verification and fresh CI evidence before merge. Refuse stale, missing or insufficient review evidence.
```

Preserve:

```text
--match-head-commit <sha>
```

and the explicit final-cleanup gate.

### Step 11: Verify green

- [ ] Run:

```bash
bash test/risk-tiers.sh &&
bash test/council-availability.sh &&
bash test/single-reviewer-council.sh &&
bash test/council-effort.sh &&
bash test/t3-harness-alignment.sh
```

Expected: all exit 0, including:

```text
PASS: core Risk Tiers contracts
PASS: tier draft delegation and task review contracts
PASS: tier council, verification and land contracts
```

### Step 12: Commit Task 3

- [ ] Commit:

```bash
git add \
  skills/council/SKILL.md \
  skills/verify/SKILL.md \
  skills/land/SKILL.md \
  test/risk-tiers.sh

git commit -m "feat: enforce risk tiers across council verification and landing"
```

---

## Task 4: Documentation and Installed Harness Verification

**Implementation seat:** `implementer`

**Files:**

- Modify: `README.md`
- Modify: `docs/skill-model-routing.md`
- Modify: `test/risk-tiers.sh`

**Contract:** Explain new defaults and execution options, preserve routing documentation accuracy, and verify the installed artifacts.

### Step 1: Extend failing tests and installer coverage

- [ ] Add before the closing `PY` delimiter in `test/risk-tiers.sh`:

```python
readme = read("README.md")
routing = read("docs/skill-model-routing.md")

risk_docs = section(readme, "## Risk Tiers")
contains(risk_docs, (
    "T1",
    "T2",
    "T3",
    "default",
    "oneshot fast",
    "oneshot standard",
    "oneshot tier 3",
    "one available reviewer",
    "merged",
    "red-only",
    "auto-escalate",
    "same-HEAD",
    "cleanup",
    "T3",
    "diagram",
), "README Risk Tiers")

routing_risk = section(routing, "## Risk Tiers and routing")
contains(routing_risk, (
    "T1",
    "T2",
    "T3",
    "default",
    "dispatch frequency",
    "provider model ladders",
    "effort ceilings",
    "review allowlists",
    "risk_tier",
    "tier-limit-T1",
    "no new verdict modes",
), "Risk Tiers routing documentation")

print("PASS: Risk Tiers user documentation")
```

After the closing `PY` delimiter append a temporary Codex installation test:

```bash
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/home" "$tmp/xdg" "$tmp/codex"

HOME="$tmp/home" \
XDG_CONFIG_HOME="$tmp/xdg" \
CODEX_HOME="$tmp/codex" \
./install.sh --target codex --profile quad --pm none

RISK_TEST_INSTALL_ROOT="$tmp" python3 - <<'PY'
from pathlib import Path
import os

root = Path(os.environ["RISK_TEST_INSTALL_ROOT"])
harnesses = list(root.rglob("HARNESS.md"))
assert harnesses, "installed HARNESS.md missing"

source = Path("AGENTS.md").read_bytes()
for harness in harnesses:
    installed = harness.read_bytes()
    assert installed == source, (
        f"installed harness differs from AGENTS.md: {harness}"
    )
    assert len(installed) < 24000, (
        f"installed harness exceeds byte ceiling: {harness}"
    )
    assert len(installed.decode("utf-8").splitlines()) <= 150

source_prompt = Path(
    "skills/dispatch/merged-reviewer-prompt.md"
).read_bytes()

prompts = list(root.rglob("merged-reviewer-prompt.md"))
assert prompts, "merged task-review prompt was not installed"

for prompt in prompts:
    assert prompt.read_bytes() == source_prompt, (
        f"installed merged prompt differs from source: {prompt}"
    )
    installed_dispatch = prompt.parent / "SKILL.md"
    assert installed_dispatch.is_file()
    text = installed_dispatch.read_text(encoding="utf-8")
    assert "merged-reviewer-prompt.md" in text
    assert "risk-tier-T1" in text

installed_controllers = [
    path for path in root.rglob("SKILL.md")
    if path.parent.name == "oneshot"
]
assert installed_controllers, "installed oneshot skill missing"

for skill in installed_controllers:
    text = skill.read_text(encoding="utf-8")
    assert "## Risk Tiers" in text
    assert "risk_tier_requested" in text
    assert "risk_tier_escalation:" in text
    assert "risk_tier_audit:" in text

print("PASS: installed Risk Tiers harness and merged-review prompt")
PY

HOME="$tmp/home" \
XDG_CONFIG_HOME="$tmp/xdg" \
CODEX_HOME="$tmp/codex" \
./install.sh --target codex --verify
```

This test must install exclusively into test-owned temporary paths, never the developer's actual installation.

If the existing installer test fixture uses a different isolated destination mechanism for Codex, use that same mechanism rather than relying on an unsupported environment override. Retain byte-identical installed artifact checks.

### Step 2: Confirm red

- [ ] Run:

```bash
bash test/risk-tiers.sh
```

Expected: Tasks 1–3 pass; exit 1 with:

```text
AssertionError: missing heading ## Risk Tiers
```

The installer portion is reached after documentation checks become green.

### Step 3: Document Risk Tiers in the README

- [ ] In `README.md`, immediately after the example request under `## Use it in a project`, retain the existing workflow diagram and add an introductory caption:

```markdown
The diagram below illustrates the full T3 critical review loop. Lower risk tiers retain the same verification and handoff gates with fewer review dispatches.
```

Qualify the workflow description:

- Shape and plan use inline or delegated drafts according to risk.
- Task reviews use tier-appropriate review mode.
- Council review uses tier-appropriate seating and round count; accepted-red escalation preserves fresh same-HEAD review.

Immediately before `## Project backlog`, add:

```markdown
## Risk Tiers

Choose the amount of review ceremony by specifying a tier in your `oneshot` request. If you do not specify one, T2 standard is the default.

| Tier | Typical work | Drafts | Task reviews | Council |
| --- | --- | --- | --- | --- |
| **T1 fast** | Internal tools, dashboards, config, UI polish | Inline spec and plan | Skipped | One available reviewer; red-only, one round |
| **T2 standard (default)** | Ordinary product features and integrations | Delegate when complex | One merged spec and quality review per task | All available seats; red-only, one round |
| **T3 critical** | Auth, secrets, finance, irreversible migrations, public releases | Full delegated draft workflow | Separate spec and quality reviews, plus final review | Full available council; red and yellow findings, up to three rounds |

Example requests:

> Use oneshot fast to polish the internal reports dashboard.

> Use oneshot standard to add CSV export to the reports page.

> Use oneshot tier 3 to change account authorization rules.

The tier words apply to the harness execution mode, not feature names. For example, asking for a fast checkout does not automatically select T1.

Risk audits auto-escalate work that crosses critical boundaries. T1 and T2 also escalate to T3 when accepted council reds or unresolved FAIL votes require fresh review. Escalation never downgrades or resets an existing run's review or budget history.

Every tier retains delegated implementation, TDD for behavior changes, actual verification, applicable CI checks, same-HEAD merge evidence and runtime cleanup. Lower tiers reduce ceremony, not correctness requirements. The diagram above shows the full T3 path.

Rerun oneshot in the same worktree to resume. The selected tier and escalation history survive interrupts and budget stops. You may explicitly raise the tier on resume, never lower it.
```

Change the first sentence under `## Project backlog` to:

```text
The backlog tracker controls where deferred council findings and risk-tier auto-deferred task/council yellows become tickets after merge.
```

### Step 4: Clarify model routing

- [ ] In `docs/skill-model-routing.md`, insert after the introduction and before `## Context-scoped effort ceiling`:

```markdown
## Risk Tiers and routing

Risk Tiers control dispatch frequency and review ceremony, not provider model ladders, effort ceilings or review allowlists. T2 standard is the default for new oneshot runs. Standalone skills and legacy active runs retain T3-equivalent full rigor.

- T1 fast uses driver-authored spec/plan drafts, explicitly skips task reviews, and selects one healthy configured council seat in A, B, C priority order. Remaining unselected seats record `reason=tier-limit-T1`.
- T2 standard delegates drafts for multi-module/interface/architectural changes, uses one merged spec and quality task review at no more than high effort, and seats the available configured council reviewers.
- T3 critical retains full configured draft delegation, sequential task review stages plus final review, and full available council review.

T1/T2 use red-only review with yellow auto-deferral and one council round while their effective tier remains below T3. Accepted council reds or unresolved FAIL escalate to T3 before fresh review. All review rounds and dispatch budgets remain cumulative; there are no new verdict modes.

The active run persists an immutable requested tier and monotonic `risk_tier`, together with escalation and audit receipts. Critical surfaces promote the tier without extra approval. The audit checks actual planned or changed behavior, not filenames alone.

Every tier preserves profile allowlists, privacy and quota gates, explicit provider options, the non-council high ceiling, the council-only xhigh exception, actual checks, same-HEAD evidence and scoped runtime cleanup. Required draft delegation that exhausts its configured ladder still stops; an intentional tier skip is not provider unavailability.
```

Reconcile these existing descriptions:

1. In the role table's `task-reviewer` row, replace its last sentence with:

   ```text
   T2 merged reviews and T3 sequential/final task reviews use this role; T1 skips task review.
   ```

2. In the introduction to `## All 12 skills`, qualify draft delegation:

   ```text
   When the effective Risk Tier calls for draft delegation, design and planning drafts use Fable with Sol fallback and Gemini 4 Neon last resort; invoking a skill keeps the driver session and its gates in place.
   ```

3. In `## Draft execution and legacy compatibility`, explicitly distinguish a policy-directed inline draft from an absent optional role and exhausted required ladder.

4. In `## Closed review set and availability`, qualify the configured council seating paragraph:

   ```text
   Council tries the configured members required by the effective tier, then quota/reachability fallbacks. T1 intentionally caps seating at one healthy configured reviewer; T2/T3 try all available configured members.
   ```

Retain all existing model IDs, effort values, provider portability descriptions and recovery policy.

### Step 5: Verify the expanded suite

- [ ] Run:

```bash
bash test/risk-tiers.sh
```

Expected: exit 0 with:

```text
PASS: core Risk Tiers contracts
PASS: tier draft delegation and task review contracts
PASS: tier council, verification and land contracts
PASS: Risk Tiers user documentation
PASS: installed Risk Tiers harness and merged-review prompt
```

The isolated install and subsequent `--verify` must both succeed.

### Step 6: Run every repository regression suite

- [ ] Run through the tester or implementation seat:

```bash
set -u

passed=0
failed=0

for suite in test/*.sh; do
  printf '\n=== %s ===\n' "$suite"

  if bash "$suite"; then
    passed=$((passed + 1))
  else
    failed=$((failed + 1))
    printf 'FAILED: %s\n' "$suite" >&2
  fi
done

printf '\nRegression suites: %s passed, %s failed\n' "$passed" "$failed"
test "$failed" -eq 0
```

Expected:

- Every `test/*.sh` suite runs.
- Zero failing suites.
- No test skipped for the purpose of obtaining a green result.
- Final exit status 0.

Also run:

```bash
git diff --check
wc -lc AGENTS.md
bash -n test/risk-tiers.sh
```

Expected:

- No whitespace errors.
- `AGENTS.md` at most 150 lines and strictly fewer than 23,800 bytes.
- Valid shell syntax.

### Step 7: Commit Task 4

- [ ] Commit:

```bash
git add README.md docs/skill-model-routing.md test/risk-tiers.sh
git commit -m "docs: explain risk tiers and verify installed harness"
```

---

## Controller acceptance checklist

After all four tasks are committed, return to the oneshot controller for Phases 4–7.

- [ ] New oneshot requests default to T2.
- [ ] Explicit execution-mode aliases normalize case-insensitively and conflicts select the higher tier.
- [ ] Feature names do not accidentally select risk levels.
- [ ] Legacy interrupted runs retain T3-equivalent rigor.
- [ ] Requested tier, effective tier, escalation events and audits survive resume.
- [ ] Critical surfaces escalate automatically before reduced ceremony can omit relevant review.
- [ ] T1 skips draft delegation and task review but retains implementation and verification gates.
- [ ] T2 delegates drafts according to complexity, uses one merged task review and one permitted fix/re-check loop.
- [ ] T3 preserves separate sequential Stage 1 and Stage 2 reviews plus final task review.
- [ ] T1 seats one configured reviewer and records remaining intentional seat skips.
- [ ] T1/T2 yellow-only reviews do not trigger unnecessary captain rulings.
- [ ] Confirmed critical defects cannot be mislabeled yellow to evade blocking review.
- [ ] Accepted-red or unresolved-FAIL escalation preserves round history and requires fresh T3 review.
- [ ] Verification, effort ceilings, provider allowlists, privacy, TDD and cleanup remain unchanged.
- [ ] Only T3 nominal can use the existing narrow no-tests exception.
- [ ] PR and final reports include requested/effective tiers and escalation history.
- [ ] Auto-deferred yellows use the existing backlog filing mechanism.
- [ ] All local suites pass on the final reviewed HEAD.
- [ ] Installed harness and merged reviewer prompt are validated in an isolated destination.
- [ ] `AGENTS.md` remains within its strict byte and line limits.

The approved full-autonomy request also authorizes the controller's normal PR creation, same-HEAD review, merge, and post-merge rollout.

After a successful merge, the controller performs the approved rollout from `/home/dennis/work/skills`:

```bash
cd /home/dennis/work/skills
git status --short
git switch master
git pull --ff-only origin master
./install.sh --target all --force
./install.sh --target all --verify
```

Proceed only when the main checkout is clean and the merged commit is present. Preserve each existing installed profile and project-management selection. Do not overwrite unrelated local changes or claim rollout success without installer verification.

---

## Planner decisions and risks

1. **No additional verdict modes.** Existing nominal, degraded, single, captain and unavailable modes are sufficient. Risk tier is an orthogonal policy variable.

2. **An actual FAIL still requires resolution.** The lower-tier zero-red optimization applies to clean or yellow-only PASS reviews. An unexpected FAIL without red findings cannot be silently converted to PASS.

3. **Promotion is not a counter reset.** A successful lower-tier review followed by explicit promotion may require additional review under the higher tier. Existing closed rounds and budget receipts remain preserved.

4. **The one-fix T2 cap is distinct from implementation retries.** Ordinary implementation failures retain existing debug limits; merged-review red findings cannot exploit those limits to obtain repeated ordinary review-fix loops.

5. **The byte budget is the most fragile implementation constraint.** The approved spec's stricter `< 23800` target is tested in addition to the existing installer limits. The listed compression targets are deliberately conservative, but actual byte counts and protected-literal checks must determine whether additional wording compression is required.

6. **Installed paths require existing-fixture compatibility.** The installer source and full installation-fixture helper were outside the permitted scout windows. The proposed temporary Codex installation must be checked by the tester against the repository's established isolated-install mechanism before invocation.

7. **Protected-literal limitation.** The supplied map exposes the complete relevant alignment and draft-handoff assertions, but not every assertion in the installer and provider-routing suites. Exact compatibility with those additional assertions must be confirmed by the required regression commands; none may be relaxed.

8. **No runtime code changes are needed.** The harness is governed by skill documents and installed contracts. Contract assertions, existing routing suites, and isolated installation validation are the appropriate implementation evidence for this feature.
