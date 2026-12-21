# 5.6 Model Refresh, Gemini Helium, and Two-Seat Council Implementation Plan

> **For agentic workers:** REQUIRED SKILL: invoke the dispatch skill via the skill tool to implement this plan task-by-task. Execution is subagent-driven only: never execute inline. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Refresh all six shipped provider policies to Claude Opus 5.6, Claude Sonnet 5.6, Gemini Helium and a two-seat council while preserving custom three-seat profiles, verification gates and operational fallback boundaries.

**Architecture:** Keep provider assignments in `providers/*.md`, installer validation in `install.sh`, and provider-neutral runtime contracts in `AGENTS.md` and the owning skills. Determine council availability relative to validated configured primaries. Keep all existing seat contracts and native tool mappings.

**Tech Stack:** POSIX shell and awk installer, Bash regression suites with embedded Python 3, Markdown provider tables and skill contracts.

**Approved specification:** [2026-12-21-model-refresh-two-seat-council-design.md](/home/dennis/work/skills/docs/specs/2026-12-21-model-refresh-two-seat-council-design.md).

**Execution boundaries**

- Execute tasks sequentially on a feature branch. Every task starts with a fresh `tester` writing uncommitted red tests. A fresh implementation worker owns production edits, green verification and the task commit.
- Line numbers refer to the pre-change checkout. Use the named functions, headings and test case numbers when previous tasks shift offsets.
- Preserve scratch-directory isolation for installer tests. Leave historical `docs/specs/` and `docs/plans/` unchanged. The Flux reinstall belongs to Phase 7 after merge.
- Keep the approved provider table independent from test expectations. Tests must encode expected values directly and must never derive expectations from the shipped profile under test.

---

## Task 1: Make `reviewer-c` optional in installer validation

**Files**

- Modify `install.sh:1504–1518, 1550–1607, 1650–1672`.
- Test `test/install.sh:725–751` and `test/design-planner-routing.sh:105–122, 250–267`.
- Preserve `install.sh:1730–1785, 2247–2368, 2955–2988`, including the existing reviewer-c rendering, verification and retirement behavior.

- [ ] **Step 1 — Tester writes the failing compatibility cases.**

In `test/install.sh` case 44, remove `reviewer-c` from the unconditional required-role loop and change the success message to `all eight required roles must have a primary rung`.

Immediately after case 44, build independent two- and three-seat fixtures from the current `tri` profile. Remove C from both role rows and explicit backup lists so the fixture works before and after the provider refresh.

```bash
awk '
  /^[|] reviewer-c [|]/ { next }
  { gsub(/,reviewer-c/, ""); print }
' "$ROOT/providers/tri.md" >"$TMPROOT/two-seat.md"

cp "$TMPROOT/two-seat.md" "$TMPROOT/three-seat.md"
printf '\n## Custom roles\n| reviewer-c | primary | codex | custom-review-c | reasoningEffort=xhigh | openai | ok |\n' \
  >>"$TMPROOT/three-seat.md"

for seats in two three; do
  seat_dest="$TMPROOT/$seats-seat-dest"
  OPENCODE_CONFIG="$seat_dest" "$INSTALL" --target opencode \
    --profile-file "$TMPROOT/$seats-seat.md" --pm none </dev/null \
    >"$TMPROOT/$seats-seat.out" 2>&1 ||
    { cat "$TMPROOT/$seats-seat.out" >&2; fail "$seats-seat install"; }
  for mode in --force --verify --doctor; do
    OPENCODE_CONFIG="$seat_dest" "$INSTALL" --target opencode "$mode" \
      </dev/null >"$TMPROOT/$seats-seat-check.out" 2>&1 ||
      { cat "$TMPROOT/$seats-seat-check.out" >&2; fail "$seats-seat $mode"; }
  done
  [ -f "$seat_dest/agents/reviewer-c.md" ] ||
    fail "optional reviewer-c contract remains installed"
done
! grep -q '^| reviewer-c |' "$TMPROOT/two-seat-dest/PROVIDERS.md" ||
  fail "two-seat profile gained a reviewer-c row"
grep -qF '| reviewer-c | primary | codex | custom-review-c |' \
  "$TMPROOT/three-seat-dest/PROVIDERS.md" ||
  fail "three-seat profile lost reviewer-c"
```

Add invalid fixtures using the same two-seat base.

```bash
for kind in fallback duplicate; do
  bad="$TMPROOT/invalid-seat-$kind.md"
  cp "$TMPROOT/two-seat.md" "$bad"
  printf '\n## Custom roles\n' >>"$bad"
  case "$kind" in
    fallback)
      printf '| reviewer-c | fallback | codex | custom-review-c | reasoningEffort=high | openai | ok |\n' >>"$bad"
      diagnostic='incomplete: reviewer-c'
      ;;
    duplicate)
      awk '/^[|] reviewer-a [|] primary [|]/ {
        sub(/reviewer-a/, "reviewer-c"); print
      }' "$TMPROOT/two-seat.md" >>"$bad"
      diagnostic='reviewer-a and reviewer-c share primary model'
      ;;
  esac
  rc=0
  OPENCODE_CONFIG="$TMPROOT/bad-seat-$kind" "$INSTALL" \
    --target opencode --profile-file "$bad" --pm none </dev/null \
    >"$TMPROOT/bad-seat.out" 2>"$TMPROOT/bad-seat.err" || rc=$?
  [ "$rc" -eq 1 ] || fail "$kind reviewer-c exits 1"
  grep -qF "$diagnostic" "$TMPROOT/bad-seat.err" ||
    fail "$kind reviewer-c diagnostic"
  [ ! -e "$TMPROOT/bad-seat-$kind" ] ||
    fail "$kind reviewer-c created destination"
done
pass "optional reviewer-c validates and preserves three-seat compatibility"
```

In `test/design-planner-routing.sh`, rename `required_9_roles` to `required_8_roles` everywhere, retaining this exact order.

```python
required_8_roles = [
    'scout', 'implementer', 'implementer-deep', 'patch', 'tester',
    'reviewer-a', 'reviewer-b', 'task-reviewer',
]
```

