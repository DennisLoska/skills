# Design: 5.6 Model Refresh, Gemini Helium, and Two-Seat Council

## Purpose

Refresh the cybernetic SDLC `oneshot` harness across all six shipped provider profiles (`quad`, `tri`, `antigravity`, `claude`, `codex`, `opencode-go`) and supporting contracts/tests to:

1. Completely remove Claude Fable (`claude-fable-5-2`, `claude-fable` quota pool, Fable references) and Gemini 4 Hydrogen (`gemini-4-hydrogen`) from all active configuration, docs, harness text, and active tests.
2. Upgrade Claude Opus 5.5 to **Claude Opus 5.6** (`claude-opus-5-6`), add **Claude Sonnet 5.6** (`claude-sonnet-5-6`), and replace Gemini 4 Hydrogen with **Gemini Helium** (`gemini-helium`).
3. Reorder `implementer-deep` to **Opus 5.6 → GPT-6.3 Astra → Gemini 4 Neon** and `implementer` to **Gemini 4 Neon → Sonnet 5.6 → GPT-6.3 Astra** (Option 1).
4. Move the shipped review council to a **two-seat council** (`reviewer-a` = Opus 5.6, `reviewer-b` = Gemini 4 Neon, with GPT-6.3 Astra as fallback on either seat) while retaining backward-compatible optional `reviewer-c` support for custom three-seat profiles.
5. Align the Antigravity effort option key in active profiles and tests from `thinking_level` to `thought_level` to match live T3 Code `orchestrator_capabilities` (and `test/scheduled-tasks.sh`).

Historical files in `docs/specs/` and `docs/plans/` are out of scope and remain untouched. Post-merge Flux reinstall runs in Phase 7 after GitHub PR merge.

## Approaches Considered

