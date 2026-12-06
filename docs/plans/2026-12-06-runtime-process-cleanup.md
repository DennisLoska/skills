# Runtime & Process Cleanup Implementation Plan

> **For agentic workers:** REQUIRED SKILL: invoke the dispatch skill via the skill tool to implement this plan task-by-task. Execution is subagent-driven only: never execute inline. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Establish a project-agnostic, ownership-scoped Runtime & Process Cleanup contract that prevents runtime resources from leaking across verification exits, completed runs, stopped runs, and workspace handoffs.

**Architecture:** Define one canonical cleanup contract in `verify`. Bind the harness, `oneshot`, `land`, and resource-producing agent seats to that contract. Preserve runtime ownership and cleanup evidence in resumable pipeline state. Distinguish actual handoffs from authorized asynchronous waits.

**Tech Stack:** Markdown skill and agent contracts, existing harness installer, Bash 3.2-compatible contract tests, POSIX utilities.

**Approved design:** `docs/specs/2026-12-06-runtime-process-cleanup-design.md`

---

## Implementation constraints

- Execute the three tasks sequentially. Each extends Section 81 of `test/install.sh`, so they are not suitable for concurrent shared-checkout editing.
- Dispatch a fresh `tester` to write and confirm the red assertions for each task before dispatching its implementation seat.
- Commit each task's tests and implementation together.
- Do not modify installer logic, provider profiles, routing policy, or agent permissions.
- All new contract language must remain project-agnostic.
- Preserve existing merge, review, CI, and verification safeguards.
- The lifecycle contract must not introduce a new authorization to terminate processes, cancel unrelated tasks, or remove worktrees.
- A passing functional test suite and successful runtime cleanup are distinct requirements.
- `AGENTS.md` must remain strictly below 24,000 bytes and at or below 150 lines.

### Confirmed file-size constraints

The existing tests contain these independent limits:

| Source | Requirement |
|---|---|
| `test/t3-harness-alignment.sh:35` | No more than 150 lines |
| `test/t3-harness-alignment.sh:36` | No more than 24,576 bytes |
| `test/t3-harness-alignment.sh:37` | Strictly fewer than 24,000 bytes |
| `test/install.sh:3033` | Strictly fewer than 24,000 bytes |

The approved addition to `AGENTS.md` adds one line. Starting from the reported 142 lines and 23,642 bytes, the expected result is 143 lines and approximately 23,837 bytes. The implementation must verify the actual resulting values.

---

## Task 1: Define the canonical cleanup contract

**Seat:** `tester` → `implementer`

**Files:**

- Modify: `AGENTS.md:5-12`
- Modify: `skills/verify/SKILL.md:24-62`
- Modify: `skills/verify/SKILL.md:133-138`
- Test: `test/install.sh:3515-3517`

### Step 1: Write failing contract tests

- [ ] Dispatch `tester` to add the following block immediately before the existing final `printf 'all install tests passed ...'` in `test/install.sh`.

