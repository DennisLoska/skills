# Skill and model routing

The repository has exactly 12 skills. Skills define workflows, not standalone model assignments. The driver stays in its current session when a skill is invoked; the `driver` advisory row does not automatically switch it. Delegated roles resolve explicit rungs from the active `PROVIDERS.md` using AGENTS.md's Dispatch Adapter. This document describes the fixed policy of all six shipped profiles and all 15 generated provider combinations; source profiles and installer validation remain the executable routing authority.

## Risk Tiers and routing

Risk Tiers control dispatch frequency and review ceremony, not provider model ladders, effort ceilings or review allowlists. T2 standard is the default for new oneshot runs. Standalone skills honor the persisted `risk_tier` inside an active oneshot run and retain T3-equivalent full rigor only outside active runs or when legacy state lacks tier keys.

- T1 fast uses driver-authored spec/plan drafts, explicitly skips task reviews, and selects one healthy configured council seat in A -> B -> optional C priority order. Remaining unselected configured seats record `reason=tier-limit-T1`.
- T2 standard delegates drafts for multi-module/interface/architectural changes, uses one merged spec and quality task review at no more than high effort, and seats the available configured council reviewers.
- T3 critical retains full configured draft delegation, sequential task review stages plus final review, and full available council review.

T1/T2 use red-only review with yellow auto-deferral and one council round while their effective tier remains below T3. Accepted council reds or unresolved FAIL escalate to T3 before fresh review. In every tier a reviewer FAIL requires a red finding, and a captain ruling runs only when a seat votes FAIL, a red survives the driver's severity check, or a previously accepted unresolved finding is re-raised. A T3 unanimous PASS with zero reds skips the ruling and auto-defers valid yellows (unless a previously accepted unresolved finding is re-raised); when a ruling runs it accepts only blocking in-scope defects. All review rounds and dispatch budgets remain cumulative; there are no new verdict modes.

The active run persists an immutable requested tier and monotonic `risk_tier`, together with escalation and audit receipts. Critical surfaces promote the tier without extra approval. The audit checks actual planned or changed behavior, not filenames alone.

Every tier preserves profile allowlists, privacy and quota gates, explicit provider options, the non-council high ceiling, the council-only xhigh exception, actual checks, same-HEAD evidence and scoped runtime cleanup. Required draft delegation that exhausts its configured ladder still stops; an intentional tier skip is not provider unavailability.

## Context-scoped effort ceiling

**Context-scoped effort ceiling:** Non-council work, including driver sessions, defaults, advisory/design work, task-reviewer, fixing and testing, must never request or inherit effort above `high`. Only runtime council reviewer-a/b/c seats and fresh captain rulings may use profile-configured `xhigh`; council is the only skill permitting above high, with maximum `xhigh`. `max`, `ultra`, `ultrathink`, `ultracode`, and equivalent higher levels are forbidden everywhere. Verify provider capabilities before dispatch; use explicit provider-native options from `PROVIDERS.md`. Models without `xhigh` support use explicit `high` in council. Unknown/unsafe defaults require an explicit safe option or an unreachable rung; non-council defaults must be verified at most `high`. Shared reviewer contracts do not grant task reviews the council exception. Invoking a skill never changes the driver session or its ceiling.

Non-council work uses explicit provider-native options at `low`, `medium`, or `high`; council seats/rulings alone may use configured `xhigh`. A `-` default or omitted option is usable only when the effective default is verified at most `high`; otherwise explicitly set `high` or mark the rung unreachable. A native pin or inherited session setting is subject to the same check. Changing to a deeper model/seat never raises this ceiling.

## Roles in every shipped policy

