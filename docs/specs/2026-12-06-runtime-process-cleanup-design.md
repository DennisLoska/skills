# Design: Project-Agnostic Runtime & Process Cleanup Contract

**Date:** 2026-12-06
**Branch:** `feat/runtime-process-cleanup`
**Status:** Proposed (awaiting Gate 1 approval)

## Problem

The Oneshot Harness cleans up git state, pull-request watchers (`unwatch_pull_request`), and `oneshot-state.md` at completion, but has no binding **Runtime & Process Cleanup** gate. Completed or aborted runs can leave dangling background tasks, temporary dev/test servers, idle build daemons, virtual-device/emulator/simulator leases, open device sessions, or browser preview tabs consuming host memory, ports, and device slots.

## Goals & Constraints

1. **Strictly project-agnostic:** Express all rules in generic, host- and repo-agnostic terms (resource classes, run/worktree ownership, discovering repo-declared lifecycle/teardown hooks from project docs/manifests/scripts). Never hardcode project names, repository-specific script names, or single-ecosystem build/emulator commands into the harness contract.
2. **Scoped teardown only:** Clean up only resources started by or leased to the current session, worktree, or run. Explicitly forbid blanket termination commands (`pkill -f`, `killall`) and never touch unrelated host processes, system services, physical devices, or another worktree's active sessions/leases.
3. **Cover all four leak classes:**
   - Background tasks & temporary dev/test servers
   - Build daemons
   - Virtual devices (emulators/simulators), device sessions (e.g., `device_*`), & browser preview tabs (e.g., `preview_*`)
   - Verification & one-line reporting before handoff/stop
4. **Preserve async wakeup flows:** Ending a turn solely to await an authorized `watch_pull_request` or asynchronous child wakeup is NOT a completed handoff and must keep monitoring/children intact while still cleaning up finished verification resources.
5. **Respect `AGENTS.md` size limit:** `AGENTS.md` is currently 23,642 bytes and must stay strictly `< 24000` bytes (Antigravity rule-file limit enforced by `install.sh` and `test/install.sh`).
6. **Cover both completed and aborted/stopped runs:** Every path that returns control to the user — completion, non-merge finish choices, discard, or error/budget/round-3 stops — executes the final cleanup gate.

---

## Approaches Considered

### Approach A: Centralized contract in `verify`, with mandatory lifecycle bindings (Recommended)

Define the single canonical **Runtime & Process Cleanup** contract in `skills/verify/SKILL.md`. Add a compact binding bullet to `AGENTS.md` (195 bytes -> 23,837 bytes total, 163 bytes under the 24,000-byte limit) and explicit lifecycle bindings in `skills/oneshot/SKILL.md`, `skills/land/SKILL.md`, and the three resource-producing agent seats (`agents/tester.md`, `agents/implementer.md`, `agents/implementer-deep.md`). Test contracts and install propagation in `test/install.sh`.

- **Pros:** Single source of truth prevents rule drift across skills; aligns naturally with `verify`'s evidence-before-claims discipline; covers both oneshot and standalone skill runs; respects the 24,000-byte `AGENTS.md` limit without unrelated edits; no new skill or installer plumbing needed.
- **Trade-off:** Lifecycle skills and resource-producing agents reference `verify`'s canonical section rather than duplicating full prose inline.

### Approach B: Duplicate full cleanup policies across `verify`, `oneshot`, and `land`

Embed separate cleanup checklists independently inside each skill.

- **Pros:** Zero cross-skill references.
- **Cons:** High drift risk for ownership boundaries, retention exceptions, and failure handling across completion vs. abort paths; harder to maintain and test consistently.

### Approach C: Introduce a new `runtime-cleanup` skill

Create a standalone skill invoked by `verify`, `oneshot`, and `land`.

- **Pros:** Dedicated entry point if cleanup ever grew into a complex runtime supervisor.
- **Cons:** Adds a new skill surface, installer manifest entries, and invocation overhead for what is fundamentally a verification/handoff gate (YAGNI).

**Decision:** **Approach A.**

---

## Architecture & File Ownership

