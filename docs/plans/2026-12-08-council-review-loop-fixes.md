# Council Review Loop, Captaincy Fallback, and Severity Calibration Implementation Plan

> **For agentic workers:** REQUIRED SKILL: invoke the dispatch skill via the skill tool to implement this plan task-by-task. Execution is subagent-driven only: never execute inline. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Stop non-converging council loops by moving review roles to `gpt-6.1-sol`, keeping captaincy fallback on Claude, skipping the captain ruling on unanimous PASS in every tier, calibrating reviewer severity, and fencing round 2+ scope.

**Architecture:** Policy lives in three layers that must agree: the six identical provider profiles (`providers/*.md`), the byte-budgeted harness contract (`AGENTS.md`), and the operative skill and seat contracts (`skills/council`, `skills/oneshot`, `agents/reviewer-*.md`). Each task changes one layer together with the test assertions that pin it, so every commit is green on its own. `install.sh` needs no code change.

**Tech Stack:** Markdown contracts, bash test scripts with embedded Python 3 (`test/*.sh`), `install.sh`.

---

## Planner decisions for the driver

1. **Spec gap: the 23,800-byte budget.** `test/risk-tiers.sh:43` requires `AGENTS.md < 23800` bytes. The file is at 23,795 and the approved spec targets about 23,870. Task 2 raises that one assertion to `< 23900`; the hard `< 24000` and `<= 150` line caps are untouched. My hand count for the Task 2 edits is +80 bytes (23,875 total, 149 lines).
2. **`docs/assets/architecture.svg` is not edited.** Its only relevant wording is "Fresh review / captain ruling" and "Accepted findings: fix & recheck new commit", which does not contradict the unanimous-PASS skip. Task 6 pins that wording with a guard assertion.
3. **Kept unchanged on purpose:** the `council` skill frontmatter `description`, and profile prose lines 7, 8 and 10 (driver, draft and implementation text that other tests may pin).
4. **Sweep steps.** I was read-only and could not grep, so Tasks 1 and 2 each include one `grep` sweep with a classification rule to catch stale literals outside the windows the scout mapped.

## File Structure

| File | Responsibility in this change | Task |
| --- | --- | --- |
| `providers/{quad,tri,antigravity,claude,codex,opencode-go}.md` | Review rungs, backups, single-provider rows, prose | 1 |
| `test/all-profile-policy.sh`, `test/claude-provider-routing.sh`, `test/universal-routing.sh`, `test/council-effort.sh`, `test/single-reviewer-council.sh`, `test/install.sh` | Profile policy assertions | 1 |
| `AGENTS.md` | Captain ladder precedence, ruling trigger, `accept` bar | 2 |
| `skills/council/SKILL.md` | Severity calibration, round scope, fallback, merge, ruling | 3 |
| `skills/oneshot/SKILL.md` | Phase matrix, Risk Tiers narrative, Phase 6 steps 3-5 | 4 |
| `agents/reviewer-a.md`, `agents/reviewer-b.md`, `agents/reviewer-c.md` | Seat severity calibration, captain ruling mode | 5 |
| `README.md`, `docs/skill-model-routing.md` | User documentation | 6 |
| `test/risk-tiers.sh` | Contract assertions for Tasks 2-6 | 2-6 |

All commands run from the repository root on branch `fix/council-review-loops`.

---

### Task 1: Provider profiles and profile-policy tests

**Files:**
- Modify: `providers/quad.md`, `providers/tri.md`, `providers/antigravity.md`, `providers/claude.md`, `providers/codex.md`, `providers/opencode-go.md` (lines 11, 12, 17, 45, 49, 51, 56, 72, 76-81, 85, 89-91; identical in all six)
- Test: `test/all-profile-policy.sh:23-27,216-315`, `test/claude-provider-routing.sh:16-30,255-315`, `test/universal-routing.sh:45-90`, `test/council-effort.sh:60-95`, `test/single-reviewer-council.sh:110-160`, `test/install.sh:3360-3375,3590-3735`

- [ ] **Step 1: Write the failing tests** (`tester`, uncommitted)

**1a. `test/all-profile-policy.sh`**

Replace lines 23-25 with:

```python
ALLOWED_REVIEW_MODELS = {'claude-opus-5-5', 'gpt-6.1-sol', 'gemini-4-neon'}
CAPTAIN_FALLBACK_MODEL = 'claude-fable-5-2'
TASK_MODELS = {'claude-fable-5-2', 'gpt-6.2-astra', 'gpt-6.1-sol'}
CODEX_MODELS = {'gpt-6.2-sol', 'gpt-6.1-sol', 'gpt-6.2-astra', 'gpt-6-luna'}
COUNCIL_TUPLES = {
    ('claudeAgent', 'claude-opus-5-5', 'effort=xhigh'),
    ('claudeAgent', 'claude-fable-5-2', 'effort=xhigh'),
    ('codex', 'gpt-6.1-sol', 'reasoningEffort=xhigh'),
    ('antigravity', 'gemini-4-neon', 'thinking_level=xhigh'),
}
```

In the `reviewer-b` primary assert (lines 227-229) and the `task-reviewer` primary assert (lines 246-248), change both occurrences of `gpt-6.2-sol` to `gpt-6.1-sol` in each.

Replace the review-role loop body (lines 254-257) with:

```python
        if r['role'] in REVIEW_ROLES:
            captain_fallback = (r['role'], r['rung'], r['base_model']) == ('reviewer-a', 'fallback', CAPTAIN_FALLBACK_MODEL)
            assert r['base_model'] in ALLOWED_REVIEW_MODELS or captain_fallback, (
                f"[{name}] review role {r['role']} (rung {r['rung']}) has disallowed model: {r['model']}"
            )
```

Replace the backup model assert (lines 270-272) with:

```python
            captain_backup = roles == ['reviewer-a'] and row['base_model'] == CAPTAIN_FALLBACK_MODEL
            assert row['base_model'] in ALLOWED_REVIEW_MODELS or captain_backup, (
                f"[{name}] backup ladder review role has disallowed model: {row['line']}"
            )
```

Insert this block immediately before the `# Exact closed recovery set, including the sole Claude reviewer.` comment (line 288), at the same indentation as that comment:

```python
    # 8b. Captaincy stays on Claude first; GPT 6.1 Sol reviews, GPT 6.2 Sol never does.
    def ladder(role_name):
        return [(r['rung'], r['provider'], r['base_model'], r['effort']) for r in get_role_rows(role_name)]
    assert ladder('reviewer-a') == [
        ('primary', 'claudeAgent', 'claude-opus-5-5', 'effort=xhigh'),
        ('fallback', 'claudeAgent', 'claude-fable-5-2', 'effort=xhigh'),
        ('last-resort', 'antigravity', 'gemini-4-neon', 'thinking_level=xhigh'),
    ], f"[{name}] reviewer-a ladder must be Opus -> Fable -> Neon at xhigh, got {ladder('reviewer-a')}"
    assert ladder('reviewer-b') == [
        ('primary', 'codex', 'gpt-6.1-sol', 'reasoningEffort=xhigh'),
        ('fallback', 'antigravity', 'gemini-4-neon', 'thinking_level=xhigh'),
        ('last-resort', 'claudeAgent', 'claude-opus-5-5', 'effort=xhigh'),
    ], f"[{name}] reviewer-b ladder must be GPT 6.1 Sol -> Neon -> Opus, got {ladder('reviewer-b')}"
    assert ladder('reviewer-c') == [
        ('primary', 'antigravity', 'gemini-4-neon', 'thinking_level=xhigh'),
        ('fallback', 'claudeAgent', 'claude-opus-5-5', 'effort=xhigh'),
        ('last-resort', 'codex', 'gpt-6.1-sol', 'reasoningEffort=xhigh'),
    ], f"[{name}] reviewer-c ladder must be Neon -> Opus -> GPT 6.1 Sol, got {ladder('reviewer-c')}"
    assert ladder('task-reviewer') == [
        ('primary', 'codex', 'gpt-6.1-sol', 'reasoningEffort=high'),
        ('fallback', 'codex', 'gpt-6.2-astra', 'reasoningEffort=high'),
        ('last-resort', 'claudeAgent', 'claude-fable-5-2', 'effort=high'),
    ], f"[{name}] task-reviewer ladder must be GPT 6.1 Sol -> Astra -> Fable at high, got {ladder('task-reviewer')}"
    assert [(r['order'], r['roles_raw'], r['provider'], r['base_model'], r['effort']) for r in backup_ladder] == [
        ('3', 'task-reviewer', 'codex', 'gpt-6.1-sol', 'reasoningEffort=high'),
        ('4', 'task-reviewer', 'codex', 'gpt-6.2-astra', 'reasoningEffort=high'),
        ('5', 'task-reviewer', 'claudeAgent', 'claude-fable-5-2', 'effort=high'),
        ('6', 'reviewer-a,reviewer-b,reviewer-c', 'claudeAgent', 'claude-opus-5-5', 'effort=xhigh'),
        ('7', 'reviewer-a', 'claudeAgent', 'claude-fable-5-2', 'effort=xhigh'),
        ('8', 'reviewer-a,reviewer-b,reviewer-c', 'codex', 'gpt-6.1-sol', 'reasoningEffort=xhigh'),
        ('9', 'reviewer-a,reviewer-b,reviewer-c', 'antigravity', 'gemini-4-neon', 'thinking_level=xhigh'),
    ], f"[{name}] backup ladder must be the seven review-only rows with reviewer-a-only Fable at order 7"
    fable_council_rows = [r for r in all_rows
                          if r['base_model'] == CAPTAIN_FALLBACK_MODEL and r['effort'] == 'effort=xhigh']
    assert len(fable_council_rows) == 3, (
        f"[{name}] Fable xhigh must appear exactly on reviewer-a fallback, the reviewer-a backup and single-provider recovery"
    )
    for r in fable_council_rows:
        assert (r.get('role') == 'reviewer-a' or r.get('roles') == ['reviewer-a']
                or r['section'] == 'Single-provider review'), (
            f"[{name}] Fable council row must be scoped to reviewer-a: {r['line']}"
        )
    review_rows = ([r for r in roles_table if r['role'] in REVIEW_ROLES | {'task-reviewer'}]
                   + backup_ladder + single_provider_review)
    for r in review_rows:
        assert r['base_model'] != 'gpt-6.2-sol', f"[{name}] gpt-6.2-sol must not review: {r['line']}"
    non_review_rows = [r for r in roles_table if r['role'] not in REVIEW_ROLES | {'task-reviewer'}]
    for r in non_review_rows:
        assert r['base_model'] != 'gpt-6.1-sol', f"[{name}] gpt-6.1-sol is review-only: {r['line']}"
    assert sum(r['base_model'] == 'gpt-6.2-sol' for r in non_review_rows) == 5, (
        f"[{name}] gpt-6.2-sol must stay on the five driver/draft/implementation fallbacks"
    )
```

