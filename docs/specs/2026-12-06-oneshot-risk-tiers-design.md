# Oneshot Risk Tiers Design

auto-approve: true ("Use the oneshot harness with full autonomy and full approval for all design, plan, PR, merge, and post-merge reinstall steps. Do not pause for user approval.")

**Status:** Auto-approved design spec
**Default tier:** `T2` (`standard`)
**Chosen approach:** Approach A — central canonical Risk Tiers policy in `skills/oneshot/SKILL.md`, compact binding contract in `AGENTS.md`, and tier-aware enforcement in each owning skill.

---

## 1. Purpose & Problem

The Oneshot Harness currently runs the exact same high-ceremony pipeline for every change: delegated `designer` and `planner` drafts, two sequential per-task review stages (`Stage 1` spec + `Stage 2` quality) plus a final task review, and up to 3 rounds of 3-seat `xhigh` Council + Captain rulings. That ceremony is essential for critical surfaces (auth, secrets, payments/trading, irreversible DB migrations, public releases), but it imposes a ~40-subagent bureaucracy tax on routine features, internal dashboards, config rollouts, UI polish, and test harnesses.

This design introduces three explicit **Risk Tiers** (`T1` / fast, `T2` / standard, `T3` / critical) that adjust **ceremony** without relaxing provider allowlists, effort ceilings, TDD for behavior changes, deterministic verification gates, same-HEAD merge evidence, or runtime cleanup.

---

## 2. Architectural Approaches Considered

| Approach | Summary | Trade-offs |
| --- | --- | --- |
| **A. Central policy in `oneshot`, compact binding contract in `AGENTS.md`, owning skills enforce per-phase rules (Recommended)** | Full taxonomy, escalation matrix, and phase rules live in `skills/oneshot/SKILL.md` (`## Risk Tiers`); `AGENTS.md` holds a compact binding summary under its 24,000-byte / 150-line ceiling; `shape`, `plan`, `dispatch`, `council`, `verify`, `land` honor persisted `risk_tier`. | Single source of truth for tier rules; stays comfortably under `AGENTS.md` byte ceiling; preserves existing phase ownership, provider routing, and standalone skill behavior. |
| B. Put full tier contract in `AGENTS.md` | Place full phase matrix, prompt rules, and escalation tables directly in `AGENTS.md`. | Blows past `AGENTS.md`'s 24,000-byte / 150-line Antigravity rule ceiling and duplicates phase instructions across every agent context. |
| C. Three separate workflow skills (`oneshot-fast`, `oneshot-standard`, `oneshot-critical`) | Split the controller into three separate skills. | Duplicates 7-phase orchestration, routing bootstrap, T3 lifecycle, state preservation, CI monitoring, and cleanup contracts; invites drift and breaks mid-run escalation. |

**Decision:** Adopt **Approach A** (`auto-approved`).

---

## 3. Risk Tier Taxonomy & Selection UX

| Tier | Aliases | Intended work |
| --- | --- | --- |
| `T1` | `fast`, `tier 1`, `tier 1 risk level` | Internal dashboards, personal tools, config/CI rollouts, UI polish, test harnesses |
| `T2` (**DEFAULT**) | `standard`, `tier 2`, `tier 2 risk level` | Ordinary product features, integrations, and moderate refactoring |
| `T3` | `critical`, `tier 3`, `tier 3 risk level` | Auth/authorization, secrets/credentials, payments/billing/trading execution, irreversible schema/DB migrations, public releases, high-risk architecture |

### Selection Rules

- **Default:** When the user does not specify a tier in a new `oneshot` run, default to `T2` (`standard`).
- **Natural-language parsing:** Normalize explicit harness-mode selections case-insensitively to `T1`, `T2`, or `T3` (e.g., `"oneshot T1"`, `"use oneshot with tier 1 risk level"`, `"oneshot fast"`, `"oneshot tier 2"`, `"oneshot standard"`, `"oneshot tier 3 / critical"`).
- **No accidental feature-name parsing:** Interpret tier words only when they qualify the `oneshot` execution mode. Feature phrases such as `"implement fast checkout"` or `"standard export format"` must never select `T1` or override an explicit tier.
- **Conflicting selections:** If the user specifies conflicting tiers in one prompt, choose the higher tier and record the resolution.
- **Standalone compatibility:** Standalone invocations of `shape`, `plan`, `dispatch`, `council`, `verify`, or `land` honor `risk_tier` if operating inside an active `oneshot` run (`oneshot-state.md` has `risk_tier:`); otherwise they retain existing standalone full-rigor behavior (`T3` equivalent).