| File | Responsibility |
| --- | --- |
| `AGENTS.md` | Single compact binding bullet under **Context Hygiene and Subagent Routing** (~195 bytes; keeps file `< 24000` bytes). |
| `skills/verify/SKILL.md` | Canonical **Runtime & Process Cleanup** contract (ownership, 4 leak classes, verification gate, final cleanup gate, failure/`BLOCKED` handling, async-wait distinction, `Runtime cleanup:` summary format) + **Pipeline Integration** and **Red Flags** updates. |
| `skills/oneshot/SKILL.md` | Lifecycle bindings in **Phase 4: VERIFY**, **Phase 6.5: MAKE-CI-GREEN** (async wait vs. finished verification), **Phase 7: FINISH** (before completion memory & state removal), **State Artifact** (`runtime_resource:` / `runtime_cleanup:` preservation), **Error Handling** (all stop/abort paths), and **Red Flags**. |
| `skills/land/SKILL.md` | Bindings in **Part 2 - Finish options** (Merge PR, Keep PR open, Keep branch, Discard, auto-approve), **Part 3 - Next-feature handoff** (after `unwatch_pull_request` and **before** checkout/detach/worktree removal), and **Rules**. |
| `agents/tester.md`, `agents/implementer.md`, `agents/implementer-deep.md` | Short operational instruction directing resource-producing seats to follow `verify`'s Runtime & Process Cleanup contract before returning (including on task failure) and report cleanup evidence plus any remaining owned handles to the driver. |
| `test/install.sh` | Section-bounded contract assertions, project-agnosticism guardrails, isolated installer propagation checks (installed `HARNESS.md`, skills, agent contracts), and existing `< 24000`-byte `AGENTS.md` check. |

No new skill, runtime daemon, provider profile changes, `install.sh` logic changes, glossary, or ADR are needed.

---

## Detailed Design

### 1. Harness-Wide Binding (`AGENTS.md`)

Add one bullet under `## Context Hygiene and Subagent Routing`:

```markdown
- Runtime cleanup: follow `verify`'s Runtime & Process Cleanup contract at verification exit and every finish/stop (`oneshot`/`land`); release only run-owned resources, never unrelated services.
```

Projected size: `23,642 + 195 = 23,837` bytes (`163` bytes below the `24,000`-byte limit).

### 2. Canonical Contract (`skills/verify/SKILL.md`)

Add `## Runtime & Process Cleanup` immediately after `## The Gate Function` (before `## Common Failures`):

#### Ownership & Scope Rules
- Before launching or acquiring a runtime resource, establish ownership by the current session, worktree, or run and identify a scoped teardown or release mechanism.
- Record sufficient identity to stop, release, and verify the resource (task handles, process identities, daemon instances, lease identifiers, device session identifiers, browser tab identifiers).
- Discover project-native lifecycle and teardown hooks from target-repository documentation, manifests, scripts, or build-tool configuration. Never assume a fixed OS, language, framework, or build tool.
- Delegated seats own cleanup of resources they acquire; the driver owns final reconciliation and the final cleanup gate.
- **Never** kill unrelated processes, system services, physical devices, or another worktree's/session's active resources or leases. Blanket kills (`pkill -f`, `killall`) are forbidden.
- If ownership cannot be positively established, do not terminate the resource; report the uncertainty as a cleanup blocker.
- Prefer graceful shutdown/release. If graceful teardown fails, use only permitted, targeted escalation against a positively identified run-owned resource. A failing cleanup hook never authorizes broader termination, and a project-documented command never overrides the ownership boundary.

#### Four Leak Classes

| Resource class | Binding behavior |
| --- | --- |
| **Background tasks & dev/test servers** | Stop run-owned background tasks, file watchers, and temporary dev/test servers via their recorded task handles or scoped process identities, then verify termination. |
| **Build daemons** | Prefer non-daemon or one-shot build invocations in non-interactive runs when supported by the project's build tool. When a daemonized build ran for this session/worktree, execute its scoped project-native stop/shutdown command and verify shutdown. Never stop an unrelated or shared daemon serving another active run. |
| **Virtual devices, device sessions & browser preview tabs** | Release run-owned virtual-device/emulator/simulator leases via repo-declared release/cleanup hooks when present. Close device sessions (such as `device_*` sessions) and browser preview tabs (such as `preview_*` tabs) opened by this run using their owning session/tab mechanism. Leave physical devices, unrelated sessions, and pre-existing tabs untouched. |
| **Verification & one-line reporting** | Confirm via scoped status checks that no unretained run-owned background tasks, temporary servers, build daemons, virtual-device leases, device sessions, or preview tabs remain, and emit a one-line `Runtime cleanup:` report in the finish/stop summary. |