```bash
# 81. Runtime & Process Cleanup contract
# 81a. Canonical verification contract and harness-wide binding.
runtime_section() {
  awk -v heading="$2" '
    $0 == heading { found = 1; print; next }
    found && /^## / { exit }
    found { print }
  ' "$1"
}

runtime_require() {
  if ! grep -Fq -- "$2" <<<"$1"; then
    fail "81: $3"
  fi
}

runtime_project_agnostic() {
  if grep -Eiq 'Lothendil|gradlew|emu:release|emu:reap' <<<"$1"; then
    fail "81: $2 contains a project-specific name or command"
  fi
}

runtime_harness="$(runtime_section \
  "$ROOT/AGENTS.md" \
  '## Context Hygiene and Subagent Routing')"

runtime_require "$runtime_harness" \
  "- Runtime cleanup: follow \`verify\`'s Runtime & Process Cleanup contract at verification exit and every finish/stop (\`oneshot\`/\`land\`); release only run-owned resources, never unrelated services." \
  "harness-wide runtime cleanup binding"

[ "$(wc -c <"$ROOT/AGENTS.md")" -lt 24000 ] ||
  fail "81a: AGENTS.md remains below 24000 bytes"
[ "$(awk 'END { print NR }' "$ROOT/AGENTS.md")" -le 150 ] ||
  fail "81a: AGENTS.md remains within 150 lines"

runtime_verify="$(runtime_section \
  "$ROOT/skills/verify/SKILL.md" \
  '## Runtime & Process Cleanup')"

runtime_require "$runtime_verify" \
  'establish ownership by the current session, worktree, or run' \
  "affirmative runtime ownership"

runtime_require "$runtime_verify" \
  'identify a scoped teardown or release mechanism' \
  "teardown mechanism identified before acquisition"

runtime_require "$runtime_verify" \
  'task handles, process identities, daemon instances, lease identifiers, device session identifiers, browser tab identifiers' \
  "recorded resource identities"

runtime_require "$runtime_verify" \
  'Discover project-native lifecycle and teardown hooks' \
  "project-native teardown discovery"

runtime_require "$runtime_verify" \
  'Delegated seats own cleanup of resources they acquire; the driver owns final reconciliation' \
  "delegated ownership and driver reconciliation"

runtime_require "$runtime_verify" \
  'Never** kill unrelated processes, system services, physical devices' \
  "unrelated resources protected"

runtime_require "$runtime_verify" \
  'Blanket kills (`pkill -f`, `killall`) are forbidden.' \
  "blanket termination forbidden"

runtime_require "$runtime_verify" \
  'If ownership cannot be positively established, do not terminate the resource' \
  "uncertain ownership blocks termination"

runtime_require "$runtime_verify" \
  'Prefer graceful shutdown/release.' \
  "graceful scoped shutdown preferred"

runtime_require "$runtime_verify" \
  'a project-documented command never overrides the ownership boundary' \
  "project hooks cannot override ownership"

runtime_require "$runtime_verify" \
  '**Background tasks & dev/test servers**' \
  "background tasks and servers covered"

runtime_require "$runtime_verify" \
  'Prefer non-daemon or one-shot build invocations' \
  "non-daemon build preference"

runtime_require "$runtime_verify" \
  'Never stop an unrelated or shared daemon serving another active run.' \
  "shared build daemons protected"

runtime_require "$runtime_verify" \
  '**Virtual devices, device sessions & browser preview tabs**' \
  "virtual devices and interactive sessions covered"

runtime_require "$runtime_verify" \
  'Leave physical devices, unrelated sessions, and pre-existing tabs untouched.' \
  "pre-existing tabs and unrelated devices protected"

runtime_require "$runtime_verify" \
  'only when the user explicitly asked to keep it open' \
  "explicit retention required"

runtime_require "$runtime_verify" \
  'do not keep an underlying lease unless required for that explicitly retained session' \
  "retained lease boundary"

runtime_require "$runtime_verify" \
  '**Verification & one-line reporting**' \
  "scoped status checks and reporting covered"

runtime_require "$runtime_verify" \
  '**Verification exit gate** (before leaving `verify` or Phase 4, on both pass and fail)' \
  "verification exit gate covers pass and fail"

runtime_require "$runtime_verify" \
  'Do not advance past a passing verification gate while required cleanup is unverified.' \
  "unverified cleanup blocks verification progression"

runtime_require "$runtime_verify" \
  '**Final cleanup gate** (before any completed or stopped run returns control to the user)' \
  "final cleanup gate covers completion and stops"

runtime_require "$runtime_verify" \
  'Reconcile run resource inventory and delegated-agent cleanup receipts.' \
  "final inventory reconciliation"

runtime_require "$runtime_verify" \
  'idempotent when already clean' \
  "idempotent final cleanup"

runtime_require "$runtime_verify" \
  'Runtime cleanup: none active.' \
  "clean runtime report"

runtime_require "$runtime_verify" \
  'explicitly retained by user.' \
  "retention runtime report"

runtime_require "$runtime_verify" \
  'Runtime cleanup: BLOCKED -' \
  "blocked runtime report"

runtime_require "$runtime_verify" \
  'preserve its ownership record and failure evidence' \
  "blocked resource evidence preserved"

runtime_require "$runtime_verify" \
  'do NOT mark the run complete, finalize a workspace handoff, or remove resumable `oneshot-state.md`' \
  "blocked cleanup prevents final handoff and state removal"

runtime_require "$runtime_verify" \
  'Functional test PASS remains valid as test evidence' \
  "functional verification distinct from cleanup"

runtime_require "$runtime_verify" \
  'Ending a turn solely to await an authorized `watch_pull_request` or asynchronous child wakeup is NOT a completed handoff.' \
  "authorized async waiting is not a final handoff"

runtime_require "$runtime_verify" \
  'Keep active PR monitoring and running children intact' \
  "active watcher and child retention during async wait"

runtime_verify_pipeline="$(runtime_section \
  "$ROOT/skills/verify/SKILL.md" \
  '## Pipeline Integration')"

runtime_require "$runtime_verify_pipeline" \
  'verification exit gate in Runtime & Process Cleanup' \
  "verify pipeline cleanup binding"

runtime_verify_flags="$(runtime_section \
  "$ROOT/skills/verify/SKILL.md" \
  '## Red Flags - STOP')"

runtime_require "$runtime_verify_flags" \
  'Claiming verification or handoff is complete with unverified required runtime cleanup' \
  "verify red flag for unverified cleanup"

runtime_project_agnostic "$runtime_harness" "harness cleanup binding"
runtime_project_agnostic "$runtime_verify" "canonical cleanup contract"
runtime_project_agnostic "$runtime_verify_pipeline" "verify pipeline binding"
runtime_project_agnostic "$runtime_verify_flags" "verify cleanup red flags"

pass "81a: canonical runtime cleanup contract and harness limits"
```

### Step 2: Confirm the red failure

- [ ] Have `tester` run:

```bash
bash -n test/install.sh
bash test/install.sh
```

Expected results:

- Syntax check exits `0`.
- Install suite exits `1`.
- First new failure:

```text
FAIL: 81: harness-wide runtime cleanup binding
```

The tester must leave its changes unstaged and uncommitted.

### Step 3: Add the compact harness-wide binding

- [ ] Dispatch `implementer` with the red tests and have it reproduce the expected failure before editing implementation files.

- [ ] Insert the following bullet directly after `AGENTS.md:10`, inside `## Context Hygiene and Subagent Routing`.

```markdown
- Runtime cleanup: follow `verify`'s Runtime & Process Cleanup contract at verification exit and every finish/stop (`oneshot`/`land`); release only run-owned resources, never unrelated services.
```

Do not change other `AGENTS.md` lines.

### Step 4: Add the canonical contract

- [ ] In `skills/verify/SKILL.md`, insert the following section immediately before the existing `## Common Failures` heading at original line 40.