---

## 4. State Artifact & Reporting

Extend the lossless canonical keys in `$(git rev-parse --git-dir)/info/oneshot-state.md`:

- `risk_tier_requested: <T1|T2|T3>` — original user selection or resolved `T2` default (immutable once set).
- `risk_tier: <T1|T2|T3>` — current effective tier (monotonic: `T1 -> T2 -> T3`, never downward).
- `risk_tier_escalation: from=<T1|T2> to=<T2|T3> phase=<n> reason="<reason>" head=<sha>` — append-only escalation event lines.
- `risk_tier_audit: phase=<n> head=<sha> result=<ok|escalated> [reason="<reason>"]` — append-only risk-audit receipts.
- `task_review: skipped reason=risk-tier-T1 task=<task-id> head=<sha>` — explicit policy skip record for `T1` (distinct from reviewer unavailability).

### Resume Semantics

1. Preserve `risk_tier_requested`, `risk_tier`, `risk_tier_escalation:`, and `risk_tier_audit:` across wakeups, interrupts, and budget stops.
2. Never re-apply the `T2` default over an existing `risk_tier`.
3. A user may explicitly raise an active run to a higher tier on resume, never downgrade it.
4. A pre-upgrade `oneshot-state.md` lacking `risk_tier` keys retains legacy `T3` behavior so an interrupted run is never weakened.

### PR Body & Final Report

- **PR body (`skills/land/SKILL.md`, `skills/oneshot/SKILL.md`):** Include a `## Risk tier` section reporting requested tier, effective tier, and any escalation events (refreshed whenever the effective tier changes, alongside `## Summary`, `## Changes`, `## Test plan`, `## Budget`, and optional `## Backlog`). Follow PR body rules (no emdash anywhere).
- **Final report:** Include `Risk tier: <effective> (<name>)` (noting escalation from requested tier and escalation reasons when escalated), alongside Council verdict, verification SHA, Budget summary, and `Runtime cleanup:`.

---

## 5. Safety Auto-Escalation Policy

### High-Risk Surface Triggers

Classify by actual/intended behavior, not filename alone (e.g. a comment-only edit in an auth module does not change an auth boundary). When uncertain whether a change crosses a critical boundary, escalate conservatively to `T3`.

| Surface touched (intent or diff) | Escalation |
| --- | --- |
| Authentication, authorization, permission enforcement, or security/trust boundaries | `T1`/`T2` -> `T3` |
| Secrets, credentials, key management, rotation, or secret access control | `T1`/`T2` -> `T3` |
| Payments, billing logic, financial mutations, or trading execution | `T1`/`T2` -> `T3` |
| Irreversible, destructive, or breaking schema/database migrations | `T1`/`T2` -> `T3` |
| Public releases or high-impact architectural boundary changes | `T1`/`T2` -> `T3` |
| High-risk-adjacent non-boundary changes (e.g., read-only billing display, non-secret auth config plumbing) | `T1` -> `T2` |

### Audit Checkpoints

Audit intent/diff at:
1. **Phase 1 intake** (before choosing draft delegation behavior).
2. **Phase 2 plan completion** (inspect planned files and interfaces before Phase 3).
3. **Phase 3 mid-dispatch** (if discovered implementation scope crosses a high-risk surface).
4. **Pre-Phase 4 / Pre-Phase 5 / Pre-Phase 6** (audit branch diff against base; reuse audit receipt when `HEAD` is unchanged; re-audit after CI or review fixes change `HEAD`).

### Escalation Mechanics

- Monotonic (`T1 -> T2 -> T3`), never downward; requires no extra user approval.
- Append `risk_tier_escalation:` and update `risk_tier:` in `oneshot-state.md`; announce escalation immediately.
- Remaining work adopts the escalated tier's rules. Preserve completed artifacts, author history, findings, round counters, and budget receipts. Never erase standing findings or reset council round counters on escalation.
- If escalation happens during Phase 3, apply the escalated tier's task review rules to the affected task(s) before proceeding. Do not needlessly regenerate already-completed valid specs/plans unless risk findings invalidate their assumptions.