Use a legacy fixture excluding `designer`, `planner` and `reviewer-c` role rows and stripping `,reviewer-c` from backup lists. Assert the eight primary rows render and all three optional roles are absent. Keep the existing source-level `REQUIRED_ROLES` equality check and every required-role deletion case. Change both nine-role success messages to eight.

Add a valid optional C primary followed by explicit C-only backup and reserve rows to that legacy fixture. Require installation success. Add separate fallback-only and last-resort-only C fixtures requiring exit 1, `incomplete: reviewer-c` and no destination writes.

- [ ] **Step 2 — Tester demonstrates red.**

```bash
bash test/design-planner-routing.sh
bash test/install.sh
```

Expected failures include `incomplete: reviewer-c` when installing the two-seat fixture and the mismatch between eight expected roles and the existing nine-role declaration.

- [ ] **Step 3 — Implementer changes validation.**

Apply these changes to `validate_profile()`.

```diff
-REQUIRED_ROLES='scout implementer implementer-deep patch tester reviewer-a reviewer-b reviewer-c task-reviewer'
+REQUIRED_ROLES='scout implementer implementer-deep patch tester reviewer-a reviewer-b task-reviewer'
```

```diff
-      known["designer"] = known["planner"] = 1
-      dispatched["designer"] = dispatched["planner"] = 1
+      known["designer"] = known["planner"] = known["reviewer-c"] = 1
+      dispatched["designer"] = dispatched["planner"] = dispatched["reviewer-c"] = 1
```

```diff
-        if ((role == "designer" || role == "planner") && !(role in primary)) {
+        if ((role == "designer" || role == "planner" || role == "reviewer-c") && !(role in primary)) {
```

Keep the existing `mentioned[role] = 1` for parsed role rows. For the spec's explicit-reference rule, mark C as mentioned when a validated reserve or backup list names it explicitly.

```awk
if (rlist[j] == "reviewer-c") mentioned["reviewer-c"] = 1
```

```awk
if (blist[j] == "reviewer-c") mentioned["reviewer-c"] = 1
```

Add corresponding backup-only and reserve-only rejection tests before implementing these two checks. A wildcard does not configure C.

Guard the existing primary-model comparison loop.

```awk
split("reviewer-a reviewer-b reviewer-c", seats, " ")
for (i = 1; i <= 3; i++) {
  if (primary_model[seats[i]] == "") continue
  for (j = i + 1; j <= 3; j++) {
    if (primary_model[seats[j]] == "") continue
    if (primary_model[seats[i]] == primary_model[seats[j]]) {
      printf "install.sh: profile %s invariant violated: %s and %s share primary model %s\n", profile, seats[i], seats[j], primary_model[seats[i]] > "/dev/stderr"
      exit 1
    }
  }
}
```

Retain `reviewer-[abc]` effort authorization, existing tool maps, the C agent file and profile-driven `--verify`/`--doctor`.

- [ ] **Step 4 — Verify green.**

```bash
bash -n install.sh
bash test/design-planner-routing.sh
bash test/install.sh
git diff --check
```

Expected results are exit 0 from every command, the `ALL DESIGNER/PLANNER ROUTING TESTS PASSED` summary, the new optional-seat success message and a successful full installer suite.

- [ ] **Step 5 — Commit.**

```bash
git add install.sh test/install.sh test/design-planner-routing.sh
git commit -m "feat(installer): support optional third council reviewer"
```

---

## Task 2: Refresh all six provider profiles and routing expectations

**Files**

- Modify `providers/{quad,tri,antigravity,claude,codex,opencode-go}.md:3–104`.
- Test `test/all-profile-policy.sh:23–35, 37–115, 127–341, 375–426`.
- Test `test/claude-provider-routing.sh:27–34, 127–351`.
- Test `test/universal-routing.sh:27–35, 58–131`.
- Test `test/council-effort.sh:59–101`.
- Test `test/design-planner-routing.sh:70–85, 130–195`.
- Test `test/install.sh:958–996, 2160–2199, 2877–3268, 3356–3382, 3580–3805`.
- Test the shipped-profile and compiled-profile sections of `test/single-reviewer-council.sh:120–167, 253–337` in this task so profile changes leave that suite green. Runtime contract assertions follow in Task 3.

- [ ] **Step 1 — Tester encodes the exact new policy.**

Use these independent expected tuples in `test/all-profile-policy.sh`. Replace the old captain exception constants and role-specific expectation block at lines 127–341. Preserve existing forbidden-model, effort, native-provider and host-cap checks.

```python
N = ('antigravity', 'gemini-4-neon', 'thought_level=high', 'google')
A = ('codex', 'gpt-6.3-astra', 'reasoningEffort=high', 'openai')
O = ('claudeAgent', 'claude-opus-5-6', 'effort=high', 'anthropic')
S = ('claudeAgent', 'claude-sonnet-5-6', 'effort=high', 'anthropic')
D = ('opencode', 'opencode-go/deepseek-v4.1-flash', 'variant=high', 'deepseek')

def luna(level):
    return ('codex', 'gpt-6-luna', f'reasoningEffort={level}', 'openai')

def helium(level):
    return ('antigravity', 'gemini-helium', f'thought_level={level}', 'google')

def council(row):
    provider, model, effort, family = row
    return provider, model, effort.replace('=high', '=xhigh'), family

EXPECTED = {
    'driver': [N, A, O],
    'designer': [O, A, N],
    'planner': [O, A, N],
    'scout': [D, luna('low'), helium('low')],
    'implementer': [N, S, A],
    'implementer-deep': [O, A, N],
    'tester': [D, luna('medium'), helium('medium')],
    'patch': [D, luna('medium'), helium('medium')],
    'task-reviewer': [O, A, N],
    'reviewer-a': [council(O), council(A)],
    'reviewer-b': [council(N), council(A)],
    'compaction': [helium('low'), luna('low')],
}
EXPECTED_BACKUPS = [
    ('1', 'task-reviewer', *O, 'ok'),
    ('2', 'task-reviewer', *A, 'ok'),
    ('3', 'task-reviewer', *N, 'ok'),
    ('4', 'reviewer-a', *council(O), 'ok'),
    ('5', 'reviewer-a,reviewer-b', *council(A), 'ok'),
    ('6', 'reviewer-b', *council(N), 'ok'),
]
EXPECTED_SINGLE = [(*council(r), 'ok') for r in (O, A, N)]
EXPECTED_POOLS = [
    ('opencode-go', 'opencode', '*', '5h', '-', '-'),
    ('claude-code', 'claudeAgent', '*', '5h', '-', '-'),
    ('antigravity-gemini', 'antigravity', 'gemini-*', '5h', '-', '-'),
    ('codex', 'codex', '*', '5h', '-', '-'),
]
REVIEW_ROLES = {'reviewer-a', 'reviewer-b'}
ALLOWED_REVIEW_MODELS = {O[1], A[1], N[1]}
TASK_MODELS = ALLOWED_REVIEW_MODELS
COUNCIL_TUPLES = {row[:3] for row in map(council, (O, A, N))}
```