```markdown
## Runtime & Process Cleanup

### Ownership & Scope Rules

- Before launching or acquiring a runtime resource, establish ownership by the current session, worktree, or run and identify a scoped teardown or release mechanism.
- Record sufficient identity to stop, release, and verify the resource (task handles, process identities, daemon instances, lease identifiers, device session identifiers, browser tab identifiers).
- Discover project-native lifecycle and teardown hooks from target-repository documentation, manifests, scripts, or build-tool configuration. Never assume a fixed OS, language, framework, or build tool.
- Delegated seats own cleanup of resources they acquire; the driver owns final reconciliation and the final cleanup gate.
- **Never** kill unrelated processes, system services, physical devices, or another worktree's/session's active resources or leases. Blanket kills (`pkill -f`, `killall`) are forbidden.
- If ownership cannot be positively established, do not terminate the resource; report the uncertainty as a cleanup blocker.
- Prefer graceful shutdown/release. If graceful teardown fails, use only permitted, targeted escalation against a positively identified run-owned resource. A failing cleanup hook never authorizes broader termination, and a project-documented command never overrides the ownership boundary.

### Four Leak Classes

| Resource class | Binding behavior |
| --- | --- |
| **Background tasks & dev/test servers** | Stop run-owned background tasks, file watchers, and temporary dev/test servers via their recorded task handles or scoped process identities, then verify termination. |
| **Build daemons** | Prefer non-daemon or one-shot build invocations in non-interactive runs when supported by the project's build tool. When a daemonized build ran for this session/worktree, execute its scoped project-native stop/shutdown command and verify shutdown. Never stop an unrelated or shared daemon serving another active run. |
| **Virtual devices, device sessions & browser preview tabs** | Release run-owned virtual-device/emulator/simulator leases via repo-declared release/cleanup hooks when present. Close device sessions (such as `device_*` sessions) and browser preview tabs (such as `preview_*` tabs) opened by this run using their owning session/tab mechanism. Leave physical devices, unrelated sessions, and pre-existing tabs untouched. |
| **Verification & one-line reporting** | Confirm via scoped status checks that no unretained run-owned background tasks, temporary servers, build daemons, virtual-device leases, device sessions, or preview tabs remain, and emit a one-line `Runtime cleanup:` report in the finish/stop summary. |

Explicit user retention: a device session or browser preview tab may remain open only when the user explicitly asked to keep it open. Record the retention in the `Runtime cleanup:` line; do not keep an underlying lease unless required for that explicitly retained session.

### Two Gates

1. **Verification exit gate** (before leaving `verify` or Phase 4, on both pass and fail):
   - Stop verification-only dev/test servers and background tasks.
   - Stop applicable run-owned build daemons started for verification.
   - Release verification-only virtual-device leases and close verification-only device sessions and preview tabs (subject to explicit user retention).
   - Verify termination/release via scoped status checks and record cleanup evidence.
   - Do not advance past a passing verification gate while required cleanup is unverified.

2. **Final cleanup gate** (before any completed or stopped run returns control to the user):
   - Reconcile run resource inventory and delegated-agent cleanup receipts.
   - Stop/release all remaining run-owned resources (except explicitly retained device sessions or preview tabs and any underlying lease required for their operation).
   - Verify no unretained run-owned resources remain active (idempotent when already clean).
   - Include a concise one-line confirmation in the finish or stop summary:
     - Clean: `Runtime cleanup: none active.` or `Runtime cleanup: stopped 1 temporary server and 1 build daemon; released 1 virtual-device lease.`
     - Retained exception: `Runtime cleanup: released all run-owned resources except 1 preview tab explicitly retained by user.`
     - Failure: `Runtime cleanup: BLOCKED - <specific resource and verification failure>.`

### Failure Handling

- If a run-owned resource cannot be stopped/released or its release cannot be verified: preserve its ownership record and failure evidence, emit `Runtime cleanup: BLOCKED - ...`, do NOT widen teardown scope, do NOT silently claim clean, and do NOT mark the run complete, finalize a workspace handoff, or remove resumable `oneshot-state.md`.
- Functional test PASS remains valid as test evidence; runtime cleanup failure is a separate handoff blocker.

### Asynchronous Waiting Distinction

- Ending a turn solely to await an authorized `watch_pull_request` or asynchronous child wakeup is NOT a completed handoff. Keep active PR monitoring and running children intact while still completing verification-exit cleanup for any already-finished verification step. Apply the final cleanup gate when the run actually completes or stops.

```

### Step 5: Bind verification pipeline exits and red flags

- [ ] Under `## Red Flags - STOP`, after the existing last bullet at original line 61, add:

```markdown
- Claiming verification or handoff is complete with unverified required runtime cleanup
- Terminating unrelated resources or using blanket process termination instead of scoped teardown
```

- [ ] Under `## Pipeline Integration`, after the existing first bullet at original line 135, add:

```markdown
- On every verification exit (pass or fail), complete the verification exit gate in Runtime & Process Cleanup. Require the tester's cleanup evidence and reconcile driver-owned verification resources before advancing or routing failures; unresolved cleanup is a separate blocker.
```

Use the original headings and surrounding content as edit anchors, because the canonical section insertion shifts subsequent line numbers.

### Step 6: Verify and commit

- [ ] Run:

```bash
bash -n test/install.sh
bash test/install.sh
bash test/t3-harness-alignment.sh
wc -c -l AGENTS.md
git diff --check
```

Expected results:

- All commands succeed.
- The install suite includes:

```text
ok: 81a: canonical runtime cleanup contract and harness limits
all install tests passed (... passed, 0 failed)
```

- `AGENTS.md` is at or below 150 lines and strictly below 24,000 bytes.
- `git diff --check` emits no output.

- [ ] Review the changed contract and tests:

```bash
git diff -- AGENTS.md skills/verify/SKILL.md test/install.sh
```

- [ ] Commit:

```bash
git add AGENTS.md skills/verify/SKILL.md test/install.sh
git commit -m "feat(verify): require scoped runtime cleanup"
```

---

## Task 2: Bind pipeline exits and workspace handoffs

**Seat:** `tester` → `implementer`

**Depends on:** Task 1

**Files:**

- Modify: `skills/oneshot/SKILL.md:126-134`
- Modify: `skills/oneshot/SKILL.md:147-157`
- Modify: `skills/oneshot/SKILL.md:184-205`
- Modify: `skills/oneshot/SKILL.md:207-234`
- Modify: `skills/land/SKILL.md:37-68`
- Modify: `skills/land/SKILL.md:110-119`
- Test: `test/install.sh`, Section 81, immediately after the Task 1 pass assertion

### Step 1: Write failing lifecycle tests

- [ ] Dispatch `tester` to insert the following block after Section 81a, before the final install summary.