| Role | Primary model and provider | Effort / routing notes |
| --- | --- | --- |
| `driver` (advisory) | Gemini 4 Neon (`gemini-4-neon`), Antigravity | `thought_level=medium`; fallback GPT 6.3 Astra (`gpt-6.3-astra`), Codex `reasoningEffort=medium`; last-resort Opus 5.6 (`claude-opus-5-6`), Claude Code `effort=medium`; stays in-session. |
| `designer` (optional ad-hoc) | Opus 5.6 (`claude-opus-5-6`), Claude Code | Read-only design draft, `effort=high`; fallback GPT 6.3 Astra/Codex `reasoningEffort=high`; last-resort Gemini 4 Neon (`gemini-4-neon`)/Antigravity `thought_level=high`. |
| `planner` (optional ad-hoc) | Opus 5.6, Claude Code | Read-only implementation-plan draft, `effort=high`; fallback GPT 6.3 Astra/Codex `high`; last-resort Gemini 4 Neon/Antigravity `high`. |
| `scout` | Deepseek V4.1 Flash (`opencode-go/deepseek-v4.1-flash`), OpenCode Go | `variant=low`; fallback GPT6 Luna (`gpt-6-luna`, `low`); terminal Gemini Helium (`gemini-helium`, Antigravity `thought_level=low`). |
| `implementer` | Gemini 4 Neon (`gemini-4-neon`), Antigravity | `thought_level=high`; Sonnet 5.6 (`claude-sonnet-5-6`) fallback on Claude Code (`effort=high`); terminal GPT 6.3 Astra (`gpt-6.3-astra`) on Codex (`reasoningEffort=high`). |
| `implementer-deep` | Opus 5.6 (`claude-opus-5-6`), Claude Code | `effort=high`; GPT 6.3 Astra (`gpt-6.3-astra`) fallback on Codex (`reasoningEffort=high`); terminal Gemini 4 Neon (`gemini-4-neon`) on Antigravity (`thought_level=high`). |
| `tester` | Deepseek V4.1 Flash, OpenCode Go | `variant=medium`; fallback GPT6 Luna (`medium`); terminal Gemini Helium (`thought_level=medium`). |
| `patch` | Deepseek V4.1 Flash, OpenCode Go | `variant=medium`; fallback GPT6 Luna (`medium`); terminal Gemini Helium (`thought_level=medium`); 1-2 file edits without test runs. |
| `task-reviewer` (ad-hoc) | Gemini 4 Neon (`gemini-4-neon`), Antigravity | `thought_level=medium`; fallback Sonnet 5.6 (`claude-sonnet-5-6`, Claude Code `effort=medium`), last-resort GPT 6.3 Astra (`gpt-6.3-astra`, Codex `reasoningEffort=medium`). T2 merged wave/milestone reviews and T3 sequential/final wave reviews use this role; T1 skips task review. |
| `reviewer-a` (preferred captain) | Opus 5.6, Claude Code | `effort=xhigh`; strict ladder Opus 5.6, then GPT 6.3 Astra (`gpt-6.3-astra`, Codex `reasoningEffort=xhigh`), then backups in ascending `order` (captain ladder precedence, never load-balanced); review backups only from the closed review set below. |
| `reviewer-b` | Gemini 4 Neon, Antigravity | `thought_level=xhigh`; fallback GPT 6.3 Astra (`reasoningEffort=xhigh`); balanced seat fallback with active-model distinctness check; review backups only from the closed review set below. |
| Captain ruling | Current healthy captain's model/rung | Fresh read-only council dispatch, captain rung effort (at most xhigh). |
| `design` (T3 transport role) | `designer`/`planner` profile rungs | Includes design-it-twice alternatives on designer rungs; distinct families where reachable. Legacy alternatives use deep/implementation rungs only when designer is absent. |
| `compaction` / summary (advisory) | Gemini Helium (`gemini-helium`), Antigravity | `thought_level=low`; fallback GPT6 Luna (`gpt-6-luna`), Codex `reasoningEffort=low`. Never training-enabled routing. |

Shipped profiles configure two council seats (`reviewer-a` and `reviewer-b`); custom profiles may optionally configure `reviewer-c` when mentioned with a validated primary. Gemini Helium uses explicit Antigravity `thought_level` (`low` for scout/compaction, `medium` for tester/patch); GPT6 Luna uses Codex `reasoningEffort`. Both are at most high. Profiles carry the actual options, not skill text.

## All 12 skills

The recommended driver is Gemini 4 Neon (`medium`), falling back to GPT 6.3 Astra (`medium`), then Opus 5.6 (`medium`). When the effective Risk Tier calls for draft delegation, design and planning drafts use Opus 5.6, GPT 6.3 Astra fallback, and Gemini 4 Neon last resort; invoking a skill keeps the driver session and its gates in place.