Extend `parse_markdown_tables` with a `pools` list. After header filtering, collect `tuple(cells)` for `section == 'Quota pools'` and return it as `pools`. Compare full parsed data, including family and privacy.

```python
rungs = ('primary', 'fallback', 'last-resort')
expected_roles = [
    (role, rung, *row, 'ok')
    for role, ladder in EXPECTED.items()
    for rung, row in zip(rungs, ladder)
]
def cells_of(row):
    return tuple(c.strip() for c in row['line'].split('|')[1:-1])

assert list(map(cells_of, roles_table)) == expected_roles, name
assert tables['pools'] == EXPECTED_POOLS, name
assert list(map(cells_of, backup_ladder)) == EXPECTED_BACKUPS, name
assert list(map(cells_of, single_provider_review)) == EXPECTED_SINGLE, name
```

Compare all six `read_bytes().split(b'\n', 1)[1]` bodies to the quad body. Retain all 15 generated selections, scratch `--target all`, `--force`, `--doctor`, manifest binding and rendered size checks. Include `--verify` in the generated-selection verification loop.

Apply these targeted test changes.

| Suite | Required assertions |
|---|---|
| `claude-provider-routing.sh:27–34,127–351` | Use the three-model review set and three council tuples above. Check driver N/A/O, implementer N/S/A, deep O/A/N, drafts O/A/N, task O/A/N and operational D/Luna/Helium. Require the precise A and B ladders, absence of C rows, and review-only backups. Require `pool_of` to resolve Opus and Sonnet to `claude-code`, Neon and Helium to `antigravity-gemini`. Expected ordered backup models are A `[O,A]`, B `[A,N]`, task `[O,A,N]`. Keep terminal semantics and all generated-profile/installed-contract checks. |
| `universal-routing.sh:27–35,58–131` | Guard live fixtures for both Astra fallbacks, backup 5, Neon B primary, Opus backup 1, Neon implementation, Opus deep primary and Neon deep terminal. Mutate backup 1 for invalid effort. Replace the old C mutation with a custom C primary using Astra, then mutate its model to Opus to demonstrate duplicate rejection. Also mutate B primary to Opus for a two-seat rejection. Require task Astra fallback, both review sets `{O,A,N}`, exactly five non-review Astra role rows and `thought_level` for every Gemini option. |
| `council-effort.sh:59–101` | Test A and B against shipped quad. Create a separate `quad + '\n## Custom roles\n\| reviewer-c \| primary \| codex \| gpt-6.3-astra \| reasoningEffort=xhigh \| openai \| ok \|\n'` fixture using literal Markdown pipes in the Python string. Use that fixture for C and A/B/C backup cases. Assert backup 4 Opus, backup 5 shared Astra, backup 6 Neon and all three single-provider rows. Retain ordinary, wildcard, mixed-role and above-xhigh rejections, including optional C. |
| `design-planner-routing.sh:70–85,130–195` | Replace both draft primaries, positive backup fixtures, duplicate-rung fixtures and above-high fixtures with `claude-opus-5-6`. Use `thought_level=high` for draft terminal rows. Preserve Task 1’s eight required roles and optional C checks. |
| `single-reviewer-council.sh:120–167,253–337` | Require exactly three single-provider rows and A/B primaries `{reviewer-a: claude-opus-5-6, reviewer-b: gemini-4-neon}`. Require Astra fallback on both seats. Rewrite the compiled Claude test to parse surviving tables and assert one Claude single-provider model, Opus assigned only to council A, Neon only to B and Astra to A/B. Keep the provider-neutral structural recovery phrases for custom profiles and the compiled byte cap. Remove dependence on a particular prose-compaction threshold. |

For `test/install.sh`, make the following changes by case.

- **52, 74:** Assert Opus 5.6 task primary, backups 1–3 as O/A/N, and the positive Codex task fallback. Remove the assertion forbidding Codex task review. Retain unpinned C agent checks in cases 38, 39, 51 and 52.
- **77:** Replace `prov_reviewer_c_row` with a generic role/rung lookup accepting role and rung. For every generated composition require B=`antigravity gemini-4-neon`, A/B fallback=`codex gpt-6.3-astra` and no C role row. Replace `assert_claude_pool_split` and its calls with `assert_shared_model_pools` below. Keep the AGENTS quota-example check at line 3001 for Task 3.
- **77, 77b/c:** Require implementation pool order `antigravity-gemini,claude-code,codex` and deep/task order `claude-code,codex,antigravity-gemini`. Check explicit Sonnet fallback, Opus deep primary, Astra deep fallback, Neon deep terminal and Helium scout terminal. Preserve alias, selection, refresh and verification checks.
- **78:** Change dual-provider and Claude/OpenCode expectations to A=Opus, B=Neon, no C role row, distinct A/B models, implementer=Neon and deep=Opus. Preserve OpenCode exclusions and per-role pool independence.
- **80b:** Mutate the new driver Opus last-resort and backup 1 Opus row. Require `invalid backup row: 1: effort above high`. Change Gemini option mutations to `thought_level`.
- **80e–f:** Require one model each for Claude, Codex and Antigravity single-provider recovery. Require exactly A/B, both Astra fallback rows, backup 5 and the four pools. Replace `quad_spec` and `quad_cheap` literals with the normalized rows from `EXPECTED`, including advisor rows. Restrict review roles, backups and recovery to the three approved models with no captain-specific extra model. Keep all 15 combinations.
- **80g–h:** Preserve custom same-family distinct-model and shared-author/captain tests. Use `custom-anthropic-review` for the synthetic second same-family model, Opus 5.6 for the captain and shared implementation fixture, Neon for the original implementation, and test backup 3 for the non-Anthropic mutation. Preserve custom C and duplicate-primary rejection.