```bash
# 81b. Oneshot and land lifecycle bindings.
runtime_oneshot="$ROOT/skills/oneshot/SKILL.md"
runtime_land="$ROOT/skills/land/SKILL.md"

runtime_phase4="$(runtime_section \
  "$runtime_oneshot" '## Phase 4: VERIFY')"

runtime_require "$runtime_phase4" \
  "Complete \`verify\`'s verification exit gate on both pass and fail" \
  "Phase 4 verification exit cleanup"

runtime_require "$runtime_phase4" \
  'require delegated cleanup evidence and reconcile driver-owned verification resources' \
  "Phase 4 reconciles delegated and driver resources"

runtime_require "$runtime_phase4" \
  'Unresolved cleanup blocks progression.' \
  "Phase 4 cleanup failure blocks progression"

runtime_phase65="$(runtime_section \
  "$runtime_oneshot" '## Phase 6.5: MAKE-CI-GREEN')"

runtime_require "$runtime_phase65" \
  "Complete \`verify\`'s verification exit gate for every finished local CI verification run" \
  "Phase 6.5 cleans finished CI verification"

runtime_require "$runtime_phase65" \
  'before yielding to `watch_pull_request`' \
  "Phase 6.5 cleanup precedes watcher wait"

runtime_require "$runtime_phase65" \
  'Keep active PR monitoring and running children intact during authorized asynchronous waits.' \
  "Phase 6.5 preserves running children and monitoring"

runtime_phase7="$(runtime_section \
  "$runtime_oneshot" '## Phase 7: FINISH')"

runtime_require "$runtime_phase7" \
  "Apply \`verify\`'s final cleanup gate to every finish choice" \
  "Phase 7 applies final gate to every choice"

runtime_require "$runtime_phase7" \
  'before any branch switch, HEAD detachment, or worktree removal' \
  "Phase 7 teardown precedes workspace transitions"

runtime_require "$runtime_phase7" \
  'Require verified final cleanup evidence before recording completion memory or removing state.' \
  "Phase 7 completion and state removal gated"

runtime_require "$runtime_phase7" \
  'An authorized merge awaiting checks or reviews is an asynchronous wait, not completion.' \
  "Phase 7 preserves pending merge wait"

runtime_require "$runtime_phase7" \
  'Runtime cleanup: BLOCKED -' \
  "Phase 7 reports cleanup blocker"

runtime_state="$(runtime_section \
  "$runtime_oneshot" '## State Artifact')"

runtime_require "$runtime_state" \
  '`runtime_resource:`' \
  "lossless runtime ownership key"

runtime_require "$runtime_state" \
  '`runtime_cleanup:`' \
  "lossless runtime cleanup evidence key"

runtime_require "$runtime_state" \
  'before acquiring resources' \
  "ownership records precede acquisition"

runtime_require "$runtime_state" \
  'never trust a stale PID or release a reassigned resource' \
  "resume revalidates resource identity"

runtime_require "$runtime_state" \
  'only after successful final cleanup and run completion' \
  "state survives blocked cleanup"

runtime_errors="$(runtime_section \
  "$runtime_oneshot" '## Error Handling')"

runtime_require "$runtime_errors" \
  'Every actual stop or abort returning control to the user' \
  "all stopped runs covered"

runtime_require "$runtime_errors" \
  'round-3 FAIL, unfixable debug stop, budget stop, user interrupt, or unrecoverable error' \
  "explicit stop paths covered"

runtime_require "$runtime_errors" \
  "must execute \`verify\`'s final cleanup gate" \
  "stop path final gate"

runtime_require "$runtime_errors" \
  'via `task_cancel` where appropriate' \
  "active resource-producing children cancelled when appropriate"

runtime_require "$runtime_errors" \
  'Preserve resumable state and emit the `Runtime cleanup:` line.' \
  "stop preserves state and reports cleanup"

runtime_require "$runtime_errors" \
  'Authorized asynchronous wakeup waits are not stops.' \
  "stop gate excludes async waits"

runtime_oneshot_flags="$(runtime_section \
  "$runtime_oneshot" '## Red Flags - Never')"

runtime_require "$runtime_oneshot_flags" \
  'Claim finish or handoff with unverified required runtime cleanup' \
  "oneshot cleanup red flag"

runtime_require "$runtime_oneshot_flags" \
  'Blanket-kill host processes or terminate resources without confirmed run ownership' \
  "oneshot scoped teardown red flag"

runtime_land2="$(runtime_section \
  "$runtime_land" '## Part 2 - Finish options (oneshot Phase 7, Gate 3)')"

runtime_require "$runtime_land2" \
  "Every actual finish or stop must pass through \`verify\`'s final cleanup gate" \
  "land finish cleanup gate"

runtime_require "$runtime_land2" \
  '`auto-approve` follows the same cleanup gate as the selected option' \
  "auto-approve does not bypass cleanup"

runtime_require "$runtime_land2" \
  'Merge PR** - Apply the merge evidence rules below' \
  "land retains merge evidence gate"

runtime_require "$runtime_land2" \
  'run the final cleanup gate before the Part 3 handoff' \
  "merge completion cleanup"

runtime_require "$runtime_land2" \
  'Keep PR open** - run the final cleanup gate before reporting completion' \
  "keep PR open cleanup"

runtime_require "$runtime_land2" \
  'Keep branch** - run the final cleanup gate before reporting completion' \
  "keep branch cleanup"

runtime_require "$runtime_land2" \
  'Discard** - run the final cleanup gate before reporting stop' \
  "discard cleanup"

runtime_require "$runtime_land2" \
  'before any explicitly authorized destructive worktree removal' \
  "discard teardown precedes authorized removal"

runtime_land3="$(runtime_section \
  "$runtime_land" '## Part 3 - Next-feature handoff')"

runtime_require "$runtime_land3" \
  "After \`unwatch_pull_request\` where applicable, run \`verify\`'s final cleanup gate before switching branches, detaching HEAD, or removing a worktree." \
  "land handoff ordering"

runtime_require "$runtime_land3" \
  'Do not transition the workspace if cleanup is blocked.' \
  "blocked cleanup prevents workspace transition"

runtime_require "$runtime_land3" \
  'Include the `Runtime cleanup:` line in the handoff summary.' \
  "handoff reports cleanup evidence"

runtime_land_rules="$(runtime_section \
  "$runtime_land" '## Rules')"

runtime_require "$runtime_land_rules" \
  "Require \`verify\`'s final cleanup gate before every completed or stopped handoff" \
  "land rules bind final cleanup"

runtime_require "$runtime_land_rules" \
  'Cleanup never authorizes destructive git branch or worktree deletion on its own.' \
  "cleanup does not grant deletion authorization"

for runtime_checked_section in \
  "$runtime_phase4" \
  "$runtime_phase65" \
  "$runtime_phase7" \
  "$runtime_state" \
  "$runtime_errors" \
  "$runtime_oneshot_flags" \
  "$runtime_land2" \
  "$runtime_land3" \
  "$runtime_land_rules"; do
  runtime_project_agnostic "$runtime_checked_section" "lifecycle cleanup binding"
done

pass "81b: runtime cleanup across pipeline exits and land handoffs"
```