Explicit user retention: a device session or browser preview tab may remain open only when the user explicitly asked to keep it open. Record the retention in the `Runtime cleanup:` line; do not keep an underlying lease unless required for that explicitly retained session.

#### Two Gates

1. **Verification exit gate** (before leaving `verify` or Phase 4, on both pass and fail):
   - Stop verification-only dev/test servers and background tasks.
   - Stop applicable run-owned build daemons started for verification.
   - Release verification-only virtual-device leases and close verification-only device sessions and preview tabs (subject to explicit user retention).
   - Verify termination/release via scoped status checks and record cleanup evidence.
   - Do not advance past a passing verification gate while required cleanup is unverified.

2. **Final cleanup gate** (before any completed or stopped run returns control to the user):
   - Reconcile run resource inventory and delegated-agent cleanup receipts.
   - Stop/release all remaining run-owned resources (except explicitly retained device sessions or preview tabs).
   - Verify no unretained run-owned resources remain active (idempotent when already clean).
   - Include a concise one-line confirmation in the finish or stop summary:
     - Clean: `Runtime cleanup: none active.` or `Runtime cleanup: stopped 1 temporary server and 1 build daemon; released 1 virtual-device lease.`
     - Retained exception: `Runtime cleanup: released all run-owned resources except 1 preview tab explicitly retained by user.`
     - Failure: `Runtime cleanup: BLOCKED - <specific resource and verification failure>.`

#### Failure Handling
- If a run-owned resource cannot be stopped/released or its release cannot be verified: preserve its ownership record and failure evidence, emit `Runtime cleanup: BLOCKED - ...`, do NOT widen teardown scope, do NOT silently claim clean, and do NOT mark the run complete, finalize a workspace handoff, or remove resumable `oneshot-state.md`.
- Functional test PASS remains valid as test evidence; runtime cleanup failure is a separate handoff blocker.

#### Asynchronous Waiting Distinction
- Ending a turn solely to await an authorized `watch_pull_request` or asynchronous child wakeup is NOT a completed handoff. Keep active PR monitoring and running children intact while still completing verification-exit cleanup for any already-finished verification step. Apply the final cleanup gate when the run actually completes or stops.

### 3. Lifecycle Wiring

- **`skills/oneshot/SKILL.md`**:
  - **Phase 4: VERIFY**: Require `tester` (and driver) to complete `verify`'s verification-exit cleanup gate on both pass and fail and confirm cleanup evidence before exiting Phase 4; unresolved cleanup blocks progression.
  - **Phase 6.5: MAKE-CI-GREEN**: Require verification-exit cleanup for completed local CI verification runs before yielding to `watch_pull_request`; preserve `watch_pull_request` and active children across async waits.
  - **Phase 7: FINISH**: Require `verify`'s final cleanup gate across every finish choice before recording completion memory, removing `oneshot-state.md`, and returning control; an authorized merge awaiting checks/reviews remains an async wait (not completion).
  - **State Artifact**: Add `runtime_resource:` and `runtime_cleanup:` to the preserved lossless keys so interrupted/blocked runs can reconcile outstanding run-owned resources safely on resume (never trusting stale PIDs or releasing reassigned resources).
  - **Error Handling**: Add binding rule above the table requiring every stop/abort path returning control to the user (round-3 FAIL, unfixable debug stop, budget stop, user interrupt, unrecoverable error) to run `verify`'s final cleanup gate (canceling active resource-producing children via `task_cancel` first where appropriate), preserve resumable state, and emit the `Runtime cleanup:` line.
  - **Red Flags**: Forbid claiming finish/handoff with unverified run-owned resources or blanket-killing host processes.