```bash
assert_shared_model_pools() {
  for model in claude-opus-5-6 claude-sonnet-5-6; do
    [ "$(profile_pool_of "$1" claudeAgent "$model")" = claude-code ] ||
      fail "$2 Claude pool for $model"
  done
  for model in gemini-4-neon gemini-helium; do
    [ "$(profile_pool_of "$1" antigravity "$model")" = antigravity-gemini ] ||
      fail "$2 Gemini pool for $model"
  done
}
```

Before each negative fixture invocation, assert its intended source row exists and the mutation changed the fixture. Preserve existing exit-code, diagnostic and pre-write checks.

- [ ] **Step 2 — Tester demonstrates red.**

```bash
bash test/all-profile-policy.sh
bash test/claude-provider-routing.sh
bash test/universal-routing.sh
bash test/council-effort.sh
bash test/design-planner-routing.sh
bash test/single-reviewer-council.sh
bash test/install.sh
```

Expected failures identify the old driver/draft/deep policy, missing Astra fallback or Sonnet row, obsolete Gemini option, extra seat C, old backup numbering and separate Claude pool. Confirm failures originate in policy assertions rather than malformed test fixtures.

- [ ] **Step 3 — Implementer replaces the six shipped policies.**

Use the four complete tables in the approved specification under **Target Provider Configuration**. Preserve the installer’s exact section headings `## Quota pools`, `## Backup ladder` and `## Single-provider review`. The data below fully determines the role rows.

| Role | Primary | Fallback | Last resort |
|---|---|---|---|
| driver | Neon high | Astra high | Opus 5.6 high |
| designer | Opus 5.6 high | Astra high | Neon high |
| planner | Opus 5.6 high | Astra high | Neon high |
| scout | DeepSeek Flash high | Luna low | Helium low |
| implementer | Neon high | Sonnet 5.6 high | Astra high |
| implementer-deep | Opus 5.6 high | Astra high | Neon high |
| tester | DeepSeek Flash high | Luna medium | Helium medium |
| patch | DeepSeek Flash high | Luna medium | Helium medium |
| task-reviewer | Opus 5.6 high | Astra high | Neon high |
| reviewer-a | Opus 5.6 xhigh | Astra xhigh | Omit |
| reviewer-b | Neon xhigh | Astra xhigh | Omit |
| compaction | Helium low | Luna low | Omit |

Use `claudeAgent/claude-opus-5-6`, `claudeAgent/claude-sonnet-5-6`, `antigravity/gemini-4-neon`, `antigravity/gemini-helium`, `codex/gpt-6.3-astra`, `codex/gpt-6-luna` and `opencode/opencode-go/deepseek-v4.1-flash`. Provider-native option keys are `effort`, `thought_level`, `reasoningEffort` and `variant` respectively. Preserve `anthropic`, `google`, `openai`, `deepseek` and `ok`.

Replace the quota rows with:

```markdown
| opencode-go | opencode | * | 5h | - | - |
| claude-code | claudeAgent | * | 5h | - | - |
| antigravity-gemini | antigravity | gemini-* | 5h | - | - |
| codex | codex | * | 5h | - | - |
```

Replace the backup rows with:

```markdown
| 1 | task-reviewer | claudeAgent | claude-opus-5-6 | effort=high | anthropic | ok |
| 2 | task-reviewer | codex | gpt-6.3-astra | reasoningEffort=high | openai | ok |
| 3 | task-reviewer | antigravity | gemini-4-neon | thought_level=high | google | ok |
| 4 | reviewer-a | claudeAgent | claude-opus-5-6 | effort=xhigh | anthropic | ok |
| 5 | reviewer-a,reviewer-b | codex | gpt-6.3-astra | reasoningEffort=xhigh | openai | ok |
| 6 | reviewer-b | antigravity | gemini-4-neon | thought_level=xhigh | google | ok |
```

Replace the single-provider recovery rows with:

```markdown
| claudeAgent | claude-opus-5-6 | effort=xhigh | anthropic | ok |
| codex | gpt-6.3-astra | reasoningEffort=xhigh | openai | ok |
| antigravity | gemini-4-neon | thought_level=xhigh | google | ok |
```

Rewrite the role and budget prose to describe the exact ladders above, shared Claude/Gemini pools, two configured seats, captain ladder precedence and shared Astra fallback. State that Astra can occupy only one active seat and Astra-only availability runs in `mode=single`.

Preserve the operational terminal boundary, legacy emergency-routing language, privacy guidance, standalone dispatch information and same-head review requirements. Remove all retired-model and separate-pool prose. Preserve each profile’s original first line and use one byte-identical body for all six.

- [ ] **Step 4 — Verify green.**

```bash
bash test/all-profile-policy.sh
bash test/claude-provider-routing.sh
bash test/universal-routing.sh
bash test/council-effort.sh
bash test/design-planner-routing.sh
bash test/single-reviewer-council.sh
bash test/install.sh
git diff --check
```

Expected results include `ALL PROFILES SATISFY UNIVERSAL POLICY AUDIT`, `ALL CHECKS PASSED`, `ALL DESIGNER/PLANNER ROUTING TESTS PASSED`, `ALL SINGLE-REVIEWER COUNCIL TESTS PASSED`, successful effort and installer suites, six identical profile bodies and 15 verified generated compositions.