### Step 2: Confirm the red failure

- [ ] Have `tester` execute:

```bash
bash -n test/install.sh
bash test/install.sh
```

Expected result:

```text
ok: 81a: canonical runtime cleanup contract and harness limits
FAIL: 81: Phase 4 verification exit cleanup
```

The install suite exits `1`, while syntax checking succeeds. Leave the failing test modifications uncommitted.

### Step 3: Bind oneshot verification and CI exits

- [ ] Dispatch `implementer` to reproduce the expected red failure and implement the following changes.

- [ ] In `skills/oneshot/SKILL.md`, replace the existing Phase 4 steps 3 and 4 at original lines 132–133:

```markdown
3. Cross-check implementation against the spec checklist.
4. Fix failures or route to `debug`. Never proceed on failures.
```

With:

```markdown
3. Complete `verify`'s verification exit gate on both pass and fail: require delegated cleanup evidence and reconcile driver-owned verification resources before leaving Phase 4. Unresolved cleanup blocks progression.
4. Cross-check implementation against the spec checklist.
5. Fix failures or route to `debug`. Never proceed on failures.
```

- [ ] In Phase 6.5, immediately after step 2 at original line 152 and before step 3, insert the following indented paragraph so existing step references remain intact.

```markdown

   Complete `verify`'s verification exit gate for every finished local CI verification run before yielding to `watch_pull_request` or advancing to council. Keep active PR monitoring and running children intact during authorized asynchronous waits. A completed verification step still requires scoped cleanup evidence; unresolved cleanup blocks progression.

```

- [ ] Replace the standalone sentence at original line 157:

```markdown
While awaiting the reactive wakeup, end the turn.
```

With:

```markdown
While awaiting the reactive wakeup, end the turn after cleanup of finished verification resources; the final cleanup gate applies only when the run actually completes or stops.
```

### Step 4: Bind Phase 7 final cleanup and resumable state

- [ ] In Phase 7, immediately after the existing T3 Code finish lifecycle paragraph at original line 190, insert:

```markdown
Apply `verify`'s final cleanup gate to every finish choice before reporting completion or a stop. Reconcile driver-owned resources and delegated cleanup receipts while the worktree and project-native teardown hooks are still available, before any branch switch, HEAD detachment, or worktree removal. An authorized merge awaiting checks or reviews is an asynchronous wait, not completion. Preserve monitoring and active children while waiting; clean up finished verification resources without finalizing the run.
```

- [ ] Replace the existing Phase 7 step 4 at original line 195:

```markdown
4. Record it with the memory tool: mode "add", content "oneshot completed: [task] on [branch]". Do not remove state when merely awaiting a watcher wakeup; remove the state artifact only when the run is completed.
```

With:

```markdown
4. Require verified final cleanup evidence before recording completion memory or removing state. Reuse the same-run final cleanup receipt from `land` when no further runtime resources have been acquired; otherwise reconcile the new resources before completion. Include the `Runtime cleanup:` line in the final report. If cleanup is blocked, emit `Runtime cleanup: BLOCKED -` with the specific resource and verification failure, preserve resumable state, and do not record completion or finalize the workspace handoff. On a completed run with verified cleanup, record it with the memory tool: mode "add", content "oneshot completed: [task] on [branch]", then remove the state artifact. Do not remove state when merely awaiting a watcher wakeup or stopping an incomplete run.
```

This reuses `land`'s verified receipt rather than attempting a second teardown after its worktree has been removed.

- [ ] In the `## State Artifact` lossless-key paragraph at original line 201, replace only:

```markdown
`backlog`, and `soft_cap_counts`.
```

With:

```markdown
`backlog`, `soft_cap_counts`, `runtime_resource:`, and `runtime_cleanup:`.
```

- [ ] Immediately after that lossless-state paragraph, insert:

```markdown
**Runtime resource records:** Record ownership and intended scoped teardown before acquiring resources using `runtime_resource:` entries. Include the current run/session/worktree identity, resource class, acquisition identity or handle when available, and the scoped release and status-check mechanism; update the record when acquisition completes. Preserve `runtime_cleanup:` entries for verified release, explicit user retention, or blocked teardown, including the resource identity and evidence. Reconcile delegated cleanup receipts into this inventory. On resume, positively re-establish ownership and current identity before teardown; never trust a stale PID or release a reassigned resource. Preserve unresolved records and failure evidence until reconciled.
```

- [ ] In the final sentence of the long state paragraph at original line 205, replace:

```markdown
and removed at the end of Phase 7.
```

With:

```markdown
and removed only after successful final cleanup and run completion at the end of Phase 7.
```

### Step 5: Bind all actual stop and abort paths

- [ ] In `## Error Handling`, before the table at original line 209, insert:

```markdown
Every actual stop or abort returning control to the user (round-3 FAIL, unfixable debug stop, budget stop, user interrupt, or unrecoverable error) must execute `verify`'s final cleanup gate. Cancel active resource-producing delegated children first via `task_cancel` where appropriate, respecting task ownership and the host's cancellation mechanism; reconcile their resource records and verify remaining resources independently. Preserve resumable state and emit the `Runtime cleanup:` line. If cleanup cannot be verified, report the separate cleanup blocker without broadening teardown or marking the run complete. Authorized asynchronous wakeup waits are not stops.
```

- [ ] At the end of `## Red Flags - Never`, after the existing bullet at original line 234, insert:

```markdown
- Claim finish or handoff with unverified required runtime cleanup
- Blanket-kill host processes or terminate resources without confirmed run ownership
```

### Step 6: Bind standalone land finish options

- [ ] In `skills/land/SKILL.md`, after the existing watcher paragraph at original line 41, insert:

```markdown
Every actual finish or stop must pass through `verify`'s final cleanup gate before reporting completion, stopping, or performing a workspace transition. Reconcile owned resources and delegated receipts while the current worktree is available, and include the `Runtime cleanup:` line in the report. If cleanup is blocked, preserve existing resumable state, report the specific resource and failure, and do not finalize the handoff. An authorized asynchronous wait retains active monitoring and children and only requires verification-exit cleanup for already-finished verification steps.
```

- [ ] Replace the auto-approve paragraph at original line 43:

```markdown
When `auto-approve: true` is present (read from the spec header, or from the dispatch prompt when oneshot passes it), skip the menu: default to Keep PR open, report the URL, and continue to the handoff without waiting.
```

With:

```markdown
When `auto-approve: true` is present (read from the spec header, or from the dispatch prompt when oneshot passes it), skip the menu: default to Keep PR open, report the URL after verified cleanup, and continue to the handoff without waiting. `auto-approve` follows the same cleanup gate as the selected option.
```

- [ ] Replace the four finish choices at original lines 47–50 with:

```markdown
1. **Merge PR** - Apply the merge evidence rules below, then merge, immediately file `## Backlog` entries as tracking tickets (Part 4), and run the final cleanup gate before the Part 3 handoff.
2. **Keep PR open** - run the final cleanup gate before reporting completion and the URL (backlog entries stay in the PR body's `## Backlog` until merged; a merge performed outside `land` does not file them automatically, so Part 4 must be run manually after an external merge; or, if the repository's `AGENTS.md` requires creating tracking issues earlier on PR open / Keep PR open, run Part 4 now, since Part 4 annotates filed PR-body bullets (`[filed: <ticket url or id>]`) alongside `backlog filed:` in state so a later merge skips already-filed items even after state cleanup; list them in the report).
3. **Keep branch** - run the final cleanup gate before reporting completion and the branch name.
4. **Discard** - run the final cleanup gate before reporting stop and before any explicitly authorized destructive worktree removal; report state and stop; destructive removal only on explicit user instruction afterward.
```

### Step 7: Order cleanup before workspace transitions

- [ ] In `## Part 3 - Next-feature handoff`, after the watcher instruction at original line 54, insert:

```markdown
After `unwatch_pull_request` where applicable, run `verify`'s final cleanup gate before switching branches, detaching HEAD, or removing a worktree. Reconcile any earlier cleanup receipt idempotently while project-native teardown hooks and worktree ownership context remain available. Do not transition the workspace if cleanup is blocked. Include the `Runtime cleanup:` line in the handoff summary.
```

- [ ] In `## Rules`, after the existing final bullet at original line 119, insert:

```markdown
- Require `verify`'s final cleanup gate before every completed or stopped handoff; an authorized asynchronous wait is not a completed handoff. Preserve ownership and cleanup evidence when teardown is blocked. Cleanup never authorizes destructive git branch or worktree deletion on its own.
```

### Step 8: Verify and commit

- [ ] Run:

```bash
bash -n test/install.sh
bash test/install.sh
bash test/t3-harness-alignment.sh
bash test/single-reviewer-council.sh
git diff --check
```

Expected:

- Every command exits `0`.
- Install suite includes:

```text
ok: 81a: canonical runtime cleanup contract and harness limits
ok: 81b: runtime cleanup across pipeline exits and land handoffs
all install tests passed (... passed, 0 failed)
```

- Alignment and single-reviewer council tests remain green.
- No whitespace errors.

- [ ] Review:

```bash
git diff -- skills/oneshot/SKILL.md skills/land/SKILL.md test/install.sh
```

Confirm the existing merge evidence, CI requirements, backlog behavior, and watcher ownership rules are unchanged.

- [ ] Commit:

```bash
git add skills/oneshot/SKILL.md skills/land/SKILL.md test/install.sh
git commit -m "feat(harness): gate runtime cleanup on handoff"
```

---

## Task 3: Bind resource-producing agents and verify installer propagation

**Seat:** `tester` → `implementer`

**Depends on:** Tasks 1 and 2

**Files:**

- Modify: `agents/tester.md:733-752`
- Modify: `agents/implementer.md:685-707`
- Modify: `agents/implementer-deep.md:691-708`
- Test: `test/install.sh`, Section 81, immediately after the Task 2 pass assertion

### Step 1: Write failing agent contract and installation propagation tests

- [ ] Dispatch `tester` to insert this block immediately after Section 81b.