| Decision | Options | Choice & Trade-off |
| --- | --- | --- |
| **Council seating (`reviewer-c`)** | (A) Make `reviewer-c` optional in `install.sh` (known dispatched role, primary required iff mentioned); (B) Retire `reviewer-c` and delete `agents/reviewer-c.md`; (C) Keep 3 required seats. | **Choose (A).** Shipped profiles configure 2 seats (`reviewer-a`, `reviewer-b`); custom 3-seat profiles continue to validate, render, and run without migration breakage. |
| **`task-reviewer` ladder** | (A) `Opus 5.6 → Astra → Neon`; (B) `Opus 5.6 → Neon → Astra`; (C) `Opus 5.6 → Sonnet 5.6 → Neon`. | **Choose (A).** Three independent quota pools (`claude-code`, `codex`, `antigravity-gemini`), matches `implementer-deep` priority, avoids colliding with `implementer`'s primary Antigravity pool on first fallback, and keeps `task-reviewer`'s closed review set identical to council's `{Opus 5.6, Astra, Neon}`. Also restores standalone Codex `task-reviewer` reachability. |
| **Operational fallback order (`scout`/`tester`/`patch`)** | (A) `DeepSeek Flash → GPT-6 Luna → Gemini Helium`; (B) `DeepSeek Flash → Gemini Helium → GPT-6 Luna`. | **Choose (A).** Preserves existing provider economics (offloading fallback traffic to Codex before touching Antigravity's shared `antigravity-gemini` pool used by `driver`, `implementer`, and `reviewer-b`) while replacing the retired model cleanly. |
| **Antigravity effort option key** | (A) Update `thinking_level` → `thought_level` across active profiles/docs/tests now; (B) Leave `thinking_level` for a separate PR. | **Choose (A).** Live `orchestrator_capabilities` exposes `thought_level` on `gemini-4-neon` and `gemini-helium` (`gemini-helium` also omits a default, requiring an explicit option). Fixing it now prevents `delegate_task` option rejections on newly shipped routes. |

## Target Provider Configuration

All six shipped profiles (`providers/{quad,tri,antigravity,claude,codex,opencode-go}.md`) remain byte-identical below line 1 (`# <Name> provider profile`).

### Role Distribution

| role | rung | provider | model | effort | family | privacy |
| --- | --- | --- | --- | --- | --- | --- |
| driver | primary | antigravity | gemini-4-neon | thought_level=high | google | ok |
| driver | fallback | codex | gpt-6.3-astra | reasoningEffort=high | openai | ok |
| driver | last-resort | claudeAgent | claude-opus-5-6 | effort=high | anthropic | ok |
| designer | primary | claudeAgent | claude-opus-5-6 | effort=high | anthropic | ok |
| designer | fallback | codex | gpt-6.3-astra | reasoningEffort=high | openai | ok |
| designer | last-resort | antigravity | gemini-4-neon | thought_level=high | google | ok |
| planner | primary | claudeAgent | claude-opus-5-6 | effort=high | anthropic | ok |
| planner | fallback | codex | gpt-6.3-astra | reasoningEffort=high | openai | ok |
| planner | last-resort | antigravity | gemini-4-neon | thought_level=high | google | ok |
| scout | primary | opencode | opencode-go/deepseek-v4.1-flash | variant=high | deepseek | ok |
| scout | fallback | codex | gpt-6-luna | reasoningEffort=low | openai | ok |
| scout | last-resort | antigravity | gemini-helium | thought_level=low | google | ok |
| implementer | primary | antigravity | gemini-4-neon | thought_level=high | google | ok |
| implementer | fallback | claudeAgent | claude-sonnet-5-6 | effort=high | anthropic | ok |
| implementer | last-resort | codex | gpt-6.3-astra | reasoningEffort=high | openai | ok |
| implementer-deep | primary | claudeAgent | claude-opus-5-6 | effort=high | anthropic | ok |
| implementer-deep | fallback | codex | gpt-6.3-astra | reasoningEffort=high | openai | ok |
| implementer-deep | last-resort | antigravity | gemini-4-neon | thought_level=high | google | ok |
| tester | primary | opencode | opencode-go/deepseek-v4.1-flash | variant=high | deepseek | ok |
| tester | fallback | codex | gpt-6-luna | reasoningEffort=medium | openai | ok |
| tester | last-resort | antigravity | gemini-helium | thought_level=medium | google | ok |
| patch | primary | opencode | opencode-go/deepseek-v4.1-flash | variant=high | deepseek | ok |
| patch | fallback | codex | gpt-6-luna | reasoningEffort=medium | openai | ok |
| patch | last-resort | antigravity | gemini-helium | thought_level=medium | google | ok |
| task-reviewer | primary | claudeAgent | claude-opus-5-6 | effort=high | anthropic | ok |
| task-reviewer | fallback | codex | gpt-6.3-astra | reasoningEffort=high | openai | ok |
| task-reviewer | last-resort | antigravity | gemini-4-neon | thought_level=high | google | ok |
| reviewer-a | primary | claudeAgent | claude-opus-5-6 | effort=xhigh | anthropic | ok |
| reviewer-a | fallback | codex | gpt-6.3-astra | reasoningEffort=xhigh | openai | ok |
| reviewer-b | primary | antigravity | gemini-4-neon | thought_level=xhigh | google | ok |
| reviewer-b | fallback | codex | gpt-6.3-astra | reasoningEffort=xhigh | openai | ok |
| compaction | primary | antigravity | gemini-helium | thought_level=low | google | ok |
| compaction | fallback | codex | gpt-6-luna | reasoningEffort=low | openai | ok |

### Quota Pools

| pool | provider | models | window | soft-cap | reserve |
| --- | --- | --- | --- | --- | --- |
| opencode-go | opencode | * | 5h | - | - |
| claude-code | claudeAgent | * | 5h | - | - |
| antigravity-gemini | antigravity | gemini-* | 5h | - | - |
| codex | codex | * | 5h | - | - |

`claude-opus-5-6` and `claude-sonnet-5-6` share `claude-code`; `gemini-4-neon` and `gemini-helium` share `antigravity-gemini`.

### Backup Ladder (Review-Only)

| order | roles | provider | model | effort | family | privacy |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | task-reviewer | claudeAgent | claude-opus-5-6 | effort=high | anthropic | ok |
| 2 | task-reviewer | codex | gpt-6.3-astra | reasoningEffort=high | openai | ok |
| 3 | task-reviewer | antigravity | gemini-4-neon | thought_level=high | google | ok |
| 4 | reviewer-a | claudeAgent | claude-opus-5-6 | effort=xhigh | anthropic | ok |
| 5 | reviewer-a,reviewer-b | codex | gpt-6.3-astra | reasoningEffort=xhigh | openai | ok |
| 6 | reviewer-b | antigravity | gemini-4-neon | thought_level=xhigh | google | ok |

### Single-Provider Review

| provider | model | effort | family | privacy |
| --- | --- | --- | --- | --- |
| claudeAgent | claude-opus-5-6 | effort=xhigh | anthropic | ok |
| codex | gpt-6.3-astra | reasoningEffort=xhigh | openai | ok |
| antigravity | gemini-4-neon | thought_level=xhigh | google | ok |

Closed review allowlist: `{claude-opus-5-6, gpt-6.3-astra, gemini-4-neon}` at `<= xhigh` for council and `<= high` for `task-reviewer`. `claude-sonnet-5-6`, `gemini-helium`, `gpt-6-luna`, and `opencode-go/deepseek-v4.1-flash` are never review-eligible.

## Architecture & Contract Changes

### 1. Council Verdict Semantics (2-Seat Default + Optional 3-Seat)

A **configured seat** is any council role (`reviewer-a`, `reviewer-b`, optional `reviewer-c`) with a validated primary in the active profile.

| Configured seats | Healthy seats | Mode | PASS condition |
| --- | --- | --- | --- |
| 2 | 2 | `nominal` | 2/2 PASS, zero unresolved accepted findings, green tests (or T3-only `no-tests` exception) |
| 3 | 3 | `nominal` | ≥2/3 PASS with dissenting FAIL resolved via `defer`/`reject`, zero unresolved accepted findings, green tests (or T3-only `no-tests` exception) |
| 3 | 2 | `degraded` | 2/2 PASS (one of three configured seats lost), zero unresolved accepted findings, green tests |
| 2 or 3 | 1 | `single` | Sole reviewer explicit final PASS, zero unresolved accepted findings, green actual checks (no `no-tests` exception) |
| 2 or 3 | 0 | `unavailable` | `SKIPPED` only, all configured attempts/skips recorded, green actual checks |
| 2 or 3 | ≥2 | `captain` | Captain verdict PASS overriding FAIL votes, zero unresolved accepted findings, green tests (no `no-tests` exception) |

Runtime invariants:
- `T1` selects one healthy configured seat in `A → B → C` order and records `reason=tier-limit-T1` only for other **configured** seats.
- An unconfigured optional `reviewer-c` produces no dispatch, no skip record, no availability penalty, and zero budget cost.
- `gpt-6.3-astra` may replace either `reviewer-a` or `reviewer-b` on fallback, but seat distinctness prevents occupying both concurrently (if both primaries fail and only Astra is reachable, the council runs in `mode=single`).
- Captaincy passes to the first healthy configured seat in `A → B → C` order.

### 2. Installer Validation (`install.sh`)

- Update `REQUIRED_ROLES` (line 1504) to the 8 required roles: `scout implementer implementer-deep patch tester reviewer-a reviewer-b task-reviewer`.
- Register `reviewer-c` explicitly in `known` and `dispatched` alongside `designer` and `planner` so custom 3-seat profiles remain valid and never silently skip `reviewer-c` rows.
- Require a `primary` rung for `reviewer-c` iff any row mentions `reviewer-c` (same pattern as `designer`/`planner`).
- Guard the council primary distinctness loop (lines 1663–1671) so unconfigured seats (empty `primary_model`) are skipped instead of compared against each other.
- Retain `reviewer-[abc]` `xhigh` authorization, seat tool mappings, and `agents/reviewer-c.md` (do not add `reviewer-c` to `RETIRED_RELS`).
- Keep `--verify` and `--doctor` profile-driven without requiring `reviewer-c` on 2-seat profiles.

### 3. Harness Rules, Skills, and Docs

- **`AGENTS.md`** (must stay **≤ 150 lines and ≤ 24,000 bytes**; currently 149 lines / 23,875 bytes):
  - Line 22: require eight dispatched primaries (seven seats + `task-reviewer`); `reviewer-c`, `designer`, `planner` require primary iff mentioned.
  - Line 55: replace the Fable pool example with a current pool example (e.g., an Antigravity 429 records only `antigravity-gemini`, an Opus 429 only `claude-code`).
  - Lines 107–125: define configured-seat review (2-seat default, optional `reviewer-c`) and update `nominal` (`all configured seats healthy: 2/2 or >= 2/3 PASS`) and `degraded` (`2/2 PASS after losing one of three configured seats`).
- **`skills/council/SKILL.md`**, **`skills/oneshot/SKILL.md`**, **`skills/land/SKILL.md`**, **`skills/dispatch/quality-reviewer-prompt.md`**:
  - Align seat descriptions, verdict mode definitions, `T1` skip rules, and round re-dispatch wording with configured seats (2 or 3).
- **`docs/skill-model-routing.md`** and **`docs/post-merge-rollout.md`**:
  - Update the complete role table, all 12 skills table (including `council`, `debug`, `dispatch`, `make-ci-green`, `shape`, `plan`, `codebase-design`, `domain-modeling`, `tdd`), closed review set, quota behavior, standalone host notes (note that standalone Antigravity now has `implementer-deep` via Neon last-resort and standalone Codex now has `task-reviewer` via Astra fallback!), and the Flux rollout verification checklist.

## Error Handling & Backwards Compatibility

- Shipped 2-seat profiles validate, install, refresh (`--force`), verify (`--verify`), and pass `--doctor` cleanly.
- Custom 3-seat profiles with `reviewer-c` continue to validate and run identically; a `reviewer-c` fallback without a `reviewer-c` primary fails validation before any destination writes.
- Duplicate configured council primaries still fail validation before writes.
- Existing `quota-ledger.tsv` files with historical `claude-fable` rows are harmlessly ignored by routing and expire normally without rewriting unrelated state.
- Claude 5.6 conservative safeguards (cyber/crypto/bio/LLM-pretraining redirects) are mitigated by cross-provider fallbacks (`gpt-6.3-astra` and `gemini-4-neon`) on every implementation and review ladder.

## Testing Strategy

Follow TDD (failing tests first via `tester`, then production edits via `implementer` / `implementer-deep`):

1. **`test/all-profile-policy.sh`**: Verify all six profiles are identical below line 1, match the exact new role ladders, 4 quota pools, 6 backup rows (`1..6`), 3 single-provider rows, `thought_level` on Antigravity, 2 configured council seats, and zero active retired-model references.
2. **`test/claude-provider-routing.sh`**: Verify Opus 5.6 drafting/deep/review, Sonnet 5.6 implementer fallback, shared `claude-code` pool, and absence of Fable/Hydrogen/Opus 5.5.
3. **`test/universal-routing.sh`**: Verify operational terminal ladders (`DeepSeek → Luna → Helium`), `gemini-helium` catalog ID, `thought_level`, and 2-seat + optional 3-seat distinctness/effort checks.
4. **`test/council-effort.sh`**: Verify `xhigh` permitted on `reviewer-a`/`b` and optional `reviewer-c` (and council-only backups / single-provider rows), rejected on non-council/wildcard/mixed rows, and `max`/`ultra`/`ultrathink`/`ultracode` rejected everywhere.
5. **`test/single-reviewer-council.sh`**: Verify 2-seat `nominal`, 3-seat `nominal`/`degraded`, shared Astra fallback, `single`/`unavailable` modes, captain handling, and `AGENTS.md` size limits (`≤ 150` lines, `≤ 24,000` bytes).
6. **`test/design-planner-routing.sh`**: Verify Opus 5.6 → Astra → Neon drafting ladders, optional `reviewer-c` compatibility, and 8 required roles.
7. **`test/install.sh`**: Verify 2-seat shipped installs, optional `reviewer-c` validation (pass with primary, reject fallback without primary, reject duplicate primary), refresh, `--providers` compositions, `--verify`, `--doctor`, and active-file retired-model leak scans (constructed from fragments so tests themselves do not carry prohibited literals).
8. **`test/risk-tiers.sh`**: Verify configured-seat `T1` skips, `T2`/`T3` seating, updated `docs/skill-model-routing.md` assertions across all 12 skills, and unchanged verification exceptions.
9. Run the full local test suite (`test/*.sh`) before Phase 5.

## Assumptions

- `designer`, `planner`, and `driver` last-resort replace Fable 5.2 with Opus 5.6 (same `claudeAgent` provider, stronger on every benchmark at half the cost).
- `task-reviewer` adopts `Opus 5.6 → GPT-6.3 Astra → Gemini 4 Neon` for 3-pool independence and exact alignment with the council review set.
- `scout`, `tester`, and `patch` keep `DeepSeek Flash → GPT-6 Luna → Gemini Helium` ordering to avoid shifting routine fallback volume onto Antigravity's shared Gemini pool.
- `thinking_level` is corrected to `thought_level` across active profiles, docs, and tests to match live T3 Code `orchestrator_capabilities`.
- `reviewer-c` becomes optional rather than retired so custom 3-seat profiles keep working.