- [ ] **Step 5 — Commit.**

```bash
git add providers/{quad,tri,antigravity,claude,codex,opencode-go}.md \
  test/all-profile-policy.sh test/claude-provider-routing.sh \
  test/universal-routing.sh test/council-effort.sh \
  test/design-planner-routing.sh test/single-reviewer-council.sh \
  test/install.sh
git commit -m "feat(routing): ship Claude 5.6, Gemini Helium and two council seats"
```

---

## Task 3: Define council verdicts relative to configured seats

**Files**

- Modify `AGENTS.md:22,55,63,72,81,107–125`.
- Modify `skills/council/SKILL.md:10–20,28–36,69–87,150–164,186–205,222–238`.
- Modify `skills/oneshot/SKILL.md:121,227–251,265,274–289`.
- Modify `skills/land/SKILL.md:118–122`.
- Modify `skills/dispatch/quality-reviewer-prompt.md:9`.
- Test `test/single-reviewer-council.sh:26–117,201–251,268–337` and `test/install.sh:2998–3006`.

- [ ] **Step 1 — Tester adds failing source and installed-contract assertions.**

Extend `test/single-reviewer-council.sh` using its existing Python source/compiled contract audit. Require both the source harness and installed harnesses to contain these verdict conditions.

```python
for phrase in (
    '2/2 PASS with 2 configured',
    '>= 2/3 PASS with 3 configured',
    '2/2 PASS after losing one of three configured seats',
):
    assert phrase in text, phrase
```

Check council instructions for the following exact phrases.

```python
for phrase in (
    'configured seat has a validated primary',
    'no dispatch, skip record, availability penalty or budget cost',
    'one shared fallback model can occupy only one active seat',
    '2/2 PASS with 2 configured',
    '>= 2/3 PASS with 3 configured',
    '2/2 PASS after losing one of three configured seats',
    'all active configured seats',
    'remaining unselected configured seat',
):
    assert phrase in council, phrase
```

Require the oneshot and land contracts to distinguish two healthy configured seats from two surviving seats of three. Require `reason=tier-limit-T1` only for unselected configured members. Reject the obsolete phrases `configured three-seat council`, `two use degraded`, `all 3, both in degraded mode` and `full 3-seat branch loop` in their respective sources.

Preserve assertions for the canonical single reviewer vote, unavailable attempts, actual green checks, captain decisions, unresolved findings, same-head receipts and T3-only nominal waiver. Test actual source and installed artifacts rather than introducing a separate verdict simulation.

Keep the existing size assertions and explicitly check both limits.

```bash
[ "$(wc -l <"$AGENTS_MD")" -le 150 ] || fail "AGENTS.md line limit"
[ "$(wc -c <"$AGENTS_MD")" -le 24000 ] || fail "AGENTS.md byte limit"
```

Replace the `test/install.sh:3001` expected quota example with:

```bash
printf '%s\n' "$exhausted_bullet" |
  grep -qF 'an Antigravity 429 records only `antigravity-gemini`, an Opus 429 only `claude-code`' ||
  fail "AGENTS.md documents current pool-scoped quota accounting"
```

- [ ] **Step 2 — Tester demonstrates red.**

```bash
bash test/single-reviewer-council.sh
bash test/install.sh
```

Expected failures identify missing configured-seat nominal/degraded conditions and the stale quota example.

- [ ] **Step 3 — Implementer updates provider-neutral contracts.**

In `AGENTS.md`, replace the role-vocabulary paragraph with this compact version.