Replace the single-provider set assert (lines 289-291) with:

```python
    assert {(r['provider'], r['base_model']) for r in single_provider_review} == {
        ('claudeAgent', 'claude-opus-5-5'), ('claudeAgent', 'claude-fable-5-2'),
        ('antigravity', 'gemini-4-neon'), ('codex', 'gpt-6.1-sol')}, f"[{name}] incorrect single-provider recovery set"
```

Replace line 311 with:

```python
                assert (row['provider'], row['base_model'], eff) in COUNCIL_TUPLES, row['line']
```

**1b. `test/claude-provider-routing.sh`**

Add `import fnmatch` on the line before `import itertools` (line 16).

Replace lines 28-29 with:

```python
ALLOWED_REVIEW_MODELS = {'claude-opus-5-5', 'gpt-6.1-sol', 'gemini-4-neon'}
CAPTAIN_FALLBACK_MODEL = 'claude-fable-5-2'
TASK_MODELS = {'claude-fable-5-2', 'gpt-6.2-astra', 'gpt-6.1-sol'}
COUNCIL_TUPLES = {
    ('claudeAgent', 'claude-opus-5-5', 'effort=xhigh'),
    ('claudeAgent', 'claude-fable-5-2', 'effort=xhigh'),
    ('codex', 'gpt-6.1-sol', 'reasoningEffort=xhigh'),
    ('antigravity', 'gemini-4-neon', 'thinking_level=xhigh'),
}
```

Replace line 262 (the single `check(b['base_model'] in (TASK_MODELS if ...` line) with, at the same indentation:

```python
        if b['roles'] == ['task-reviewer']:
            permitted = TASK_MODELS
        elif b['roles'] == ['reviewer-a']:
            permitted = ALLOWED_REVIEW_MODELS | {CAPTAIN_FALLBACK_MODEL}
        else:
            permitted = ALLOWED_REVIEW_MODELS
        check(b['base_model'] in permitted, f"[{name}] backup ladder review model must be in {sorted(permitted)}, got {b['model']}")
```

On lines 271 and 273, change `gpt-6.2-sol` to `gpt-6.1-sol` (both occurrences on each line).

Insert after line 275 (the `council models must be distinct` check), at function-body indentation:

```python
    # 6b. Captaincy fallback stays on Claude: Seat A falls back to Fable on its own quota pool,
    # and Seat A backups ascend Opus -> Fable -> GPT 6.1 Sol -> Neon.
    def pool_of(provider, model):
        for p in pools:
            if p['provider'] == provider and fnmatch.fnmatchcase(model, p['models']):
                return p['pool']
        return f'{provider}/{model}'
    rev_a_fb = get_role_rung('reviewer-a', 'fallback')
    if rev_a_fb:
        check((rev_a_fb['provider'], rev_a_fb['base_model'], rev_a_fb['effort'], rev_a_fb['family'])
              == ('claudeAgent', 'claude-fable-5-2', 'effort=xhigh', 'anthropic'),
              f"[{name}] reviewer-a fallback must be claudeAgent/claude-fable-5-2 effort=xhigh, got {rev_a_fb['line']}")
        check(pool_of(rev_a_fb['provider'], rev_a_fb['base_model']) == 'claude-fable',
              f"[{name}] reviewer-a fallback must resolve to the claude-fable pool")
    check(pool_of('claudeAgent', 'claude-opus-5-5') == 'claude-code',
          f"[{name}] Opus must resolve to claude-code so an Opus 429 leaves claude-fable eligible")
    def seat_backups(seat):
        return [(b['provider'], b['base_model']) for b in sorted(backups, key=lambda b: int(b['order']))
                if seat in b['roles']]
    check(seat_backups('reviewer-a') == [
        ('claudeAgent', 'claude-opus-5-5'), ('claudeAgent', 'claude-fable-5-2'),
        ('codex', 'gpt-6.1-sol'), ('antigravity', 'gemini-4-neon')],
        f"[{name}] reviewer-a backups must ascend Opus, Fable, GPT 6.1 Sol, Neon, got {seat_backups('reviewer-a')}")
    for seat in ('reviewer-b', 'reviewer-c'):
        check(seat_backups(seat) == [
            ('claudeAgent', 'claude-opus-5-5'), ('codex', 'gpt-6.1-sol'), ('antigravity', 'gemini-4-neon')],
            f"[{name}] {seat} backups must exclude Fable, got {seat_backups(seat)}")
```

Replace lines 277-282 with:

```python
    for r in roles:
        if r['role'] == 'task-reviewer': check(r['base_model'] in TASK_MODELS, r['line'])
        if r['role'] in REVIEW_ROLES:
            captain_fallback = (r['role'], r['rung'], r['base_model']) == ('reviewer-a', 'fallback', CAPTAIN_FALLBACK_MODEL)
            check(r['base_model'] in ALLOWED_REVIEW_MODELS or captain_fallback,
                  f"[{name}] review role {r['role']} (rung {r['rung']}) has disallowed model: {r['model']}")
    for sr in single_reviews:
        check(sr['base_model'] in ALLOWED_REVIEW_MODELS | {CAPTAIN_FALLBACK_MODEL},
              f"[{name}] single-provider review has disallowed model: {sr['model']}")
```

Replace line 310 with:

```python
                check((r['provider'], r['base_model'], eff) in COUNCIL_TUPLES, r['line'])
```

**1c. `test/universal-routing.sh`**

Replace the fixture tuple (lines 49-52) with:

```python
for fixture in (
    '| 3 | task-reviewer | codex | gpt-6.1-sol | reasoningEffort=high |',
    '| codex | gpt-6.1-sol | reasoningEffort=xhigh |',
    '| driver | fallback | codex | gpt-6.2-sol | reasoningEffort=high |',
    '| implementer | primary | antigravity | gemini-4-neon | thinking_level=high | google |',
):
```

On lines 64 and 65, change every `gpt-6.2-sol` to `gpt-6.1-sol`. Leave line 67 (driver fallback) unchanged.

Replace line 68 with:

```python
invoke(base.replace('| reviewer-c | primary | antigravity | gemini-4-neon | thinking_level=xhigh | google |', '| reviewer-c | primary | codex | gpt-6.1-sol | reasoningEffort=xhigh | openai |'), 1, 'share primary model gpt-6.1-sol')
```