| Skill | In-session responsibility | Delegated seats/roles and primary models |
| --- | --- | --- |
| `codebase-design` | Module/interface decisions and canonical artifacts | `scout` → Deepseek; `designer` → Opus 5.6, GPT 6.3 Astra fallback, Neon last resort; design-it-twice uses distinct reachable designer families (Opus 5.6, GPT 6.3 Astra, Neon). |
| `council` | Orchestrate review, verify findings and record verdicts | A/captain → Opus 5.6 (`xhigh`), B → Gemini 4 Neon (`xhigh`), shared fallback → GPT 6.3 Astra (`xhigh`); fresh captain rulings only on a FAIL vote, surviving red or re-raised accepted finding; accepted-finding fixers → Neon or Opus 5.6; `tester` → Deepseek. |
| `debug` | Root-cause discipline and escalation decisions | `scout` and `tester` → Deepseek for discovery and reproduction/checks; fixers → Neon, or Opus 5.6 for resistant bugs. |
| `dispatch` | Plan/task orchestration and review loop | `tester` and `patch` → Deepseek; `implementer` → Neon; deep → Opus 5.6; `task-reviewer` → Gemini 4 Neon (`medium`, Sonnet 5.6 then GPT 6.3 Astra). |
| `domain-modeling` | Glossary/ADR decisions and domain terminology | `scout` → Deepseek when discovery needs delegation; substantive draft via `designer` → Opus 5.6, GPT 6.3 Astra fallback, Neon last resort. |
| `land` | Branch/PR/merge decisions and backlog handoff | No dedicated landing model; uses `tester` → Deepseek; verification, council, and CI use their owning skills. |
| `make-ci-green` | Monitor checks, assess findings, orchestrate fixes | `tester` → Deepseek for logs/reruns; fixers → Neon or Opus 5.6; `patch` is not a test-running fixer. |
| `oneshot` | Full controller pipeline in the driver session | Driver invokes all workflow roles via owning skills; no whole-pipeline child or standalone oneshot model. |
| `plan` | Approve/apply decomposition of approved requirements | `scout` → Deepseek for discovery; `planner` → Opus 5.6, GPT 6.3 Astra fallback, Neon last resort for draft only; execution belongs to `dispatch`. |
| `shape` | Intent/conversation, design approval and spec artifact | `scout` → Deepseek; `designer` → Opus 5.6, GPT 6.3 Astra fallback, Neon last resort for design draft; includes domain/module guidance or design-it-twice alternatives without duplicate drafts. |
| `tdd` | Red/green/refactor discipline applied by the current worker | Under dispatch: `tester` → Deepseek for red; `implementer` → Neon or deep → Opus 5.6 for green/refactor. No independent TDD model. |
| `verify` | Evidence-before-assertions gate | `tester` → Deepseek for suites/scripts/checks; failures route through `debug` and implementation seats. |

## Draft execution and legacy compatibility

`designer` and `planner` have no native agent files. The owning skills execute the Draft Delegation Adapter in `dispatch/SKILL.md`: both logical roles map to T3 `delegate_task` role `design`, with explicit profile options and `Rung:` only. Native dispatch uses general-purpose workers (OpenCode general task, Claude general-purpose, Codex explicit model/effort). Workers are repository-read-only, returning draft text and decisions with no commits, edits, execution or children. A worker already on a draft brief drafts directly, never recursively invokes its skill or re-dispatches.

The driver owns user conversation, approvals, canonical document application/self-review, commits and phase advancement. Oneshot invokes shape and plan once each; they own the draft handoffs. Domain/module guidance for the same draft is included in that brief, not duplicated. Draft-only authors are not automatically code authors; actual implementation authors are recorded for audit only.

Eight dispatched roles are required. Designer, planner and reviewer-c each require a primary iff mentioned, with ordinary rung/effort validation. A policy-directed inline draft (T1 or non-complex T2) uses the driver even when the optional role is configured; it is not a routing failure. Profiles without the optional roles retain driver drafting and the legacy deep/implementation family ladder for design-it-twice. When the tier requires delegation and the role is present, use only its profile ladder and explicitly named backups, never generic `*` backups or implementation siblings; exhaustion/unreachability stops rather than falling back to driver drafting. All privacy, quotas and at-most-high rules apply. Every shipped/generated profile has Opus 5.6 primary, GPT 6.3 Astra fallback, and Gemini 4 Neon last-resort for `designer` and `planner`, with no other backup.

## Closed review set and availability