```bash
# 81c. Resource-producing agent contracts and installer propagation.
runtime_agent_contract() {
  runtime_require "$1" \
    'read and follow the Runtime & Process Cleanup contract in the `verify` skill' \
    "$2 reads the canonical cleanup contract"

  runtime_require "$1" \
    'before acquiring runtime resources' \
    "$2 establishes ownership before acquisition"

  runtime_require "$1" \
    'Prefer non-daemon or one-shot builds in non-interactive runs' \
    "$2 prefers non-daemon builds"

  runtime_require "$1" \
    'including on task failure' \
    "$2 cleans up on task failure"

  runtime_require "$1" \
    'Tear down and verify run-owned resources no longer needed before returning' \
    "$2 verifies teardown before returning"

  runtime_require "$1" \
    'report cleanup evidence and all remaining owned resource handles to the driver' \
    "$2 reports evidence and remaining ownership"

  runtime_require "$1" \
    'Runtime cleanup:' \
    "$2 has a runtime cleanup receipt"

  runtime_project_agnostic "$1" "$2 runtime cleanup contract"
}

for runtime_seat in tester implementer implementer-deep; do
  runtime_agent_body="$(
    awk '
      /^## Runtime & Process Cleanup$/ { found = 1 }
      found { print }
    ' "$ROOT/agents/$runtime_seat.md"
  )"

  runtime_agent_contract "$runtime_agent_body" "$runtime_seat"
done

pass "81c: resource-producing seats own and report runtime cleanup"

# 81d. Install source contracts into an isolated fixture.
runtime_dest="$TMPROOT/runtime-cleanup-dest"
runtime_install_home="$TMPROOT/runtime-cleanup-home"
mkdir -p "$runtime_install_home"

runtime_rc=0
HOME="$runtime_install_home" \
  OPENCODE_CONFIG="$runtime_dest" \
  "$INSTALL" </dev/null \
  >"$TMPROOT/runtime-cleanup-install.out" 2>&1 || runtime_rc=$?

[ "$runtime_rc" -eq 0 ] || {
  cat "$TMPROOT/runtime-cleanup-install.out" >&2
  fail "81d: isolated runtime cleanup install exits 0"
}

cmp -s "$ROOT/AGENTS.md" "$runtime_dest/HARNESS.md" ||
  fail "81d: installed HARNESS.md preserves the source contract"

runtime_installed_harness="$(runtime_section \
  "$runtime_dest/HARNESS.md" \
  '## Context Hygiene and Subagent Routing')"

runtime_require "$runtime_installed_harness" \
  'Runtime & Process Cleanup contract at verification exit and every finish/stop' \
  "installed harness cleanup binding"

for runtime_skill in verify oneshot land; do
  cmp -s \
    "$ROOT/skills/$runtime_skill/SKILL.md" \
    "$runtime_dest/skills/$runtime_skill/SKILL.md" ||
    fail "81d: installed $runtime_skill skill preserves cleanup contract"
done

for runtime_seat in tester implementer implementer-deep; do
  runtime_agent_body="$(
    awk '
      /^## Runtime & Process Cleanup$/ { found = 1 }
      found { print }
    ' "$runtime_dest/agents/$runtime_seat.md"
  )"

  runtime_agent_contract "$runtime_agent_body" "installed $runtime_seat"

  # Provider-specific frontmatter can be rendered differently.
  # Compare the operational body, not the rendered tool/model pins.
  runtime_source_body="$(
    awk '
      /^## Runtime & Process Cleanup$/ { found = 1 }
      found { print }
    ' "$ROOT/agents/$runtime_seat.md"
  )"

  [ "$runtime_agent_body" = "$runtime_source_body" ] ||
    fail "81d: installed $runtime_seat preserves the operational contract"
done

# Verify the Antigravity rule copy independently using ANTIGRAVITY_CONFIG.
runtime_ag_dest="$TMPROOT/runtime-cleanup-antigravity"
runtime_ag_oc="$TMPROOT/runtime-cleanup-antigravity-oc"

runtime_rc=0
OPENCODE_CONFIG="$runtime_ag_oc" \
  ANTIGRAVITY_CONFIG="$runtime_ag_dest" \
  "$INSTALL" --target antigravity </dev/null \
  >"$TMPROOT/runtime-cleanup-antigravity.out" 2>&1 || runtime_rc=$?

[ "$runtime_rc" -eq 0 ] || {
  cat "$TMPROOT/runtime-cleanup-antigravity.out" >&2
  fail "81d: isolated Antigravity install exits 0"
}

runtime_ag_rule="$runtime_ag_dest/rules/HARNESS.md"
[ -f "$runtime_ag_rule" ] ||
  fail "81d: Antigravity rule file exists at rules/HARNESS.md"

grep -qF '# Cybernetic SDLC Harness' "$runtime_ag_rule" ||
  fail "81d: Antigravity rule file carries harness header"

grep -qF 'Runtime & Process Cleanup contract at verification exit and every finish/stop' "$runtime_ag_rule" ||
  fail "81d: Antigravity rule output preserves cleanup binding"

[ "$(wc -c <"$runtime_ag_rule")" -lt 24000 ] ||
  fail "81d: Antigravity rule stays below 24000 bytes"

pass "81d: installed cleanup contracts and Antigravity rule limit"
```

### Step 2: Confirm the red failure

- [ ] Have `tester` run:

```bash
bash -n test/install.sh
bash test/install.sh
```

Expected:

```text
ok: 81a: canonical runtime cleanup contract and harness limits
ok: 81b: runtime cleanup across pipeline exits and land handoffs
FAIL: 81: tester reads the canonical cleanup contract
```

The full install suite exits `1`. The syntax check exits `0`. Leave the tests uncommitted.

### Step 3: Add the operational cleanup section to all resource-producing agents

- [ ] Dispatch `implementer` to reproduce the red failure and update the agent Markdown bodies.

Insert the following identical section in each of:

- `agents/tester.md`, immediately before `## Receipt format` at original line 742.
- `agents/implementer.md`, immediately before `## Receipt format` at original line 698.
- `agents/implementer-deep.md`, immediately before `## Receipt format` at original line 698.