Replace lines 72-85 with:

```python
allowed = {'gpt-6.1-sol', 'claude-opus-5-5', 'gemini-4-neon'}
captain_only = {'claude-fable-5-2'}
task_allowed = {'gpt-6.1-sol', 'gpt-6.2-astra', 'claude-fable-5-2'}
non_review_sol = 0
section = 'roles'
for line in base.splitlines():
    if line.startswith('## '): section = line[3:]
    cells = [c.strip() for c in line.split('|')[1:-1]]
    if not cells: continue
    if section == 'Backup ladder' and cells[0].isdigit():
        if cells[1] == '*' or any(r.startswith('reviewer-') or r == 'task-reviewer' for r in cells[1].split(',')):
            permitted = task_allowed if cells[1] == 'task-reviewer' else ((allowed | captain_only) if cells[1] == 'reviewer-a' else allowed)
            assert cells[3] in permitted, line
    elif section == 'Single-provider review' and cells[0] not in ('provider', '---'):
        assert (cells[0], cells[1]) in {('claudeAgent', 'claude-opus-5-5'), ('claudeAgent', 'claude-fable-5-2'), ('antigravity', 'gemini-4-neon'), ('codex', 'gpt-6.1-sol')}, line
    elif len(cells) == 7 and cells[0] in ('task-reviewer', 'reviewer-a', 'reviewer-b', 'reviewer-c'):
        permitted = task_allowed if cells[0] == 'task-reviewer' else ((allowed | captain_only) if cells[:2] == ['reviewer-a', 'fallback'] else allowed)
        assert cells[3] in permitted, line
    elif len(cells) == 7 and cells[1] in ('primary', 'fallback', 'last-resort'):
        assert cells[3] != 'gpt-6.1-sol', line
        non_review_sol += cells[3] == 'gpt-6.2-sol'
assert non_review_sol == 5, non_review_sol
```

**1d. `test/council-effort.sh`**

Replace lines 63-65 with:

```python
# Exclusively council reviewer backup rows may use xhigh.
review_backup = quad + '\n## Backup ladder\n| 19 | reviewer-a,reviewer-b,reviewer-c | codex | gpt-6.1-sol | reasoningEffort=xhigh | openai | ok |\n'
expect_ok(review_backup, 'reviewer-only backup')

# The reviewer-a-only Fable captaincy backup is council-only and may use xhigh.
assert '| 7 | reviewer-a | claudeAgent | claude-fable-5-2 | effort=xhigh | anthropic | ok |' in quad, 'missing shipped reviewer-a-only Fable xhigh backup row'
assert '| reviewer-a | fallback | claudeAgent | claude-fable-5-2 | effort=xhigh | anthropic | ok |' in quad, 'missing shipped reviewer-a Fable xhigh fallback rung'
expect_ok(quad, 'shipped reviewer-a-only Fable xhigh backup')
captain_backup = quad + '\n## Backup ladder\n| 20 | reviewer-a | claudeAgent | claude-fable-5-2 | effort=xhigh | anthropic | ok |\n'
expect_ok(captain_backup, 'appended reviewer-a-only Fable xhigh backup')
```

On line 81 and on line 89, change `| 9 |` to `| 19 |` and `gpt-6.2-sol` to `gpt-6.1-sol`. Order 9 is now a shipped row, so the fixtures must not collide with it.

**1e. `test/single-reviewer-council.sh`**

After line 114 (the `pass "AGENTS.md stays within 24000 byte limit ..."` line) add:

```bash
agents_lines="$(wc -l <"$AGENTS_MD")"
[ "$agents_lines" -le 150 ] || fail "AGENTS.md line count ($agents_lines) exceeds 150 limit"
pass "AGENTS.md stays within 150 line limit ($agents_lines lines)"
```

Replace lines 137-141 with:

```bash
  # 5c. Antigravity retains Neon; Codex reviews on GPT 6.1 Sol only; Claude keeps Fable as Seat A recovery
  echo "$sp_text" | grep -qE '\|[[:space:]]*antigravity[[:space:]]*\|[[:space:]]*gemini-4-neon[[:space:]]*\|' || \
    fail "providers/$prof.md Single-provider review table missing Antigravity Neon"
  echo "$sp_text" | grep -qE '\|[[:space:]]*codex[[:space:]]*\|[[:space:]]*gpt-6\.1-sol[[:space:]]*\|' || \
    fail "providers/$prof.md Single-provider review table missing Codex GPT 6.1 Sol"
  if echo "$sp_text" | grep -qF 'gpt-6.2-sol'; then
    fail "providers/$prof.md Single-provider review table must not carry gpt-6.2-sol"
  fi
  echo "$sp_text" | grep -qE '\|[[:space:]]*claudeAgent[[:space:]]*\|[[:space:]]*claude-fable-5-2[[:space:]]*\|[[:space:]]*effort=xhigh[[:space:]]*\|' || \
    fail "providers/$prof.md Single-provider review table missing the reviewer-a Fable recovery row"
  echo "$sp_text" | grep -qF 'captaincy recovery only' || \
    fail "providers/$prof.md Single-provider review prose must scope Fable to reviewer-a captaincy recovery"
```

On line 148 change the comment to `# 5e. 3 Primary review seats remain distinct: Opus, GPT 6.1 Sol, Neon`. On line 154 change `'reviewer-b': 'gpt-6.2-sol'` to `'reviewer-b': 'gpt-6.1-sol'`. On line 158 change `(Opus/Sol/Neon permitted,` to `(Opus/GPT 6.1 Sol/Neon plus reviewer-a Fable recovery permitted,`.

**1f. `test/install.sh`**

- Line 3365: change both `gpt-6.2-sol` to `gpt-6.1-sol`.
- Lines 3367-3368: change all three `gpt-6.2-sol` to `gpt-6.1-sol` (two in the awk program, one in the `codex gpt-6.2-sol: effort above high` diagnostic).
- Line 3597: replace with

```bash
        if ((p == "claude" || p == "claudeAgent") && n != 2) print "single-provider review lists " n " model(s) for " p " (expected 2)"
```

- Line 3607: replace with the block below (the first line replaces 3607; keep 3608 after it, then add the rest before `return 0`):

```bash
  [ "$(seat_cell "$md" reviewer-b 5)" = "gpt-6.1-sol" ] || fail "$label seat B is GPT 6.1 Sol"
```

```bash
  profile_rows "$md" roles | grep -qxF 'reviewer-a|fallback|claudeAgent|claude-fable-5-2|effort=xhigh|anthropic|ok' || fail "$label seat A falls back to Fable xhigh"
  profile_rows "$md" roles | grep -qxF 'reviewer-c|last-resort|codex|gpt-6.1-sol|reasoningEffort=xhigh|openai|ok' || fail "$label seat C last-resort is GPT 6.1 Sol"
  profile_rows "$md" "Backup ladder" | grep -qxF '7|reviewer-a|claudeAgent|claude-fable-5-2|effort=xhigh|anthropic|ok' || fail "$label carries the reviewer-a-only Fable backup"
  if { profile_rows "$md" roles | grep -E '^(task-reviewer|reviewer-[abc])[|]'; cat "$TMPROOT/cp-backup.txt" "$TMPROOT/cp-single.txt"; } | grep -qF 'gpt-6.2-sol'; then fail "$label keeps gpt-6.2-sol out of review rows"; fi
  if profile_rows "$md" roles | grep -vE '^(task-reviewer|reviewer-[abc])[|]' | grep -qF 'gpt-6.1-sol'; then fail "$label keeps gpt-6.1-sol out of non-review rows"; fi
  profile_rows "$md" "Quota pools" >"$TMPROOT/cp-pools.txt"
  awk -F '|' '$1 == "claude-fable" && $2 == "claudeAgent" && $3 == "claude-fable*" { fable = NR } $1 == "claude-code" && $2 == "claudeAgent" && $3 == "*" { code = NR } END { exit !(fable && code && fable < code) }' "$TMPROOT/cp-pools.txt" || fail "$label resolves Seat A Fable fallback to the claude-fable pool ahead of claude-code"
```

- Line 3628: `'task-reviewer|primary|codex|gpt-6.1-sol|reasoningEffort=high|openai|ok' \`
- Line 3634: `'reviewer-b|primary|codex|gpt-6.1-sol|reasoningEffort=xhigh|openai|ok' \`
- After line 3632 (`reviewer-a|primary|...`) add two list entries:

```bash
      'reviewer-a|fallback|claudeAgent|claude-fable-5-2|effort=xhigh|anthropic|ok' \
      'reviewer-c|last-resort|codex|gpt-6.1-sol|reasoningEffort=xhigh|openai|ok' \