```markdown
- **Roles:** `agents/*.md`: `scout`, `tester`, `implementer`, `implementer-deep`, `patch`, `reviewer-a` (captain), `reviewer-b`, optional `reviewer-c`. Require eight dispatched primaries (seven seats + `task-reviewer`). `reviewer-c`, `designer`, `planner` require primary iff mentioned. Ad-hoc: task review, captain ruling and drafts. Alternatives use `design`. Advisory (validated, optional, not rendered): `driver`, `compaction`.
```

Replace only the quota example at line 55 with the new tested wording. Preserve the explicit account/organization-wide billing exception.

Replace line 81 with:

```markdown
- **Availability:** Two healthy seats are nominal with two configured, degraded with three. One uses single, zero SKIPPED/unavailable. Availability alone never budget-stops or requires permission.
```

Replace the three-reviewer assumption in the Council Contract with:

```markdown
- A configured seat has a validated primary (A, B, optional C). Dispatch fresh selected seats on distinct models in parallel. Re-review all active configured seats together each round. T1 selects one healthy configured seat A -> B -> C; only unselected configured seats record `reason=tier-limit-T1`. Unconfigured seats cost nothing and produce no records.
```

Preserve the findings format, severity rules and prohibition on single-seat re-review outside `mode=single`. Replace the first two verdict rows in both the harness and council skill.

```markdown
| `nominal` | All configured seats healthy: 2/2 PASS with 2 configured or >= 2/3 PASS with 3 configured. Resolve dissenting FAIL via captain `defer`/`reject`. Zero unresolved accepted findings and green tests (or the `T3`-only `no-tests` exception). |
| `degraded` | 2/2 PASS after losing one of three configured seats, zero unresolved accepted findings, green tests |
```

Keep single/unavailable and captain conditions. Require at least two healthy seats for captain mode and preserve the sole reviewer’s final-vote requirement.

In `skills/council/SKILL.md`, replace the fixed-size introduction and seating assumptions with:

```markdown
A configured seat has a validated primary in the active profile. A and B are required. C is optional. An unconfigured seat produces no dispatch, skip record, availability penalty or budget cost.

Select the first healthy configured captain in A -> B -> C order. A shared fallback may replace either eligible seat, but one shared fallback model can occupy only one active seat. If it is the only reachable model, use `mode=single`.
```

Apply the following edits to the existing steps.

- **Request 2–4:** Resolve the configured set before applying risk tiers. Keep the current diff-audit receipt requirement. T1 tries configured seats in A → B → C order, recording each remaining unselected configured seat with the existing canonical skip record. T2/T3 try every configured seat and eligible fallback.
- **Step 7:** Replace the fixed three-seat parenthetical with `all active configured seats under the current effective tier, including both seats in a two-seat nominal round or the sole reviewer in mode=single`. Preserve mid-round same-role retries separately.
- **Fallback mechanics:** Retain captain precedence, balanced fallback for configured B/C and structural captain-only recovery for custom profiles. Replace the seat-loss paragraph with `Two healthy seats use nominal with two configured and degraded with three configured. One uses single. Zero uses SKIPPED/unavailable after all configured attempts, subject to unresolved FAIL evidence.`
- **Verdict and re-review:** Use the shared verdict table above. Require all active configured seats in the next round, re-resolve availability after escalation and preserve maximum three rounds and 15 real reviewer dispatches.

In `skills/oneshot/SKILL.md`, change the risk-tier matrix and Phase 6 seating text to `unselected configured seats` and `first healthy configured captain`. Add the following to the normal-mode decision and repeat its evidence requirement in Phase 7.

```markdown
Resolve the configured set from validated council primaries. Two healthy seats use nominal with two configured and degraded with three configured. Three healthy seats use nominal. Unconfigured C produces no attempt or skip record. Require council's vote thresholds, resolved dissent, same-HEAD evidence and the effective tier's verification gates.
```

In `skills/land/SKILL.md`, add this check after the existing verdict validation.

```markdown
- Validate the configured council primaries against same-round, same-tier, same-HEAD member receipts. Two healthy seats use nominal with two configured and degraded with three configured. Require 2/2 PASS in either case. Three healthy configured seats need >= 2/3 PASS with dissent resolved. Captain override requires at least two healthy reviewers. Require attempts/skips only for configured members, including T1 policy skips. Never count an unconfigured seat as unavailable.
```

Preserve legacy receipt handling, unavailable evidence, stale-head rejection and the effective T3 nominal-only exception.

In `skills/dispatch/quality-reviewer-prompt.md:9`, replace `full 3-seat branch loop` with `full configured council branch loop`.

Keep model identifiers out of harness and skill files. Use `shared fallback model` there. The exact Astra assignment belongs in provider tables and routing documentation.

- [ ] **Step 4 — Verify green and measure instruction payloads.**

```bash
wc -l -c AGENTS.md
test "$(wc -l < AGENTS.md)" -le 150
test "$(wc -c < AGENTS.md)" -le 24000
bash test/single-reviewer-council.sh
bash test/install.sh
bash test/claude-provider-routing.sh
bash test/council-effort.sh
git diff --check
```

Expected results are both source limits satisfied, all compiled host caps satisfied, `ALL SINGLE-REVIEWER COUNCIL TESTS PASSED` and exit 0 from every suite. The installer also enforces a strict under-24,000-byte rendered harness limit. Keep sufficient headroom for rendered headers by shortening duplicated prose if required.

- [ ] **Step 5 — Commit.**

```bash
git add AGENTS.md skills/council/SKILL.md skills/oneshot/SKILL.md \
  skills/land/SKILL.md skills/dispatch/quality-reviewer-prompt.md \
  test/single-reviewer-council.sh test/install.sh
git commit -m "feat(council): derive verdict modes from configured reviewer seats"
```

---

## Task 4: Refresh routing documentation and enforce active-file retirement

**Files**

- Modify `docs/skill-model-routing.md:7–17,19–45,47–64,66–90`.
- Modify `docs/post-merge-rollout.md:22`.
- Test `test/risk-tiers.sh:450–485,612–641,740–806`.
- Test `test/install.sh:2180–2245` and the concluding profile audit near `3790–3805`.

- [ ] **Step 1 — Tester writes the documentation and retirement guards.**

In `test/risk-tiers.sh:450–485`, preserve the A → B → C priority and captain precedence checks. Add the configured-seat phrases from Task 3, including the distinction between two-seat nominal and three-seat degraded. Keep all three source seat calibration checks at lines 612–641 because custom C remains supported.

Replace the old routing assertions at lines 756–803 with ordered role and skill checks.

```python
roles_doc = section(routing, "## Roles in every shipped policy")
skills_doc = section(routing, "## All 12 skills")

def table_row(table, name):
    matches = [
        line for line in table.splitlines()
        if line.startswith(f"| `{name}`")
    ]
    require(len(matches) == 1, f"expected one row for {name}")
    return matches[0]

def ordered(row, names):
    cursor = 0
    for name in names:
        position = row.find(name, cursor)
        require(position >= 0, f"missing or out-of-order {name}: {row}")
        cursor = position + len(name)

for role in ('designer', 'planner', 'implementer-deep', 'task-reviewer'):
    ordered(table_row(roles_doc, role),
            ('Opus 5.6', 'GPT 6.3 Astra', 'Gemini 4 Neon'))

ordered(table_row(roles_doc, 'driver'),
        ('Gemini 4 Neon', 'GPT 6.3 Astra', 'Opus 5.6'))
ordered(table_row(roles_doc, 'implementer'),
        ('Gemini 4 Neon', 'Sonnet 5.6', 'GPT 6.3 Astra'))

for role in ('scout', 'tester', 'patch'):
    ordered(table_row(roles_doc, role),
            ('Deepseek', 'Luna', 'Gemini Helium'))

ordered(table_row(roles_doc, 'reviewer-a'), ('Opus 5.6', 'GPT 6.3 Astra'))
ordered(table_row(roles_doc, 'reviewer-b'), ('Gemini 4 Neon', 'GPT 6.3 Astra'))
ordered(table_row(roles_doc, 'compaction'), ('Gemini Helium', 'Luna'))
require('| `reviewer-c`' not in roles_doc, 'shipped role table configures C')
```

Require the following per-skill terms in the 12 unique skill rows.

```python
skill_terms = {
    'codebase-design': ('designer', 'Opus 5.6', 'GPT 6.3 Astra', 'Neon'),
    'council': ('Opus 5.6', 'Gemini 4 Neon', 'GPT 6.3 Astra', 'xhigh'),
    'debug': ('Deepseek', 'Neon', 'Opus 5.6'),
    'dispatch': ('Deepseek', 'Neon', 'deep → Opus 5.6',
                 '`task-reviewer` → Opus 5.6', 'GPT 6.3 Astra'),
    'domain-modeling': ('designer', 'Opus 5.6', 'GPT 6.3 Astra', 'Neon'),
    'land': ('tester', 'Deepseek'),
    'make-ci-green': ('tester', 'Neon', 'Opus 5.6'),
    'oneshot': ('driver', 'owning skills'),
    'plan': ('planner', 'Opus 5.6', 'GPT 6.3 Astra', 'Neon'),
    'shape': ('designer', 'Opus 5.6', 'GPT 6.3 Astra', 'Neon'),
    'tdd': ('tester', 'Neon', 'deep → Opus 5.6'),
    'verify': ('tester', 'Deepseek', 'debug'),
}
for skill, terms in skill_terms.items():
    contains(table_row(skills_doc, skill), terms, f'{skill} routing')
require(sum(line.startswith('| `') for line in skills_doc.splitlines()) == 12,
        'expected exactly twelve skill rows')
```

Check the closed review section for `Opus 5.6`, `GPT 6.3 Astra`, `Gemini 4 Neon`, `mode=single`, `two configured`, `three configured` and the distinct-model rule. Check the portability section for the new standalone Antigravity deep route, Codex task route and shared pool names. Retain the existing retired GPT checks and risk-tier verification assertions.

Add a scratch-independent active-file scan to `test/install.sh` alongside the existing leakage audit. Construct prohibited terms from fragments to keep the test source clean.

```bash
python3 - "$ROOT" <<'PYRETIRED'
from pathlib import Path
import re
import sys

root = Path(sys.argv[1])
patterns = [
    r'\b' + 'fa' + r'ble\b',
    'claude-' + 'fa' + 'ble',
    r'\b' + 'hydro' + r'gen\b',
    'gemini-4-' + 'hydro' + 'gen',
    'claude-opus-5-' + '5',
    r'\bopus\s+5' + r'\.5\b',
    'thinking' + '_level',
]
retired = re.compile('|'.join(patterns), re.I)
paths = {root / 'AGENTS.md', root / 'install.sh'}
paths.update(root.glob('*.md'))
for directory in ('providers', 'agents', 'skills', 'docs', 'test'):
    for path in (root / directory).rglob('*'):
        if not path.is_file() or path.is_symlink():
            continue
        rel = path.relative_to(root)
        if rel.parts[:2] in {('docs', 'specs'), ('docs', 'plans')}:
            continue
        paths.add(path)

failures = []
for path in sorted(paths):
    data = path.read_bytes()
    if b'\0' in data:
        continue
    for number, line in enumerate(data.decode('utf-8', errors='replace').splitlines(), 1):
        if retired.search(line):
            failures.append(f'{path.relative_to(root)}:{number}: {line}')
if failures:
    raise SystemExit('\n'.join(failures))
print('ok: no retired model names, ids, pools or Gemini option keys in active files')
PYRETIRED
```

Change the existing generic model-ID leakage regex at `test/install.sh:2195` to cover `gemini-helium` as well as numbered Gemini IDs. Construct the retired Claude family alternative using adjacent shell string fragments, preserving its detection without embedding the retired word.

- [ ] **Step 2 — Tester demonstrates red.**

```bash
bash test/risk-tiers.sh
bash test/install.sh
```

Expected failures identify the old deep/task order, old skill assignments, absent standalone routes, and retired names in active routing and rollout documentation. Test code must contain no prohibited literal that triggers its own audit.

- [ ] **Step 3 — Implementer updates routing and rollout documents.**

In `docs/skill-model-routing.md`, retain the existing risk-tier escalation, draft ownership, effort ceiling and verification language. Revise T1 to select one healthy configured seat in A → B → optional C order and record only unselected configured seats.

Replace role-table lines 29–43 using the exact Task 2 role matrix. Spell out model names, catalog IDs, native providers and option keys. Include these additional notes.

- `reviewer-a` uses captain ladder precedence, then its backups in ascending order.
- `reviewer-b` uses balanced seat fallback with the same active-model distinctness check.
- Describe optional custom C outside the shipped role table.
- Retain the captain-ruling and design-transport rows.
- Helium uses explicit `thought_level=low` for scout/compaction and `thought_level=medium` for tester/patch.

Replace the all-skills introductory paragraph with:

> The recommended driver is Gemini 4 Neon at high, followed by GPT 6.3 Astra and Opus 5.6 at high. When the effective Risk Tier requires draft delegation, designer and planner use Opus 5.6, GPT 6.3 Astra and Gemini 4 Neon in that order. The driver retains conversation, approvals and canonical artifacts.

Use these assignments in the 12 skill rows, retaining each row’s in-session responsibilities.

| Skill | Delegated roles and primary assignments |
|---|---|
| `codebase-design` | `scout` → Deepseek. `designer` → Opus 5.6, GPT 6.3 Astra fallback, Neon last resort. Alternatives use distinct reachable designer families. |
| `council` | A/captain → Opus 5.6, B → Gemini 4 Neon, shared fallback → GPT 6.3 Astra. Council seats and fresh captain rulings use configured xhigh. |
| `debug` | `scout` and `tester` → Deepseek. Fixers → Neon or Opus 5.6 for resistant bugs. |
| `dispatch` | `tester` and `patch` → Deepseek. `implementer` → Neon. deep → Opus 5.6. `task-reviewer` → Opus 5.6, GPT 6.3 Astra, Gemini 4 Neon. |
| `domain-modeling` | `scout` → Deepseek. `designer` → Opus 5.6, GPT 6.3 Astra fallback, Neon last resort. |
| `land` | `tester` → Deepseek. Verification, council and CI use their owning skills. |
| `make-ci-green` | `tester` → Deepseek. Fixers → Neon or Opus 5.6. Preserve the test-running fixer restriction. |
| `oneshot` | The driver invokes owning skills. Preserve the prohibition on whole-pipeline delegation. |
| `plan` | `scout` → Deepseek. `planner` → Opus 5.6, GPT 6.3 Astra fallback, Neon last resort. |
| `shape` | `scout` → Deepseek. `designer` → Opus 5.6, GPT 6.3 Astra fallback, Neon last resort. |
| `tdd` | `tester` → Deepseek for red. `implementer` → Neon, deep → Opus 5.6 for green/refactor. |
| `verify` | `tester` → Deepseek. Failures route through `debug` and implementation seats. |

Replace the opening of the legacy compatibility paragraph with `Eight dispatched roles are required. Designer, planner and reviewer-c each require a primary iff mentioned.` Preserve legacy draft behavior.

Replace the closed review and availability prose with:

> Shipped task and council review use only Opus 5.6 (`claude-opus-5-6`), GPT 6.3 Astra (`gpt-6.3-astra`) and Gemini 4 Neon (`gemini-4-neon`). Task review uses high. Council seats and captain rulings may use xhigh. Sonnet, Helium, Luna and Deepseek have no shipped review route.
>
> A and B share Astra as fallback. Distinct active models prevent Astra from occupying both seats concurrently. Astra-only, Opus-only and Neon-only availability each use `mode=single`. OpenCode-only availability records SKIPPED/unavailable after configured attempts.
>
> Two healthy seats are nominal with two configured and degraded with three configured. Three healthy seats use nominal with at least two PASS votes and resolved dissent. An unconfigured C creates no dispatch, skip record or budget cost.

Retain the existing same-head vote, captain, green checks and unresolved finding requirements.

Replace the provider-path and standalone notes with:

> Opus 5.6 and Sonnet 5.6 use Claude Code and share `claude-code`. Neon and Helium use Antigravity and share `antigravity-gemini`. Astra and Luna use `codex`. Deepseek uses `opencode-go`. Obsolete ledger entries expire normally without rewriting unrelated state.
>
> Standalone Antigravity can reach `implementer-deep` through Gemini 4 Neon's last-resort rung. Standalone Codex can reach `task-reviewer` through GPT 6.3 Astra's fallback rung. Standalone Claude Code can use Opus for deep work and Sonnet for ordinary implementation fallback. OpenCode retains the scout, tester and patch pins. Operational terminal failures still stop the original role.

Preserve the existing selection, manifest, provider alias and legacy emergency-routing rules.

Replace `docs/post-merge-rollout.md:22` with:

```markdown
- [ ] Run `--verify` and `--doctor` for the same Flux roots. Check host instruction limits, native pins, delegate-only contracts, Opus 5.6 → GPT 6.3 Astra → Gemini 4 Neon draft/deep/task ladders, Neon → Sonnet 5.6 → Astra implementation, explicit Helium `thought_level`, four quota pools, A/B council with shared Astra fallback, six review-only backups, three recovery rows and the high/xhigh ceilings. Confirm the standalone Antigravity deep and Codex task-review routes and absence of retired routes.
```

If the active-file scan identifies a further live reference outside these mapped files, record its exact path and line, add a focused failing check if needed and route the corresponding active-file correction through the implementation worker. Leave historical specs and plans untouched.

- [ ] **Step 4 — Verify all eight suites and the complete local suite.**

```bash
set -e
bash test/all-profile-policy.sh
bash test/claude-provider-routing.sh
bash test/universal-routing.sh
bash test/council-effort.sh
bash test/single-reviewer-council.sh
bash test/design-planner-routing.sh
bash test/install.sh
bash test/risk-tiers.sh
wc -l -c AGENTS.md
test "$(wc -l < AGENTS.md)" -le 150
test "$(wc -c < AGENTS.md)" -le 24000
git diff --check
```

Have `tester` run the full local suite before Phase 5, returning compressed failures or a complete pass count.

```bash
failed=0
total=0
for suite in test/*.sh; do
  total=$((total + 1))
  printf '\n== %s ==\n' "$suite"
  if ! bash "$suite"; then
    printf 'FAIL %s\n' "$suite" >&2
    failed=$((failed + 1))
  fi
done
printf '\n%d suites, %d failed\n' "$total" "$failed"
test "$failed" -eq 0
```

Expected results are all eight targeted suites green, the active-file retirement success message, both AGENTS limits satisfied, no whitespace errors and `0 failed` across the full local suite.

- [ ] **Step 5 — Commit.**

```bash
git add docs/skill-model-routing.md docs/post-merge-rollout.md \
  test/risk-tiers.sh test/install.sh
git commit -m "docs(routing): document refreshed ladders and guard against retired routes"
```

---

## Completion criteria

- [ ] Six shipped profile bodies are byte-identical below their titles.
- [ ] Every generated provider combination retains the exact approved role, pool, backup and recovery policy through install, refresh, verification and doctor.
- [ ] Two-seat profiles and custom three-seat profiles pass. Missing optional primaries and duplicate configured council models fail before writes.
- [ ] Both healthy shipped seats yield nominal review. A three-seat profile losing one seat yields degraded review. Shared Astra availability yields single review.
- [ ] T1 configured-only skips, T2/T3 re-review, captain precedence, unresolved findings, same-HEAD evidence and the T3 nominal-only no-tests exception remain intact.
- [ ] Active files contain no retired model references or obsolete Gemini option keys. Historical documents remain untouched.
- [ ] Source and compiled instruction limits pass. The entire local suite is green before Phase 5.
- [ ] Flux reinstall remains deferred to post-merge Phase 7.

## Open Questions

The specification says any row mentioning `reviewer-c` requires a primary, while the existing designer/planner validator tracks role-table mentions only. Task 1 applies the stricter literal interpretation to explicit C reserve and backup references and leaves wildcard behavior unchanged.

The scout map does not establish whether the active-file scan will identify additional references outside the listed files. Task 4 deliberately reports exact matches before any further scoped corrections.