```markdown
## Runtime & Process Cleanup

- Before any resource-producing work, read and follow the Runtime & Process Cleanup contract in the `verify` skill before acquiring runtime resources: establish ownership by this run, record resource identities and scoped teardown mechanisms, and respect existing permissions.
- Prefer non-daemon or one-shot builds in non-interactive runs when supported by the project's build tool.
- Tear down and verify run-owned resources no longer needed before returning, including on task failure; never terminate unrelated resources or use broader cleanup because a scoped hook fails.
- In the receipt, report cleanup evidence and all remaining owned resource handles to the driver. Include ownership identities, reasons for any remaining resources, and scoped teardown/status-check mechanisms. Report unverified cleanup as blocked rather than claiming it succeeded.

```

Do not modify the agent permissions blocks or existing authorization rules.

### Step 4: Extend the agent receipt formats

- [ ] In each agent's existing fenced receipt format, insert this line immediately before `Notes:`.

```text
Runtime cleanup: <verified cleanup evidence, explicitly retained resources, or BLOCKED with remaining owned handles; none active if no runtime resources remain>
```

This preserves the rule that agents emit cleanup evidence inside their structured receipt rather than appending content after it.

### Step 5: Verify frontmatter preservation

- [ ] Confirm each protected prefix is byte-identical to the parent commit:

```bash
git show HEAD:agents/tester.md |
  head -n 707 |
  cmp - <(head -n 707 agents/tester.md)

git show HEAD:agents/implementer.md |
  head -n 671 |
  cmp - <(head -n 671 agents/implementer.md)

git show HEAD:agents/implementer-deep.md |
  head -n 671 |
  cmp - <(head -n 671 agents/implementer-deep.md)
```

Expected: all three commands exit `0` and produce no output.

These checks deliberately use the exact boundaries confirmed by the scout. They do not depend on matching model-specific frontmatter after installation.

### Step 6: Run the full regression suite

- [ ] Run:

```bash
bash -n test/install.sh
bash test/install.sh
git diff --check
```

Expected new assertions:

```text
ok: 81a: canonical runtime cleanup contract and harness limits
ok: 81b: runtime cleanup across pipeline exits and land handoffs
ok: 81c: resource-producing seats own and report runtime cleanup
ok: 81d: installed cleanup contracts and Antigravity rule limit
all install tests passed (... passed, 0 failed)
```

- [ ] Run every shell test independently:

```bash
for test_file in test/*.sh; do
  printf '\n==> %s\n' "$test_file"
  bash "$test_file" || exit 1
done
```

Expected: each script exits `0`; no script reports a test failure.

- [ ] Confirm the final harness limits:

```bash
[ "$(wc -c < AGENTS.md)" -lt 24000 ]
[ "$(awk 'END { print NR }' AGENTS.md)" -le 150 ]
```

Expected: both commands exit `0`.

### Step 7: Review and commit

- [ ] Review:

```bash
git diff -- \
  agents/tester.md \
  agents/implementer.md \
  agents/implementer-deep.md \
  test/install.sh
```

Confirm the following:

- Only agent bodies and receipt formats changed.
- No permission patterns, model pins, or branch guard instructions changed.
- No test requires actual process termination, device acquisition, browser interaction, or changes to the developer's live installed configuration.
- All new installation fixtures remain inside `TMPROOT`.
- No Bash 4-only construct was introduced.

- [ ] Commit:

```bash
git add \
  agents/tester.md \
  agents/implementer.md \
  agents/implementer-deep.md \
  test/install.sh

git commit -m "feat(agents): enforce runtime cleanup receipts"
```

---

## Post-implementation acceptance checklist

- [ ] `AGENTS.md` carries one compact runtime-cleanup binding and complies with both size and line limits.
- [ ] `verify` contains the canonical Runtime & Process Cleanup contract.
- [ ] All four leak classes are covered.
- [ ] Resource ownership is established before acquisition and positively revalidated before teardown.
- [ ] Unrelated processes, services, physical devices, pre-existing tabs, and shared resources are protected.
- [ ] Both successful and unsuccessful verification exits enforce cleanup.
- [ ] Every actual completed or stopped run enforces final cleanup.
- [ ] Authorized PR watcher and asynchronous child waits remain intact.
- [ ] Explicit user retention applies only within the canonical contract's exception.
- [ ] Failed or unverifiable cleanup remains a separate handoff blocker without invalidating functional test evidence.
- [ ] Runtime ownership and cleanup records survive interrupted and blocked runs.
- [ ] Cleanup precedes destructive worktree removal and workspace transitions.
- [ ] All three resource-producing seats return structured cleanup evidence.
- [ ] Agent permissions remain byte-identical.
- [ ] Installed harness, skill, and agent contracts preserve the new instructions.
- [ ] Installed Antigravity rule output remains strictly below 24,000 bytes.
- [ ] All `test/*.sh` scripts pass.
- [ ] All three implementation commits contain their corresponding red-green tests.

## Decisions, assumptions, and open questions

### Decisions

1. **Three sequential TDD tasks.** All tasks append to the same test section, avoiding overlapping edits.
2. **Canonical policy in `verify`.** Other contracts reference the policy rather than duplicating teardown mechanics.
3. **Structured receipts.** Agent cleanup reporting belongs inside existing receipt formats.
4. **Idempotent handoff evidence.** Phase 7 may reuse `land`'s verified final receipt if no new runtime resources have been acquired. It must not require teardown hooks after the worktree has already been removed.
5. **Separate cleanup and test outcomes.** A functional PASS does not imply successful runtime cleanup.
6. **No live installation refresh during tests.** Operational refresh remains a post-landing action, distinct from implementing and verifying the repository changes.

### Assumptions confirmed

- Isolated Antigravity fixtures use `ANTIGRAVITY_CONFIG="$runtime_ag_dest"` and emit the Antigravity rule at `$runtime_ag_dest/rules/HARNESS.md` (matching existing `test/install.sh` section 70/80a conventions).
- Acceptance requires the named new assertions, exit code `0`, and the suite's actual reported pass count with zero failures.
- The spec file retains its historical "Proposed" status line, and the user approved the design and full end-to-end execution.

No additional design approval is required beyond the controller's normal plan approval gate. No repository files were edited and no tests were executed while drafting this plan.