```

- Replace the three whitelist awk programs (lines 3652-3663) with:

```bash
    awk -F '|' '
      $1 ~ /^reviewer-[abc]$/ && $4 != "claude-opus-5-5" && $4 != "gemini-4-neon" && $4 != "gpt-6.1-sol" && !($1 == "reviewer-a" && $2 == "fallback" && $4 == "claude-fable-5-2") {
        print "forbidden policy reviewer model in roles: " $0
      }' "$TMPROOT/cp-roles.txt" >>"$TMPROOT/cp-bad.txt"
    awk -F '|' '
      ($2 == "*" || $2 ~ /(^|,)reviewer-[abc](,|$)/) && $4 != "claude-opus-5-5" && $4 != "gemini-4-neon" && $4 != "gpt-6.1-sol" && !($2 == "reviewer-a" && $4 == "claude-fable-5-2") {
        print "forbidden policy reviewer model in backup: " $0
      }' "$TMPROOT/cp-backup.txt" >>"$TMPROOT/cp-bad.txt"
    awk -F '|' '
      $1 != "provider" && $1 != "---" && !(($1 == "codex" && $2 == "gpt-6.1-sol") || (($1 == "claude" || $1 == "claudeAgent") && ($2 == "claude-opus-5-5" || $2 == "claude-fable-5-2")) || ($1 == "antigravity" && $2 == "gemini-4-neon")) {
        print "forbidden policy model in single-provider review: " $0
      }' "$TMPROOT/cp-single.txt" >>"$TMPROOT/cp-bad.txt"