---

## 6. Per-Phase Tier Contracts

Every tier preserves all 7 phases (`shape` -> `plan` -> `dispatch` -> `verify` -> `land` PR -> `make-ci-green` -> `council` -> `land` finish), feature-branch discipline, TDD for behavior changes, provider allowlists, effort ceilings, same-HEAD merge evidence, and runtime cleanup.

| Phase | `T1` (`fast`) | `T2` (`standard` — DEFAULT) | `T3` (`critical`) |
| --- | --- | --- | --- |
| **1. Shape** | Driver writes concise inline spec; skip `designer` delegation | Driver writes concise inline spec for straightforward single-feature work; delegate `designer` for multi-module or architectural changes | Full `shape` + profile-driven `designer` delegation |
| **2. Plan** | Driver writes concise inline plan; skip `planner` delegation | Driver writes concise inline plan for straightforward single-feature work; delegate `planner` for multi-module or architectural changes | Full `plan` + profile-driven `planner` delegation |
| **3. Dispatch** | `tester` red + `implementer` green/commit; skip per-task Stage 1/Stage 2 and final task review (`task_review: skipped reason=risk-tier-T1`); rely on deterministic verification | `tester` red + `implementer` green/commit; **1 merged Spec + Quality pass** (`merged-reviewer-prompt.md`) per task, reds block only, yellows auto-defer to backlog, cap **1 fix + fresh re-check loop**; omit separate final task-reviewer pass | Full `tester` + `implementer` + sequential **Stage 1 Spec** (`spec-reviewer-prompt.md`) then **Stage 2 Quality** (`quality-reviewer-prompt.md`), plus final task review |
| **4. Verify** | Full deterministic verification (typecheck, lint, tests, build) + cleanup gate | Same | Same |
| **5. Land (PR)** | Push + PR with `## Risk tier` + `## Budget` + verification evidence | Same | Same |
| **6.5. CI** | Existing `make-ci-green` + same-HEAD freshness + cleanup gate | Same | Same |
| **6. Council** | **1 available configured reviewer** (priority A -> B -> C; unselected seats recorded `reason=tier-limit-T1`), **red-only blocking**, **max 1 round** while `T1`; yellows auto-defer to backlog; skip captain ruling when zero reds exist | **All available configured seats**, **red-only blocking**, **max 1 round** while `T2`; yellows auto-defer to backlog without blocking PASS or triggering captain ruling; reds trigger captain ruling | Full **3 seats** (or available fallback) at `xhigh`, **red + yellow** trigger captain ruling, **max 3 rounds** |
| **7. Finish (`land`)** | Same-HEAD `council_verdict` (`PASS` or `SKIPPED`/`unavailable`) + green actual verification + backlog ticket filing + final cleanup gate | Same | Same (retains existing narrow `no-tests` exception only in `T3` `mode=nominal`) |

### Clarifications & Edge Cases

1. **Inline plan vs driver implementation:** "Inline plan" means driver-authored spec/plan text (no `designer`/`planner` subagent delegation). The driver still NEVER writes implementation code inline; all code/test edits remain delegated to `tester`/`implementer`/`implementer-deep`/`patch`.
2. **`T2` complexity threshold for `designer`/`planner`:** Delegate `designer`/`planner` in `T2` when the change alters module interfaces/seams, spans multiple independent modules, or makes architectural decisions. A cohesive single-feature change (even across a few files) uses a concise driver-authored spec/plan. When `T2` does delegate and the configured `designer`/`planner` ladder is exhausted, normal budget-stop rules apply (no silent driver fallback).
3. **`T2` merged per-task review (`skills/dispatch/merged-reviewer-prompt.md`):**
   - Dispatched on `task-reviewer` rungs (`<= high` effort, fresh `delegate_task` with `role: "review"`, `mode: "async"`, `isolation: "shared"`).
   - Evaluates spec compliance, preservation of `tester`-written tests, correctness/edge cases, security/data integrity, code quality, and glossary consistency in a single pass.
   - Instructs reviewer: `FAIL` only for red blocking findings; report valid yellow risks as non-blocking; a yellow-only review returns `PASS`.
   - Driver verifies findings against code: any mislabeled yellow that is a real in-scope correctness/security/data-loss bug is upgraded to red; valid yellows auto-defer via `backlog: <finding line> (auto-deferred: T2 task review)`.
   - Confirmed reds get **at most 1 fresh fixer + 1 fresh merged re-check loop**; if a red persists after that 1 fix loop, escalate to `debug` / stop with failure evidence (never silently pass).
   - Sequential Stage 1 (`spec-reviewer-prompt.md`) and Stage 2 (`quality-reviewer-prompt.md`) remain unchanged and explicitly scoped to `T3` (and legacy standalone dispatch without `risk_tier: T1|T2`): never combine Stage 1 and Stage 2 prompts when running in two-stage mode.