- **`skills/land/SKILL.md`**:
  - **Part 2 - Finish options**: Require `verify`'s final cleanup gate before reporting completion or stopping on all four choices (Merge PR -> before Part 3 handoff; Keep PR open / Keep branch -> before reporting completion; Discard -> before reporting stop and before any user-authorized destructive worktree removal; auto-approve -> same as selected option).
  - **Part 3 - Next-feature handoff**: Run `verify`'s final cleanup gate after `unwatch_pull_request` and **before** switching branches, detaching HEAD, or removing a worktree (so repo-native teardown hooks and worktree lease context are still present). Emit the `Runtime cleanup:` line in the handoff summary.
  - **Rules**: Add binding runtime-cleanup handoff rule (cleanup never authorizes destructive git branch/worktree deletion on its own).

- **Resource-producing agent contracts (`agents/tester.md`, `agents/implementer.md`, `agents/implementer-deep.md`)**:
  - Add a short operational rule (no permission-block changes): read and follow `verify`'s Runtime & Process Cleanup contract before acquiring runtime resources; prefer non-daemon/one-shot builds in non-interactive runs; tear down and verify run-owned resources no longer needed before returning (including on task failure); report cleanup evidence and any remaining owned handles to the driver.

### 4. Testing Strategy (`test/install.sh`)

Extend `test/install.sh` with a dedicated Runtime & Process Cleanup contract block (adjacent to Section 79) plus propagation assertions on existing isolated install fixtures:
1. **Source contract assertions** (section-bounded via `sed -n` / `grep`):
   - `AGENTS.md`: binding cleanup rule present; file size strictly `< 24000` bytes.
   - `skills/verify/SKILL.md`: canonical `## Runtime & Process Cleanup` section covers affirmative ownership, forbids `pkill -f`/`killall`/unrelated services, covers all 4 leak classes (background tasks/dev servers, non-daemon preference + scoped build daemon shutdown, virtual-device leases + device sessions + browser preview tabs with explicit retention rule, verification + `Runtime cleanup:` / `BLOCKED` reporting), verification-exit gate (pass & fail), final cleanup gate, and async-waiting distinction.
   - `skills/oneshot/SKILL.md`: Phase 4 verification-exit cleanup, Phase 6.5 watcher-safe distinction, Phase 7 final cleanup before completion/state removal, State Artifact preserves `runtime_resource:` and `runtime_cleanup:`, Error Handling binds stop/abort paths.
   - `skills/land/SKILL.md`: Part 2 covers all finish options + Discard, Part 3 orders final cleanup after `unwatch_pull_request` and before branch/worktree transitions.
   - `agents/tester.md`, `agents/implementer.md`, `agents/implementer-deep.md`: carry runtime cleanup ownership & reporting instruction.
   - **Project-agnosticism guardrail**: assert the Runtime & Process Cleanup sections in `AGENTS.md`, `skills/{verify,oneshot,land}/SKILL.md`, and `agents/{tester,implementer,implementer-deep}.md` contain no project-specific names or hardcoded single-ecosystem commands (`Lothendil`, `gradlew`, `emu:release`, `emu:reap`).
2. **Installation propagation assertions** (reusing existing isolated target fixtures):
   - Installed `HARNESS.md`, `skills/{verify,oneshot,land}/SKILL.md`, and `agents/{tester,implementer,implementer-deep}.md` preserve the cleanup contract, and installed Antigravity rule output stays `< 24000` bytes.

---

## Assumptions & Risks

- **Abrupt crashes / power loss:** A markdown harness cannot intercept `SIGKILL` or host crashes; controlled exits and resume reconciliation (`runtime_resource:`) mitigate orphaned state.
- **Shared build daemons:** If a toolchain lacks a run-scoped daemon shutdown and a daemon may be shared with another active session, the contract favors non-daemon invocation and requires reporting `BLOCKED` rather than disrupting unrelated runs.
- **Host tool variance:** Device/preview close commands vary across hosts; the contract mandates using the owning session/tab mechanism (with `device_*` and `preview_*` as examples) without hardcoding unavailable tool names.
- **Post-landing operational refresh:** Refreshing installed provider roots via `./install.sh --target all` is an operational handoff step after landing, not embedded as a repo contract rule.