```

- Line 3727: change both `gpt-6.2-sol` to `gpt-6.1-sol`.
- Leave unchanged: line 3714 (driver row fixture), the `two-fam.md` heredoc (lines 3734-3750) and lines 3772-3773 (custom profile, not shipped policy).

**1g. Sweep for stragglers.** Run:

```bash
grep -n 'gpt-6\.2-sol' test/*.sh
```

Classification rule: a hit must change to `gpt-6.1-sol` only when it asserts or mutates a shipped-profile review row (`task-reviewer` primary or backup order 3, `reviewer-b` primary, `reviewer-c` last-resort, a council backup row, or the codex single-provider row). Hits on `driver`, `designer`, `planner`, `implementer`, `implementer-deep`, on fixture rows the test builds itself, and on custom profiles (`two-fam.md`) stay. Apply the rule to any hit not listed in 1a-1f.

- [ ] **Step 2: Run the tests to verify they fail**

```bash
for t in all-profile-policy claude-provider-routing universal-routing council-effort single-reviewer-council install; do
  bash "test/$t.sh" >/tmp/red-$t.log 2>&1; echo "$t exit=$?"; tail -n 3 /tmp/red-$t.log
done
```

Expected: all six exit non-zero.
- `all-profile-policy`: `AssertionError` from `validate_profile_policy` on `quad.md` (first trip: the `task-reviewer` `TASK_MODELS` assert).
- `claude-provider-routing`: `Suite Summary: 22 checks run, 1 passed, 21 failed.`
- `universal-routing`: `AssertionError: missing live mutation fixture: | 3 | task-reviewer | codex | gpt-6.1-sol | reasoningEffort=high |`
- `council-effort`: `AssertionError: missing shipped reviewer-a-only Fable xhigh backup row`
- `single-reviewer-council`: `FAIL: providers/quad.md Single-provider review table missing Codex GPT 6.1 Sol`
- `install`: fails at `80b: backup row effort=max exits 1 (got 0)`

- [ ] **Step 3: Update the six provider profiles** (`implementer`)

Apply every edit below identically to `providers/quad.md`, `providers/tri.md`, `providers/antigravity.md`, `providers/claude.md`, `providers/codex.md` and `providers/opencode-go.md`.

Line 11, replace `GPT Sol, then GPT Astra` with `GPT 6.1 Sol, then GPT Astra`.

Line 12, replace the whole line with:

```markdown
- **Council:** Opus 5.5 is preferred captain (A) at `effort=xhigh`, GPT 6.1 Sol is Seat B at `reasoningEffort=xhigh`, and Gemini 4 Neon is Seat C at `thinking_level=xhigh`. Seat A falls back to Claude Fable 5.2 at `effort=xhigh` before any non-Claude rung; Fable in council is `reviewer-a` captaincy recovery only. Council fallbacks, backups and captain rulings use only these models and efforts. GPT 6.2 Sol stays on driver, draft and implementation fallbacks and never reviews; GPT 6.1 Sol handles council and task review only. Simultaneously active models stay distinct; self-review is allowed and unavailable members are skipped.
```

Line 17, two substring replacements:
- `driver last-resort, and the review captain.` becomes `driver last-resort, and the review captain (Opus, then Fable as the Seat A fallback).`
- `Codex carries driver/designer/planner/deep fallbacks, operational fallbacks/last-resort, Sol council review, and Sol/Astra task review.` becomes `Codex carries GPT 6.2 Sol driver/designer/planner/deep fallbacks, operational fallbacks/last-resort, GPT 6.1 Sol council review, and GPT 6.1 Sol/Astra task review.`

Role table, replace these four rows (lines 45, 49, 51, 56):

```markdown
| task-reviewer | primary | codex | gpt-6.1-sol | reasoningEffort=high | openai | ok |
| reviewer-a | fallback | claudeAgent | claude-fable-5-2 | effort=xhigh | anthropic | ok |
| reviewer-b | primary | codex | gpt-6.1-sol | reasoningEffort=xhigh | openai | ok |
| reviewer-c | last-resort | codex | gpt-6.1-sol | reasoningEffort=xhigh | openai | ok |
```

Line 72, append to the end of the paragraph: `` `reviewer-a` walks its ladder, then its rows here, in ascending `order` (captain ladder precedence); the `claude-fable-5-2` row is `reviewer-a` only.``

Backup ladder, replace the six data rows (lines 76-81) with:

```markdown
| 3 | task-reviewer | codex | gpt-6.1-sol | reasoningEffort=high | openai | ok |
| 4 | task-reviewer | codex | gpt-6.2-astra | reasoningEffort=high | openai | ok |
| 5 | task-reviewer | claudeAgent | claude-fable-5-2 | effort=high | anthropic | ok |
| 6 | reviewer-a,reviewer-b,reviewer-c | claudeAgent | claude-opus-5-5 | effort=xhigh | anthropic | ok |
| 7 | reviewer-a | claudeAgent | claude-fable-5-2 | effort=xhigh | anthropic | ok |
| 8 | reviewer-a,reviewer-b,reviewer-c | codex | gpt-6.1-sol | reasoningEffort=xhigh | openai | ok |
| 9 | reviewer-a,reviewer-b,reviewer-c | antigravity | gemini-4-neon | thinking_level=xhigh | google | ok |
```

Line 85, append to the end of the paragraph: `` `claude-fable-5-2` here is `reviewer-a` captaincy recovery only: a Claude-only host stays in `mode=single` and never opens a second concurrent Fable seat.``

Single-provider table, replace the three data rows (lines 89-91) with:

```markdown
| claudeAgent | claude-opus-5-5 | effort=xhigh | anthropic | ok |
| claudeAgent | claude-fable-5-2 | effort=xhigh | anthropic | ok |
| codex | gpt-6.1-sol | reasoningEffort=xhigh | openai | ok |
| antigravity | gemini-4-neon | thinking_level=xhigh | google | ok |
```

Do not touch any other row, `## Quota pools`, or `install.sh`.

- [ ] **Step 4: Run the tests to verify they pass**

```bash
for f in providers/*.md; do git diff "$f" | grep '^[+-][^+-]' | sha256sum; done | sort -u | wc -l
```

Expected: `1` (all six files received the identical change).

```bash
for t in all-profile-policy claude-provider-routing universal-routing council-effort single-reviewer-council install council-availability design-planner-routing scheduled-tasks; do
  bash "test/$t.sh" >/tmp/green-$t.log 2>&1; echo "$t exit=$?"
done
```

Expected: every line ends `exit=0`. If one of the three unchanged suites fails on a stale review-row literal, return it to the `tester` under the 1g classification rule; do not weaken the assertion.

- [ ] **Step 5: Commit**

```bash
git add providers/quad.md providers/tri.md providers/antigravity.md providers/claude.md providers/codex.md providers/opencode-go.md \
  test/all-profile-policy.sh test/claude-provider-routing.sh test/universal-routing.sh test/council-effort.sh test/single-reviewer-council.sh test/install.sh
git commit -m "fix(harness): review on gpt-6.1-sol and keep captaincy fallback on Claude"
```

---

### Task 2: `AGENTS.md` contract (byte-budgeted)

**Files:**
- Modify: `AGENTS.md:52,107,108,113,115`
- Test: `test/risk-tiers.sh:43-44,71`

- [ ] **Step 1: Write the failing test** (`tester`, uncommitted)

In `test/risk-tiers.sh`, replace lines 43-44 with:

```python
require(len(agents.encode("utf-8")) < 23900,
        "AGENTS.md exceeds council-loop byte budget")
```

Insert after line 71 (the `), "harness nominal dissent gate")` line):

```python

balanced_rule = next(line for line in section(agents, "## Routing Rules").splitlines()
                     if line.startswith("- **Balanced seat fallback:**"))
contains(balanced_rule, (
    "`reviewer-a` walks its ladder in order, then backups by `order`",
    "other seats select a remaining rung or matching backup in the least-dispatched pool",
), "harness captain ladder precedence")
contains(section(agents, "## Council Contract"), (
    "FAIL requires a red",
    "in every tier, after the driver's severity check, if any seat voted FAIL or any red exists (else skip; valid yellows auto-defer), driver dispatches a **captain ruling**",
    "`accept` (blocking in-scope defect): fix before PASS in all modes",
    "each `defer` or auto-deferral adds `backlog: <finding line> (<reason>)`",
), "harness ruling trigger and blocking accept bar")
for retired in ("red/yellow finding exists", "(any severity)", "tier-policy auto-deferral"):
    require(retired not in agents, f"AGENTS.md retains retired council wording: {retired}")
```

Sweep for other tests pinning the retired wording:

```bash
grep -n 'any severity\|tier-policy auto-deferral\|red/yellow finding exists\|a council seat selects' test/*.sh
```

Expected: hits only in the block just added. Any other hit that reads `AGENTS.md` or an installed harness must be updated to the new wording from Step 3.

- [ ] **Step 2: Run the test to verify it fails**

Run: `bash test/risk-tiers.sh`
Expected: FAIL with ``AssertionError: harness captain ladder precedence: missing '`reviewer-a` walks its ladder in order, then backups by `order`'``

- [ ] **Step 3: Edit `AGENTS.md`** (`implementer`; five in-place substring replacements, no new lines)

| Line | Replace | With |
| --- | --- | --- |
| 52 | ``alternate, a council seat selects a remaining rung`` | ``alternate, `reviewer-a` walks its ladder in order, then backups by `order`; other seats select a remaining rung`` |
| 107 | ``blue nit on request only). No praise/scope creep.`` | ``blue nit on request only); FAIL requires a red. No praise/scope creep.`` |
| 108 | ``under `T3`, if any seat voted FAIL or any red/yellow finding exists, and under `T1`/`T2`, if any seat voted FAIL or any red exists, driver dispatches`` | ``in every tier, after the driver's severity check, if any seat voted FAIL or any red exists (else skip; valid yellows auto-defer), driver dispatches`` |
| 113 | `` `accept` (any severity): fix`` | `` `accept` (blocking in-scope defect): fix`` |
| 115 | ``each `defer` or tier-policy auto-deferral adds`` | ``each `defer` or auto-deferral adds`` |

- [ ] **Step 4: Run the tests and the size check**

```bash
wc -c AGENTS.md; wc -l AGENTS.md
```

Expected: about `23875` bytes (must be `< 23900`) and `149` lines. If the byte count is `>= 23900`, apply this one trim on line 108 and re-measure: replace `in every tier, after the driver's severity check,` with `after the driver's severity check,` and make the same change in the Step 1 literal.

```bash
for t in risk-tiers t3-harness-alignment single-reviewer-council claude-provider-routing; do
  bash "test/$t.sh" >/tmp/green-$t.log 2>&1; echo "$t exit=$?"
done
```

Expected: every line ends `exit=0`. `risk-tiers.sh` also proves the installed `HARNESS.md` is byte-identical to `AGENTS.md` and under 24,000 bytes.

- [ ] **Step 5: Commit**

```bash
git add AGENTS.md test/risk-tiers.sh
git commit -m "fix(harness): captain ladder precedence and uniform ruling trigger in AGENTS.md"
```

---

### Task 3: `skills/council/SKILL.md`

**Files:**
- Modify: `skills/council/SKILL.md:14,45-60,66-82,83-94,96-130,148,172,186`
- Test: `test/risk-tiers.sh:412-493`

- [ ] **Step 1: Write the failing test** (`tester`, uncommitted)

In `test/risk-tiers.sh`:

Append these literals to the end of the `request` tuple (before `), "tier council seating")`):

```python
    "Round scope: full | delta",
    "Never vote FAIL with zero red findings",
    "is red, never yellow",
    "the first post-escalation T3 round",
    "`<reviewed-head>..HEAD`",
    "only as a genuine red showstopper with a concrete failing scenario",
```

Insert after the `request` block:

```python
fallback = section(council, "## Fallback mechanics")
contains(fallback, (
    "Captain ladder precedence (`reviewer-a` only)",
    "`soft_cap_counts` never reorders `reviewer-a`",
    "The same order resolves the captain-ruling rung",
    "Balanced seat fallback (`reviewer-b`, `reviewer-c`)",
    "captain-seat recovery only",
), "council captain ladder precedence")
require(
    fallback.index("Captain ladder precedence (`reviewer-a` only)")
    < fallback.index("Balanced seat fallback (`reviewer-b`, `reviewer-c`)"),
    "captain ladder precedence must come before balanced seat fallback",
)
```

Append to the `merge` tuple:

```python
    "In every tier (`T1`, `T2`, `T3`)",
    "backlog: <finding line> (auto-deferred: T3 unanimous PASS)",
```

Append to the `ruling` tuple:

```python
    "Ruling skipped (costs 0)",
    "every active seat voted PASS",
    "A unanimous-PASS round never bounces into a fixer round on yellow findings",
    "accept = blocking in-scope bug, regression, broken guardrail, or spec/plan",
    "the default for valid yellows",
    "Accept only what must block this merge",
    "ends the review loop",
    "The same supersession applies to a `T3 unanimous PASS` auto-deferral",
```

Insert after the `ruling` block:

```python
for retired in (
    "accept = real and in scope (any severity)",
    "T3: if any seat voted FAIL or any red/yellow finding exists",
    "T3 retains the existing handling of red and yellow findings",
):
    require(retired not in council, f"council retains retired wording: {retired}")
```

Append to the `verdict` tuple: `"auto-deferred: T3 unanimous PASS",`

Append to the `rounds` tuple:

```python
    "Round scope: full | delta",
    "The first post-escalation round reviews the full branch diff against its base",
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `bash test/risk-tiers.sh`
Expected: FAIL with `AssertionError: tier council seating: missing 'Round scope: full | delta'`

- [ ] **Step 3: Edit `skills/council/SKILL.md`** (`implementer`)

**3.1** Line 14: replace `same-model alternate, balanced seat fallback, seat distinctness` with `same-model alternate, captain ladder precedence, balanced seat fallback, seat distinctness`.

**3.2** In the reviewer instruction block, after the line `    red = bug, yellow = risk, blue = nit (nits only if requested)` add the line:

```
    FAIL requires at least one red; a yellow-only review returns PASS
```

**3.3** Replace the paragraph on line 60 (`Add a tier-specific instruction to T1/T2 seat briefs: ... every tier.`) with:

```markdown
Add this severity calibration to every seat brief in every tier (`T1`, `T2`, `T3`): FAIL only for red blocking findings. Any in-scope functional bug, regression, broken guardrail, security/data-loss defect, or spec/plan violation introduced by this diff is red, never yellow. A valid non-blocking risk is yellow, and a yellow-only review returns PASS. Never vote FAIL with zero red findings. If you cannot state a concrete failing scenario from reading the code, label the finding yellow. Report the findings regardless of verdict. The driver's receiving-side severity checks still apply to every tier.

**Round scope:** every seat brief carries exactly one line `Round scope: full | delta`, chosen by the driver:

- `full`: round 1, and the first post-escalation T3 round (the prior branch scope has not yet received full T3 review). Seats review the full branch diff against its base. A post-escalation full brief also lists the prior accepted findings and the already-backlogged yellows as known; re-raise a known item only as a blocking red.
- `delta`: round 2+ only when the run was already at T3 and the entire prior branch scope already received full T3 review. The brief supplies the prior accepted findings, the fix range `<reviewed-head>..HEAD`, and the branch diff as context. Seats verify every prior accepted fix (an unfixed accepted finding is raised as red) and review the fix commits for regressions. Unchanged round-1 code is reported only as a genuine red showstopper with a concrete failing scenario, never as a speculative yellow.
```

**3.4** In `## Fallback mechanics`, replace numbered items 2 and 3 (lines 71-72) with:

```markdown
2. **Captain ladder precedence (`reviewer-a` only):** otherwise `reviewer-a` walks its own remaining ladder rungs in strict ladder order (`primary -> fallback -> last-resort`), then its matching `## Backup ladder` rows in ascending `order`, and takes the first eligible candidate. `soft_cap_counts` never reorders `reviewer-a`, so captaincy stays on Claude (`claude-opus-5-5`, then `claude-fable-5-2`) before any non-Claude rung, even when the Fable pool already carries `designer`, `planner` or `implementer-deep` dispatches. The same order resolves the captain-ruling rung when the captain's rung becomes ineligible between review and ruling. Every candidate still passes pool/ledger, soft-cap reserve, privacy, effort, and seat-distinctness checks.
3. **Balanced seat fallback (`reviewer-b`, `reviewer-c`):** otherwise, from the seat's remaining eligible ladder rungs and matching `## Backup ladder` rows, take the rung whose quota pool has the fewest dispatches this run (`soft_cap_counts`); ties break by ladder order, then backup `order`. Every candidate passes pool/ledger, soft-cap, privacy, effort, and seat-distinctness checks.
4. **Single-provider review** (Request phase step 2) overrides both when only one provider is left. On a Claude-only host the `claude-fable-5-2` row is captain-seat recovery only: it re-seats `reviewer-a` when `claude-opus-5-5` is ineligible, keeps the council in `mode=single`, and never opens a second concurrent Fable seat.
```

**3.5** Line 80: replace `A lost Seat A hands captaincy to the next healthy seat.` with `A Seat A with no eligible rung after captain ladder precedence is lost and hands captaincy to the next healthy seat.`

**3.6** In `## Merge phase`, replace everything from `For T1/T2, verify finding severity` through `T3 retains the existing handling of red and yellow findings.` (lines 88-94) with:

```markdown
In every tier (`T1`, `T2`, `T3`), verify finding severity against actual code before deciding whether a ruling is needed: upgrade any mislabeled yellow that is an in-scope correctness, security or data-loss bug introduced by this diff to red. Reject unsupported findings with an evidence-backed reason. Then auto-defer valid remaining yellows by tier:

- T1/T2, in every round outcome: `backlog: <finding line> (auto-deferred: T<1|2> red-only review)`. Exclude auto-deferred yellows from the blocking ruling list.
- T3, only when every active seat voted PASS, zero reds survive, and no previously accepted unresolved finding was re-raised: `backlog: <finding line> (auto-deferred: T3 unanimous PASS)`. In every other T3 round the merged red/yellow list goes to the captain ruling.

Use the actual effective tier in the recorded reason, deduplicate entries, and synchronize the PR body's `## Backlog` section. Never auto-defer a previously accepted unresolved finding.
```

**3.7** In `## Captain ruling`, replace the `**When:**` line and its two bullets (lines 98-101) with:

```markdown
**When:** after all selected seat verdicts arrive and the driver's severity verification, in every tier:

- **Ruling required:** an actual FAIL vote from any active seat, a surviving red, or a re-raised previously accepted unresolved finding. Dispatch a fresh captain ruling. T1/T2 rule blocking reds and FAIL causes only, excluding already auto-deferred yellows. T3 rules the merged red/yellow list under the blocking `accept` bar below.
- **Ruling skipped (costs 0):** every active seat voted PASS with zero reds surviving and no re-raised accepted finding. Skip the captain ruling, auto-defer the valid yellows per Merge phase, and conclude the round PASS once actual checks are green. A unanimous-PASS round never bounces into a fixer round on yellow findings.
```

Keep the following paragraph (`A required unavailable ruling retains FAIL ...`) unchanged.

**3.8** Replace the ruling brief code block (lines 107-121) with:

````markdown
```
Review captain ruling. Rule on every merged finding below (ids F1..Fn, seat
attribution), checking each against the diff, spec, and plan. Read code to decide.
For each finding output exactly one line:
  <finding-id>: accept | defer | reject: <one-line reason>
    accept = blocking in-scope bug, regression, broken guardrail, or spec/plan
             violation introduced by this diff; state the concrete failure. A
             yellow qualifies only when it is a mislabeled blocking defect.
             Must be fixed before PASS.
    defer  = valid but non-blocking: the default for valid yellows, risk or
             hardening ideas, unrelated, overengineering, or out of scope;
             becomes a backlog ticket
    reject = wrong; cite path:line evidence
Never defer or reject a red that is an in-scope correctness, security, or
data-loss bug introduced by this diff.
Accept only what must block this merge. In a "Round scope: delta" round,
unchanged round-1 code is accept only as a red showstopper with a concrete
failing scenario.
Final line: Captain verdict: PASS | FAIL
  PASS only when every finding is deferred or rejected (nothing accepted).
  Captain verdict: PASS with green checks ends the review loop; do not hold
  FAIL for optional improvements.
No new findings. No praise.
```
````

**3.9** In the third `Limits on the captain` bullet (line 126), append to the end of the bullet: ``The same supersession applies to a `T3 unanimous PASS` auto-deferral that a later round's ruling accepts. `Captain verdict: PASS` with green actual checks ends the review loop.``

On line 130, replace `Captain `defer` rulings and T1/T2 auto-deferred yellows share` with `Captain `defer` rulings, T1/T2 auto-deferred yellows and T3 unanimous-PASS auto-deferred yellows share`.

**3.10** Line 148: after the sentence `A clean or yellow-only PASS can satisfy round 1 without a captain ruling after valid yellow auto-deferrals.` insert: ``In T3, a unanimous PASS with zero surviving reds likewise ends the round without a captain ruling after valid yellow auto-deferrals (`auto-deferred: T3 unanimous PASS`).``

**3.11** Line 172: after the sentence ending `had already received full T3 review.` insert: ``Label every round's seat briefs with `Round scope: full | delta` per the Request phase: that same condition makes a fix round 2+ a `delta` round, and every other round is `full`.``

Line 186 (inside the round-loop code block): replace `+ a fresh captain ruling when required` with `+ a fresh captain ruling when required; every seat brief carries Round scope: full | delta`.

- [ ] **Step 4: Run the tests to verify they pass**

```bash
for t in risk-tiers single-reviewer-council council-availability; do
  bash "test/$t.sh" >/tmp/green-$t.log 2>&1; echo "$t exit=$?"
done
```

Expected: every line ends `exit=0`.

- [ ] **Step 5: Commit**

```bash
git add skills/council/SKILL.md test/risk-tiers.sh
git commit -m "fix(council): skip ruling on unanimous PASS, calibrate severity, fence round scope"
```

---

### Task 4: `skills/oneshot/SKILL.md`

**Files:**
- Modify: `skills/oneshot/SKILL.md:121,128,232,233,239,241`
- Test: `test/risk-tiers.sh:160-178,238-244`

- [ ] **Step 1: Write the failing test** (`tester`, uncommitted)

In `test/risk-tiers.sh`, replace the T3 clause of the `"6. Council"` entry (line 163) with:

```python
        ("All available configured seats", "red and yellow findings", "unanimous PASS with zero reds skips the captain ruling", "blocking-defect `accept` bar", "max 3 rounds total"),
```

Insert after the `), "Phase 6 lower-tier captain ruling")` line (line 178):

```python
contains(matrix, (
    "backlog: <finding line> (auto-deferred: T3 unanimous PASS)",
    "accepts only blocking in-scope defects",
    "In every tier a reviewer FAIL requires a red finding",
    "Round scope: full | delta",
), "T3 unanimous-PASS narrative")
contains(council_phase, (
    "In every tier verify severity against code",
    "auto-deferred: T3 unanimous PASS",
    "in every tier, after the severity check, when any seat voted FAIL, any red survives, or a previously accepted unresolved finding was re-raised",
    "skip the ruling at cost 0",
    "`accept` is reserved for blocking in-scope defects",
    "ends the review loop",
    "Round scope: full | delta",
), "Phase 6 uniform ruling trigger")
require("under `T3` when any seat voted FAIL or any red/yellow finding exists" not in oneshot,
        "oneshot retains the retired T3 yellow ruling trigger")
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `bash test/risk-tiers.sh`
Expected: FAIL with `AssertionError: phase matrix 6. Council T3: missing 'unanimous PASS with zero reds skips the captain ruling'`

- [ ] **Step 3: Edit `skills/oneshot/SKILL.md`** (`implementer`)

**3.1** Line 121, T3 cell: replace `| All available configured seats; red and yellow findings; max 3 rounds total |` with ``| All available configured seats; red and yellow findings; unanimous PASS with zero reds skips the captain ruling and auto-defers yellows; blocking-defect `accept` bar; max 3 rounds total |``. Do not add a `|` character inside the cell.

**3.2** After line 128 (the `For T1/T2 council, verify severity before verdict. ...` paragraph, unchanged) add a blank line and this paragraph:

```markdown
For T3 council, apply the same driver severity verification. When every active seat voted PASS, zero reds survive and no previously accepted unresolved finding was re-raised, skip the captain ruling and auto-defer valid yellows as `backlog: <finding line> (auto-deferred: T3 unanimous PASS)`. Otherwise the fresh captain ruling covers the merged red/yellow list and accepts only blocking in-scope defects (bug, regression, broken guardrail, or spec/plan violation with a concrete failure); valid non-blocking yellows are deferred. In every tier a reviewer FAIL requires a red finding. Every council seat brief carries `Round scope: full | delta` as defined by `council`: `delta` only for round 2+ after the entire prior branch scope already received full T3 review, `full` otherwise, including the first post-escalation T3 round.
```

**3.3** Replace Phase 6 step 3 (line 232) with:

```markdown
3. In every tier verify severity against code, upgrade confirmed correctness/security/data-loss bugs to red, and reject unsupported findings with evidence. Findings merge into one numbered list (`F<n> [<seats>]: path:line: emoji severity: problem. fix.`). In `T1`/`T2`, auto-defer valid yellows (same backlog record and PR visibility as captain deferrals), exclude auto-deferred yellows from the captain ruling findings list and retain them in the backlog and review receipts. The ruling evaluates blocking reds and FAIL causes only; an auto-deferred yellow cannot be accepted by that ruling or trigger another round. In `T3`, when every active seat voted PASS, zero reds survive and no previously accepted unresolved finding was re-raised, auto-defer valid yellows as `backlog: <finding line> (auto-deferred: T3 unanimous PASS)`; otherwise the merged red/yellow list goes to the captain ruling. Every seat brief carries `Round scope: full | delta` per council's Request phase.
```

**3.4** Step 4 (line 233), two substring replacements:
- Replace ``4. Captain ruling: under `T3` when any seat voted FAIL or any red/yellow finding exists, under `T1`/`T2` when any seat voted FAIL or any red exists (skip ruling for yellow-only PASS), dispatch a fresh captain ruling on the captain's rung (merged findings, diff, spec, plan) -> one `<finding-id>: accept | defer | reject: <reason>` line per finding plus `Captain verdict: PASS | FAIL`. The driver verifies`` with ``4. Captain ruling: in every tier, after the severity check, when any seat voted FAIL, any red survives, or a previously accepted unresolved finding was re-raised, dispatch a fresh captain ruling on the captain's rung (merged findings, diff, spec, plan) -> one `<finding-id>: accept | defer | reject: <reason>` line per finding plus `Captain verdict: PASS | FAIL`; otherwise (every active seat voted PASS, zero reds) skip the ruling at cost 0. `accept` is reserved for blocking in-scope defects with a concrete failure; valid non-blocking findings are `defer`red. The driver verifies``
- Replace `preserving review history. Apply the T3 Code review envelope` with ``preserving review history. The same rule covers a `T3 unanimous PASS` auto-deferral accepted by a later ruling. Apply the T3 Code review envelope``

**3.5** Line 239: replace `then re-review next round with all active seats and a fresh ruling when required.` with ``then re-review next round with all active seats and a fresh ruling when required, labelling every seat brief `Round scope: full | delta` per `council`.``

**3.6** Immediately before the `   - Normal modes only: PASS + green` bullet (line 241) insert:

```markdown
   - A unanimous PASS with zero surviving reds (ruling skipped) or a `Captain verdict: PASS`, each with green actual checks, ends the review loop: record the PASS verdict below and never dispatch a fixer or another round for deferred or auto-deferred yellows. Single mode still requires the sole reviewer's real final PASS.
```

- [ ] **Step 4: Run the tests to verify they pass**

```bash
for t in risk-tiers single-reviewer-council install; do
  bash "test/$t.sh" >/tmp/green-$t.log 2>&1; echo "$t exit=$?"
done
```

Expected: every line ends `exit=0`.

- [ ] **Step 5: Commit**

```bash
git add skills/oneshot/SKILL.md test/risk-tiers.sh
git commit -m "fix(oneshot): align Phase 6 with unanimous-PASS ruling skip and round scope"
```

---

### Task 5: Reviewer contracts

**Files:**
- Modify: `agents/reviewer-a.md:308-340`, `agents/reviewer-b.md:305-307`, `agents/reviewer-c.md:305-307`
- Test: `test/risk-tiers.sh:528`

- [ ] **Step 1: Write the failing test** (`tester`, uncommitted)

In `test/risk-tiers.sh`, insert after line 528 (`), "council tier state preservation")`):

```python

calibration = (
    "Severity calibration:",
    "Never label these `yellow`",
    "A yellow never justifies `FAIL`",
    "Never vote FAIL with zero red findings",
    "If you cannot state a concrete failing scenario from reading the code, label the finding `yellow`",
    "Obey the `Round scope: full | delta` line in your dispatch brief",
)
for seat in ("reviewer-a", "reviewer-b", "reviewer-c"):
    contract = read(f"agents/{seat}.md")
    contains(contract, calibration, f"{seat} severity calibration")
    contains(contract, (
        "PASS is allowed only when zero blocking (red) issues survived verification",
    ), f"{seat} retained PASS rule")

captain_mode = section(read("agents/reviewer-a.md"), "## Captain ruling mode")
contains(captain_mode, (
    "`accept`: a blocking in-scope bug, regression, broken guardrail, or spec/plan violation introduced by this diff",
    "A `yellow` qualifies only when it is a mislabeled blocking defect",
    "`defer`: valid but non-blocking; the default for valid yellows",
    "Accept only what must block this merge",
    "`Captain verdict: PASS` ends the review loop",
    "In a `Round scope: delta` round",
    "Never defer or reject a red that is an in-scope correctness, security, or data-loss bug introduced by this diff",
), "reviewer-a captain ruling bar")
require("real and in scope, any severity" not in captain_mode,
        "reviewer-a retains the any-severity accept bar")
for seat in ("reviewer-b", "reviewer-c"):
    require("## Captain ruling mode" not in read(f"agents/{seat}.md"),
            f"{seat} must not carry a captain ruling mode")
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `bash test/risk-tiers.sh`
Expected: FAIL with `AssertionError: reviewer-a severity calibration: missing 'Severity calibration:'`

- [ ] **Step 3: Edit the three contracts** (`implementer`)

**3.1** In each of `agents/reviewer-a.md`, `agents/reviewer-b.md` and `agents/reviewer-c.md`, insert this block between the closing fence of the `## Output format` code block and the `Rules:` line, with one blank line on each side:

```markdown
Severity calibration:

- `red`: any in-scope functional bug, regression, broken guardrail, security/data-loss defect, or spec/plan violation introduced by this diff. Never label these `yellow`.
- `yellow`: a valid non-blocking risk. A yellow never justifies `FAIL`; a yellow-only review returns `PASS`.
- Vote `FAIL` iff at least one `red` survived verification. Never vote FAIL with zero red findings.
- If you cannot state a concrete failing scenario from reading the code, label the finding `yellow`.
- Obey the `Round scope: full | delta` line in your dispatch brief: `full` reviews the full branch diff; `delta` verifies the prior accepted fixes (an unfixed one is `red`), reviews the fix commits for regressions, and reports unchanged earlier-round code only as a `red` showstopper with a concrete failing scenario.
```

Leave the existing `Rules:` bullets and the frontmatter untouched.

**3.2** In `agents/reviewer-a.md` `## Captain ruling mode`, replace the `accept` and `defer` bullets (lines 330-331) with:

```markdown
- `accept`: a blocking in-scope bug, regression, broken guardrail, or spec/plan violation introduced by this diff; state the concrete failure. A `yellow` qualifies only when it is a mislabeled blocking defect. It must be fixed before PASS in every mode.
- `defer`: valid but non-blocking; the default for valid yellows, risk or hardening ideas, and anything unrelated, overengineered, not relevant, or out of scope for this change. It becomes a backlog ticket.
```

**3.3** In the same file, append to the `Limits:` list (after the `Deferral is for scope, not for difficulty` bullet):

```markdown
- Accept only what must block this merge. `Captain verdict: PASS` ends the review loop; do not hold `FAIL` for optional improvements.
- In a `Round scope: delta` round, unchanged earlier-round code is `accept` only as a `red` showstopper with a concrete failing scenario.
```

- [ ] **Step 4: Run the tests to verify they pass**

```bash
for t in risk-tiers install single-reviewer-council; do
  bash "test/$t.sh" >/tmp/green-$t.log 2>&1; echo "$t exit=$?"
done
```

Expected: every line ends `exit=0`.

- [ ] **Step 5: Commit**

```bash
git add agents/reviewer-a.md agents/reviewer-b.md agents/reviewer-c.md test/risk-tiers.sh
git commit -m "fix(agents): severity calibration and blocking accept bar in reviewer contracts"
```

---

### Task 6: User documentation

**Files:**
- Modify: `README.md:38,56`, `docs/skill-model-routing.md:13,37-40,45,54,56,76,80`
- Test: `test/risk-tiers.sh:595-626`
- Unchanged (guarded): `docs/assets/architecture.svg`

- [ ] **Step 1: Write the failing test** (`tester`, uncommitted)

In `test/risk-tiers.sh`, insert after the `), "README Risk Tiers")` line (line 611):

```python
contains(risk_docs, (
    "a unanimous PASS skips the captain ruling",
    "rulings accept only blocking defects",
), "README T3 unanimous-PASS ruling skip")
contains(readme, (
    "only blocking in-scope defects are accepted for fixing",
    "When every reviewer passes with no blocking finding, the captain ruling is skipped",
), "README review step ruling trigger")
```

Insert after the `), "Risk Tiers routing documentation")` line (line 626):

```python
contains(routing_risk, (
    "In every tier a reviewer FAIL requires a red finding",
    "A T3 unanimous PASS with zero reds skips the ruling and auto-defers valid yellows",
    "accepts only blocking in-scope defects",
), "routing doc ruling trigger")
contains(section(routing, "## Roles in every shipped policy"), (
    "GPT 6.1 Sol (`gpt-6.1-sol`), Codex",
    "captain ladder precedence",
    "council and task review use GPT 6.1 Sol (`gpt-6.1-sol`) only",
), "routing doc review roles")
contains(section(routing, "## Closed review set and availability"), (
    "only Opus 5.5, GPT 6.1 Sol (`gpt-6.1-sol`), and Gemini 4 Neon",
    "Fable 5.2 (`claude-fable-5-2`) on Seat A only",
    "GPT 6.2 Sol (`gpt-6.2-sol`) never reviews",
    "never a second concurrent Fable seat",
), "routing doc closed review set")
require("only Opus 5.5, Sol, and Gemini 4 Neon" not in routing,
        "routing doc retains the retired three-model review set wording")
contains(read("docs/assets/architecture.svg"), (
    "captain ruling",
    "Accepted findings",
), "architecture diagram wording")
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `bash test/risk-tiers.sh`
Expected: FAIL with `AssertionError: README T3 unanimous-PASS ruling skip: missing 'a unanimous PASS skips the captain ruling'`

- [ ] **Step 3: Edit the docs** (`implementer`; no em dashes in new text)

**`README.md`**

- Line 38: replace `Their captain decides which findings need fixes, which belong in the backlog, and which to reject.` with `When any reviewer votes FAIL or a blocking (red) finding survives the driver's severity check, their captain decides which findings need fixes, which belong in the backlog, and which to reject; only blocking in-scope defects are accepted for fixing. When every reviewer passes with no blocking finding, the captain ruling is skipped and valid non-blocking (yellow) findings go straight to the backlog.`
- Line 56: replace `Full available council; red and yellow findings, up to three rounds |` with `Full available council; red and yellow findings, up to three rounds; a unanimous PASS skips the captain ruling and backlogs yellows; rulings accept only blocking defects |`

**`docs/skill-model-routing.md`**

- Line 13: after `Accepted council reds or unresolved FAIL escalate to T3 before fresh review.` insert: `In every tier a reviewer FAIL requires a red finding, and a captain ruling runs only when a seat votes FAIL, a red survives the driver's severity check, or a previously accepted finding is re-raised. A T3 unanimous PASS with zero reds skips the ruling and auto-defers valid yellows; when a ruling runs it accepts only blocking in-scope defects.`
- Line 37: replace ``| `task-reviewer` (ad-hoc) | Sol, Codex |`` with ``| `task-reviewer` (ad-hoc) | GPT 6.1 Sol (`gpt-6.1-sol`), Codex |``
- Line 38: replace `| Xhigh; eligible review backups only from the three-model review set below. |` with ``| Xhigh; strict ladder Opus 5.5, then Fable 5.2 (`claude-fable-5-2`, Claude Code, xhigh), then Gemini 4 Neon, then backups in ascending `order` (captain ladder precedence, never load-balanced); review backups only from the closed review set below. |``
- Line 39: replace ``| `reviewer-b` | Sol, Codex | Xhigh; same allowlist and active-model checks. |`` with ``| `reviewer-b` | GPT 6.1 Sol (`gpt-6.1-sol`), Codex | Xhigh; balanced seat fallback; same allowlist and active-model checks. |``
- Line 40: replace ``Xhigh (`thinking_level=xhigh`); same allowlist`` with ``Xhigh (`thinking_level=xhigh`); balanced seat fallback; same allowlist``
- Line 45: append to the paragraph: `` `Sol` in driver, designer, planner and implementation rows means GPT 6.2 Sol (`gpt-6.2-sol`); council and task review use GPT 6.1 Sol (`gpt-6.1-sol`) only.``
- Line 54: replace `A/captain → Opus (xhigh); B → Sol (xhigh); C → Neon (xhigh); ruling → healthy captain;` with `A/captain → Opus (xhigh), Fable (xhigh) fallback; B → GPT 6.1 Sol (xhigh); C → Neon (xhigh); ruling → healthy captain, only on a FAIL vote, surviving red or re-raised accepted finding;`
- Line 56: replace ``→ Sol (Astra then Fable)`` with ``→ GPT 6.1 Sol (Astra then Fable)``
- Line 76: replace the first two sentences (`Council uses **only Opus 5.5, Sol, and Gemini 4 Neon**, ... Task-reviewer retains **Sol, Astra and Fable at high**.`) with: ``Council uses **only Opus 5.5, GPT 6.1 Sol (`gpt-6.1-sol`), and Gemini 4 Neon**, plus **Fable 5.2 (`claude-fable-5-2`) on Seat A only** as captaincy fallback, across council fallbacks, backups, captain rulings and single-provider recovery. GPT 6.2 Sol (`gpt-6.2-sol`) never reviews; it stays on driver, draft and implementation fallbacks. Task-reviewer retains **GPT 6.1 Sol, Astra and Fable at high**.``
- Line 80: replace `Codex-only council permits Sol; Claude-only permits Opus; Antigravity-only permits Gemini 4 Neon.` with ``Codex-only council permits GPT 6.1 Sol; Claude-only permits Opus, with Fable as Seat A captaincy recovery when Opus is ineligible (still `mode=single`, never a second concurrent Fable seat); Antigravity-only permits Gemini 4 Neon.``

Leave lines 29-31, 35-36, 49, 53, 57, 61-62 and 72 unchanged (driver, draft and implementation text). Do not edit `docs/assets/architecture.svg`.

- [ ] **Step 4: Run the tests to verify they pass**

```bash
for t in risk-tiers design-planner-routing single-reviewer-council install; do
  bash "test/$t.sh" >/tmp/green-$t.log 2>&1; echo "$t exit=$?"
done
```

Expected: every line ends `exit=0`.

- [ ] **Step 5: Commit**

```bash
git add README.md docs/skill-model-routing.md test/risk-tiers.sh
git commit -m "docs: document review model split, captaincy fallback and ruling skip"
```

---

## Final verification and rollout

Phase 4 (`verify`) runs every suite on the final HEAD and records each exit status:

```bash
for t in test/*.sh; do bash "$t" >"/tmp/verify-$(basename "$t").log" 2>&1; echo "$(basename "$t") exit=$?"; done
wc -c AGENTS.md; wc -l AGENTS.md
```

Expected: every suite `exit=0`; `AGENTS.md` under 23,900 bytes and at most 150 lines. A `for t in test/*.sh; do bash "$t"; done` loop without per-suite status hides failures, so use the form above.

After merge, refresh the installed harness from `master` so the live `HARNESS.md`, `PROVIDERS.md`, skills and agents pick up the change:

```bash
./install.sh --target all
./install.sh --target all --verify
```