4. **Council red-finding resolution vs 1-round cap (`T1` and `T2`):**
   - **Zero reds (PASS or yellows-only):** Auto-defer yellows (`backlog: <finding line> (auto-deferred: T<1|2> red-only review)`), skip captain ruling, and record canonical PASS (`mode=single` in `T1`, `mode=nominal|degraded|single` in `T2`).
   - **Reds present (or any FAIL vote):**
     - Driver verifies reds in code and upgrades any mislabeled critical yellow to red.
     - Dispatch fresh captain ruling on the healthy captain's rung (in `T1` the sole reviewer is captain; in `T2` first healthy of A, B, C).
     - If all reds are validly rejected/deferred AND verdict rules permit PASS on the current HEAD (in `T2` multi-seat `mode=captain`, or in `T1` if the sole reviewer's real final vote is PASS), record PASS on round 1.
     - If **any red is accepted** (or sole reviewer's real final vote remains FAIL): record `council_verdict: FAIL round=1 ... head=<sha>`, **auto-escalate to `T3`** (`risk_tier_escalation: from=T<1|2> to=T3 phase=6 reason="Accepted council red requires fresh review after fix" head=<sha>`), fix accepted findings via council Fixer continuity, run verification + Phase 6.5 CI freshness on the new HEAD, and run **round 2 under `T3`** (using all available configured seats, cumulative against the 3-round total cap and 15-dispatch budget guard).
   - This guarantees two invariants simultaneously: clean/yellow-only `T1`/`T2` runs finish in **1 round with zero extra rulings**, while `land` NEVER merges a fixed commit that lacks same-HEAD review evidence.
5. **No new verdict modes:** Reuse canonical `council_verdict: PASS|FAIL round=<n> mode=<nominal|degraded|captain|single>` and `council_verdict: SKIPPED round=<n> mode=unavailable head=<sha>`.
6. **Intentional `T1` seat cap vs unavailability:** In `T1`, try seats A -> B -> C until 1 healthy configured reviewer is seated; record remaining configured seats as `council_member: <seat> <provider/model> status=skipped reason=tier-limit-T1 head=<sha>`. Zero available reviewers still records `council_verdict: SKIPPED round=1 mode=unavailable head=<sha>` with actual attempt/skip reasons.
7. **`no-tests` policy:** `T1` and `T2` always require green actual verification (no `no-tests` exception). The existing narrow `no-tests` exception remains restricted to `T3` `mode=nominal` (never `degraded`, `captain`, `single`, or `unavailable`).

---

## 7. `AGENTS.md` Byte-Budget Plan

`AGENTS.md` is currently **23,837 bytes** and **145 lines**. `test/t3-harness-alignment.sh` enforces:
- `len(agents.splitlines()) <= 150`
- `len(agents.encode()) <= 24576`
- `len(agents.encode()) < 24000`

To add a compact `## Risk Tiers` contract (~650 bytes, ~4 lines) and reconcile conflicting universal clauses in `AGENTS.md` while keeping `AGENTS.md` strictly `< 23,800` bytes and `<= 150` lines:
1. Add a concise 3-bullet `## Risk Tiers` section covering default `T2`, `T1`/`T2`/`T3` ceremony contracts, monotonic auto-escalation on critical surfaces, accepted-red `T3` escalation for fresh re-review, and unchanged verification/same-HEAD merge/cleanup gates.
2. Qualify the existing universal clauses in `AGENTS.md` (`designer`/`planner` delegation, council seat/round limits, captain trigger, `no-tests` scope).
3. Compact unasserted redundant prose in `AGENTS.md` (primarily in `Fallback Mechanics`, verbose repeated availability/backlog explanations, and `Unit Naming Map` descriptions) while preserving every literal asserted by `test/install.sh`, `test/t3-harness-alignment.sh`, `test/single-reviewer-council.sh`, `test/council-availability.sh`, `test/claude-provider-routing.sh`, `test/council-effort.sh`, `test/all-profile-policy.sh`, and `test/design-planner-routing.sh`.

---

## 8. File-by-File Scope

1. `AGENTS.md` — compact `## Risk Tiers` contract + reconciled clauses + prose tightening (`< 23,800` bytes, `<= 150` lines).
2. `skills/oneshot/SKILL.md` — canonical `## Risk Tiers` section (taxonomy, selection UX, auto-escalation triggers/checkpoints, per-phase matrix, resume rules), tier-aware Phases 1–7, `## State Artifact` keys, PR/report formatting.
3. `skills/shape/SKILL.md` — tier-aware draft handoff (preserving all `test/design-planner-routing.sh` assertions).
4. `skills/plan/SKILL.md` — tier-aware draft handoff (preserving all `test/design-planner-routing.sh` assertions).
5. `skills/dispatch/SKILL.md` — tier-aware `Draft Delegation Adapter` (covers `shape`, `plan`, `codebase-design`, `domain-modeling` from one central gate), tier-aware `## Review Stages` (`T1` skip, `T2` merged 1-fix-loop, `T3` sequential Stage 1 + Stage 2 + final review), updated Prompt Templates list.
6. `skills/dispatch/merged-reviewer-prompt.md` — new `T2` merged Spec + Quality task-reviewer template (reds block, yellow-only returns PASS).
7. `skills/council/SKILL.md` — tier-aware seating (`T1` 1 reviewer with `reason=tier-limit-T1`), red-only blocking & yellow auto-deferral in `T1`/`T2`, skip captain ruling when 0 reds in `T1`/`T2`, accepted-red escalation to `T3` before fix + cumulative round 2 re-review, state preservation.
8. `skills/verify/SKILL.md` — explicit confirmation that deterministic verification and runtime cleanup never relax across `T1`/`T2`/`T3`, and `no-tests` exception applies only to `T3` `mode=nominal`.
9. `skills/land/SKILL.md` — `## Risk tier` PR body section, Part 4 backlog filing covering auto-deferred yellows alongside captain deferrals, merge-gate enforcement of `risk_tier` + same-HEAD evidence + no-tests restriction for `T1`/`T2`.
10. `README.md` — document Risk Tiers (`T1`/`T2` default/`T3`), prompt examples, concise comparison table, auto-escalation, and note that the diagram illustrates the full `T3` loop.
11. `docs/skill-model-routing.md` — clarify that Risk Tiers control dispatch frequency/ceremony without changing provider model ladders, effort ceilings, or review allowlists.
12. `test/t3-harness-alignment.sh` — keep all byte/line/lifecycle/Stage-1-and-2 checks green while verifying `T2` merged review mode and new `risk_tier` canonical state keys.
13. `test/risk-tiers.sh` — comprehensive contract and install-verification suite covering selection, defaults, escalation, drafts, task reviews, council behavior, `land`/`verify` gates, docs/README alignment, installed `merged-reviewer-prompt.md`, and `AGENTS.md` size limits.
14. Verify all existing suites (`test/*.sh`) remain 100% green without relaxing any security, routing, effort, or size gate.

---

## 9. Assumptions

- Auto-approve bypass (`auto-approve: true`) is active from the initial user prompt; no approval pauses occur.
- No changes to `providers/*.md`, `agents/*.md`, or `install.sh` are required (since `install.sh` automatically copies `AGENTS.md` -> `HARNESS.md` and `skills/dispatch/merged-reviewer-prompt.md` as part of `skills/**`; verified via `test/install.sh` and `test/risk-tiers.sh`).
- TDD remains required for behavior changes across all three tiers; mechanical tasks continue to skip `tester` red step under existing rules.
- Post-merge rollout includes pulling merged `master` in `/home/dennis/work/skills` and running `./install.sh --target all --force` (preserving existing profile and `--pm` settings) plus `./install.sh --target all --verify`.