Shipped council review uses **only Opus 5.6 (`claude-opus-5-6`), GPT 6.3 Astra (`gpt-6.3-astra`), and Gemini 4 Neon (`gemini-4-neon`)** across council ladders, council backups, captain rulings and single-provider recovery (at `xhigh`). Shipped wave/milestone `task-reviewer` uses **only Gemini 4 Neon (`gemini-4-neon`), Sonnet 5.6 (`claude-sonnet-5-6`), and GPT 6.3 Astra (`gpt-6.3-astra`)** at `medium`. The council exception never covers task review, fixers, testing or the driver. Helium, Luna, and Deepseek have no shipped review route, and `gpt-6.*-sol` is completely retired from all roles.

The same model may author and review. Only simultaneously active council models must remain distinct. Authorship never filters review eligibility or transfers captaincy.

Seats A and B share GPT 6.3 Astra as fallback, and active-model distinctness prevents Astra from occupying both seats concurrently. Astra-only, Opus-only, and Neon-only availability each run in `mode=single` and may review their own code and proceed alone; OpenCode-only records `SKIPPED`/`unavailable`. Zero available members records SKIPPED; never widen the council allowlist.

Two healthy seats are nominal with two configured seats (2/2 PASS) and degraded with three configured seats (2/2 PASS after losing one seat). Three healthy configured seats use nominal with >= 2/3 PASS and resolved dissent. An unconfigured C seat creates no dispatch, skip record, or budget cost.

Task reviews use configured task-reviewer ladders/backups without authorship exclusions. Record unavailable task reviews as skipped and proceed with green verification; actual findings remain required.

Council tries the configured members required by the effective tier, then quota/reachability fallbacks. T1 intentionally caps seating at one healthy configured reviewer; T2/T3 try all available configured members. One available reviewer may PASS regardless of provider count, inside or outside oneshot. The sole reviewer is captain and returns a real final `reviewer_vote: PASS|FAIL reviewer=<provider/model> head=<sha>` after fresh rulings. Single verdict: `council_verdict: PASS|FAIL round=<n> mode=single reviewer=<provider/model> head=<sha>`. Zero reviewers records `council_verdict: SKIPPED round=<n> mode=unavailable head=<sha>` with all configured attempts/skips and reasons, never PASS. Land accepts this skipped review with green actual verification and matching local/remote HEAD via `--match-head-commit`; no no-tests waiver for single/unavailable. Actual review FAIL and unresolved accepted findings still block. Authorship is audit-only; active model distinctness, allowlists, privacy, effort limits and three-round caps remain.

## Provider selection and portability

`--providers` retains and refreshes the canonical selected connection list. It preserves fixed provider paths and shared quota pools: Opus 5.6 and Sonnet 5.6 use Claude Code and share `claude-code`; Gemini 4 Neon and Gemini Helium use Antigravity and share `antigravity-gemini`; GPT 6.3 Astra and GPT6 Luna use Codex on `codex`; Deepseek uses OpenCode Go on `opencode-go`. Obsolete ledger entries expire normally. No provider instance aliases are invented. All profiles retain cross-provider roles, including Deepseek scout on OpenCode even when OpenCode was not selected. Selection does not filter policy or replace missing models.

Standalone Antigravity can reach `implementer-deep` via Gemini 4 Neon's last-resort rung. Standalone Codex can reach `task-reviewer` via GPT 6.3 Astra's last-resort rung. Standalone Claude Code uses Opus 5.6 for deep work and Sonnet 5.6 for `implementer` and `task-reviewer` fallback. OpenCode retains `scout`/`tester`/`patch` native pins and has no configured council models. Unavailable paths demote under the adapter; unavailable exact draft ladders stop. Unavailable reviewers are skipped; one available reviewer proceeds, zero records SKIPPED. `--profile`, `--profile-file`, and `--providers` remain mutually exclusive; custom legacy profiles may omit draft roles.

Operational migration: refreshing a shipped profile adopts the fixed ladders above. For scout, tester, patch and both implementation seats, an explicit last-resort is terminal: ineligibility or routing failure stops the original role without terminal alternates, sibling hand-off or any backup rows; a transient retries once. Primary/fallback keep same-model alternates. Task failures keep fix/debug caps. Shipped backups are review-only. Custom profiles without explicit operational last-resort retain legacy sibling/backup routing. Operational terminal failures still stop the original role on standalone hosts; provider selection does not replace models or guarantee a complete pipeline. Review, design and planner policy is unchanged.
