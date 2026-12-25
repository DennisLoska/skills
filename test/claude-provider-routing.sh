#!/usr/bin/env bash
# Regression: Claude provider routing, operational ladders, backup ladder pruning,
# and terminal last-resort contract semantics.
# Audits:
#  - 6 shipped profiles (providers/*.md)
#  - 15 generated dynamic --providers combinations rendered via install.sh
#  - Real provider-neutral instruction contracts (AGENTS.md) and rendered host payloads
set -euo pipefail
unset OPENCODE_CONFIG CODEX_HOME ANTIGRAVITY_CONFIG CLAUDE_CONFIG_DIR T3_USERDATA_DIR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d)"
trap 'find "$scratch" -depth -delete' EXIT

python3 - "$ROOT" "$scratch" <<'PY'
import fnmatch
import itertools
import os
from pathlib import Path
import re
import subprocess
import sys

root, scratch = map(Path, sys.argv[1:])
install_sh = root / 'install.sh'

OPERATIONAL_ROLES = {'implementer', 'implementer-deep', 'scout', 'tester', 'patch'}
REVIEW_ROLES = {'reviewer-a', 'reviewer-b'}
ALLOWED_REVIEW_MODELS = {'claude-opus-5-6', 'gpt-6.3-astra', 'gemini-4-neon'}
TASK_MODELS = {'gemini-4-neon', 'claude-sonnet-5-6', 'gpt-6.3-astra'}
COUNCIL_TUPLES = {
    ('claudeAgent', 'claude-opus-5-6', 'effort=xhigh'),
    ('codex', 'gpt-6.3-astra', 'reasoningEffort=xhigh'),
    ('antigravity', 'gemini-4-neon', 'thought_level=xhigh'),
}
VALID_EFFORT_LEVELS = {'none', 'minimal', 'low', 'medium', 'high'}
FORBIDDEN_MODELS = {
    'gemini-4-' + 'carbon',
    'gemini-3.8-' + 'flash',
    'gpt-6.1-' + 'sol',
    'gpt-6.2-' + 'sol',
    'gpt-6.2-' + 'astra',
    'gemini-4-' + 'hydro' + 'gen',
    'claude-' + 'fa' + 'ble-5-2',
    'claude-opus-5-' + '5',
}
RETIRED_OPTION_KEY = 'thinking' + '_level'

def parse_markdown_tables(text):
    """
    Parse profile markdown tables into structured dicts:
    roles_table, pools_table, backup_ladder, single_provider_review, all_rows.
    """
    section = 'roles'
    roles_table = []
    pools_table = []
    backup_ladder = []
    single_provider_review = []
    all_rows = []

    for line in text.splitlines():
        line_str = line.strip()
        if line_str.startswith('## '):
            section = line_str[3:].strip()
            continue
        if not line_str.startswith('|') or not line_str.endswith('|'):
            continue
        cells = [c.strip() for c in line_str.split('|')[1:-1]]
        if not cells:
            continue
        if cells[0] in ('role', 'provider', 'pool', 'order', '---') or all(c.startswith('---') or c == '' for c in cells):
            continue

        if section in ('Role distribution', 'roles') or section.lower().startswith('role') or (len(cells) == 7 and cells[1] in ('primary', 'fallback', 'last-resort')):
            if len(cells) >= 7 and cells[0] not in ('order', 'pool'):
                row = {
                    'role': cells[0],
                    'rung': cells[1],
                    'provider': cells[2],
                    'model': cells[3],
                    'base_model': cells[3].split('/')[-1],
                    'effort': cells[4],
                    'family': cells[5],
                    'privacy': cells[6],
                    'section': 'roles',
                    'line': line_str,
                }
                roles_table.append(row)
                all_rows.append(row)
        elif section in ('Quota pools', 'pools') or (len(cells) == 6 and cells[0] not in ('order', 'role') and cells[3].endswith(('h', 'd', 'w', 'mo'))):
            row = {
                'pool': cells[0],
                'provider': cells[1],
                'models': cells[2],
                'window': cells[3],
                'soft_cap': cells[4],
                'reserve': cells[5],
                'section': 'pools',
                'line': line_str,
            }
            pools_table.append(row)
        elif section in ('Backup ladder', 'backups') or (len(cells) == 7 and cells[0].isdigit()):
            row = {
                'order': cells[0],
                'roles': [x.strip() for x in cells[1].split(',')],
                'roles_raw': cells[1],
                'provider': cells[2],
                'model': cells[3],
                'base_model': cells[3].split('/')[-1],
                'effort': cells[4],
                'family': cells[5],
                'privacy': cells[6],
                'section': 'backups',
                'line': line_str,
            }
            backup_ladder.append(row)
            all_rows.append(row)
        elif section in ('Single-provider review', 'single') or (len(cells) == 5 and section.lower().startswith('single')):
            row = {
                'provider': cells[0],
                'model': cells[1],
                'base_model': cells[1].split('/')[-1],
                'effort': cells[2],
                'family': cells[3],
                'privacy': cells[4],
                'section': 'single',
                'line': line_str,
            }
            single_provider_review.append(row)
            all_rows.append(row)

    return {
        'roles_table': roles_table,
        'pools_table': pools_table,
        'backup_ladder': backup_ladder,
        'single_provider_review': single_provider_review,
        'all_rows': all_rows,
    }

def audit_profile_policy(name, text):
    """
    Enforce the refreshed policy on a profile markdown:
    1. driver: Neon high -> Astra high -> Opus 5.6 high
    2. implementer: Neon high -> Sonnet 5.6 high -> Astra high
    3. deep/draft/task review: Opus 5.6 -> Astra -> Neon
    4. scout/tester/patch: DeepSeek Flash high -> Luna -> Helium
    5. Antigravity purity: no Anthropic-family or Claude routes/pools; thought_level keys only
    6. Two-seat council A/B with shared Astra fallback; no shipped reviewer-c rows
    7. Exact four pools, six review-only backups, three single-provider recovery rows
    8. Safe efforts <= high outside council; council-only xhigh; closed review models
    """
    tables = parse_markdown_tables(text)
    roles = tables['roles_table']
    pools = tables['pools_table']
    backups = tables['backup_ladder']
    single_reviews = tables['single_provider_review']
    all_rows = tables['all_rows']

    errors = []
    def check(cond, msg):
        if not cond:
            errors.append(msg)

    def get_role_rung(role_name, rung_name):
        matches = [r for r in roles if r['role'] == role_name and r['rung'] == rung_name]
        if not matches:
            errors.append(f"[{name}] missing {role_name} {rung_name} row")
            return None
        return matches[0]

    def expect_rung(role_name, rung_name, expected):
        row = get_role_rung(role_name, rung_name)
        if not row:
            return
        actual = (row['provider'], row['model'], row['effort'], row['family'])
        check(actual == expected, f"[{name}] {role_name} {rung_name} must be {expected}, got {actual}")

    def expect_ladder(role_name, expected_rows):
        rows = [r for r in roles if r['role'] == role_name]
        actual = [(r['rung'], r['provider'], r['model'], r['effort'], r['family']) for r in rows]
        check(actual == expected_rows, f"[{name}] {role_name} ladder must be {expected_rows}, got {actual}")

    N = ('antigravity', 'gemini-4-neon', 'thought_level=high', 'google')
    N_MED = ('antigravity', 'gemini-4-neon', 'thought_level=medium', 'google')
    A = ('codex', 'gpt-6.3-astra', 'reasoningEffort=high', 'openai')
    A_MED = ('codex', 'gpt-6.3-astra', 'reasoningEffort=medium', 'openai')
    O = ('claudeAgent', 'claude-opus-5-6', 'effort=high', 'anthropic')
    O_MED = ('claudeAgent', 'claude-opus-5-6', 'effort=medium', 'anthropic')
    S = ('claudeAgent', 'claude-sonnet-5-6', 'effort=high', 'anthropic')
    S_MED = ('claudeAgent', 'claude-sonnet-5-6', 'effort=medium', 'anthropic')
    def deepseek(level):
        return ('opencode', 'opencode-go/deepseek-v4.1-flash', f'variant={level}', 'deepseek')
    def luna(level):
        return ('codex', 'gpt-6-luna', f'reasoningEffort={level}', 'openai')
    def helium(level):
        return ('antigravity', 'gemini-helium', f'thought_level={level}', 'google')
    def council(row):
        provider, model, effort, family = row
        return provider, model, effort.replace('=high', '=xhigh'), family

    def rung_tuple(rung, row):
        return (rung, *row)

    # 0. Advisory driver ladder: Neon -> Astra -> Opus 5.6 (all medium)
    expect_ladder('driver', [rung_tuple(r, row) for r, row in zip(('primary', 'fallback', 'last-resort'), (N_MED, A_MED, O_MED))])

    # 1-3. Implementation and draft ladders.
    expect_ladder('implementer', [rung_tuple(r, row) for r, row in zip(('primary', 'fallback', 'last-resort'), (N, S, A))])
    expect_ladder('implementer-deep', [rung_tuple(r, row) for r, row in zip(('primary', 'fallback', 'last-resort'), (O, A, N))])
    for draft_role in ('designer', 'planner'):
        expect_ladder(draft_role, [rung_tuple(r, row) for r, row in zip(('primary', 'fallback', 'last-resort'), (O, A, N))])

    # 4. Scout / tester / patch ladders: DeepSeek -> Luna -> Helium.
    for role in ('scout', 'tester', 'patch'):
        level = 'low' if role == 'scout' else 'medium'
        expect_ladder(role, [rung_tuple(r, row) for r, row in zip(('primary', 'fallback', 'last-resort'), (deepseek(level), luna(level), helium(level)))])

    # 5. Compaction ladder: Helium low -> Luna low.
    expect_ladder('compaction', [rung_tuple(r, row) for r, row in zip(('primary', 'fallback'), (helium('low'), luna('low')))])

    # 6. Task review ladder: Neon medium -> Sonnet 5.6 medium -> Astra medium.
    expect_ladder('task-reviewer', [rung_tuple(r, row) for r, row in zip(('primary', 'fallback', 'last-resort'), (N_MED, S_MED, A_MED))])

    # 7. Two-seat council ladders with shared Astra fallback.
    expect_ladder('reviewer-a', [rung_tuple(r, row) for r, row in zip(('primary', 'fallback'), (council(O), council(A)))])
    expect_ladder('reviewer-b', [rung_tuple(r, row) for r, row in zip(('primary', 'fallback'), (council(N), council(A)))])
    check(not [r for r in roles if r['role'] == 'reviewer-c'], f"[{name}] shipped profile must not carry reviewer-c role rows")
    rev_a = get_role_rung('reviewer-a', 'primary')
    rev_b = get_role_rung('reviewer-b', 'primary')
    if rev_a and rev_b:
        check(rev_a['base_model'] != rev_b['base_model'], f"[{name}] council primaries must be distinct")

    # Antigravity purity: no Anthropic family/model routes or Claude quota pools.
    for r in all_rows:
        if r['provider'] == 'antigravity':
            check(r['family'] != 'anthropic', f"[{name}] antigravity route has forbidden anthropic family: {r['line']}")
            check('claude' not in r['base_model'].lower() and 'claude' not in r['model'].lower(),
                  f"[{name}] antigravity route has forbidden claude model: {r['line']}")
            if r['effort'] != '-':
                check(r['effort'].startswith('thought_level='), f"[{name}] antigravity route must use thought_level: {r['line']}")
    for pool in pools:
        if pool['provider'] == 'antigravity':
            check('claude' not in pool['pool'].lower(), f"[{name}] antigravity has claude quota pool: {pool['line']}")
            check('claude' not in pool['models'].lower(), f"[{name}] antigravity quota pool carries claude models: {pool['line']}")

    # Exact four shared-model quota pools.
    expected_pools = [
        ('opencode-go', 'opencode', '*', '5h', '-', '-'),
        ('claude-code', 'claudeAgent', '*', '5h', '-', '-'),
        ('antigravity-gemini', 'antigravity', 'gemini-*', '5h', '-', '-'),
        ('codex', 'codex', '*', '5h', '-', '-'),
    ]
    actual_pools = [(p['pool'], p['provider'], p['models'], p['window'], p['soft_cap'], p['reserve']) for p in pools]
    check(actual_pools == expected_pools, f"[{name}] quota pools must be {expected_pools}, got {actual_pools}")

    def pool_of(provider, model):
        for p in pools:
            if p['provider'] == provider and fnmatch.fnmatchcase(model, p['models']):
                return p['pool']
        return f'{provider}/{model}'
    check(pool_of('claudeAgent', 'claude-opus-5-6') == 'claude-code', f"[{name}] Opus 5.6 must resolve to claude-code")
    check(pool_of('claudeAgent', 'claude-sonnet-5-6') == 'claude-code', f"[{name}] Sonnet 5.6 must resolve to claude-code")
    check(pool_of('antigravity', 'gemini-4-neon') == 'antigravity-gemini', f"[{name}] Neon must resolve to antigravity-gemini")
    check(pool_of('antigravity', 'gemini-helium') == 'antigravity-gemini', f"[{name}] Helium must resolve to antigravity-gemini")

    # Backup ladder: exact six review-only rows, no operational or wildcard rows.
    expected_backups = [
        ('1', 'task-reviewer', 'antigravity', 'gemini-4-neon', 'thought_level=medium', 'google', 'ok'),
        ('2', 'task-reviewer', 'claudeAgent', 'claude-sonnet-5-6', 'effort=medium', 'anthropic', 'ok'),
        ('3', 'task-reviewer', 'codex', 'gpt-6.3-astra', 'reasoningEffort=medium', 'openai', 'ok'),
        ('4', 'reviewer-a', 'claudeAgent', 'claude-opus-5-6', 'effort=xhigh', 'anthropic', 'ok'),
        ('5', 'reviewer-a,reviewer-b', 'codex', 'gpt-6.3-astra', 'reasoningEffort=xhigh', 'openai', 'ok'),
        ('6', 'reviewer-b', 'antigravity', 'gemini-4-neon', 'thought_level=xhigh', 'google', 'ok'),
    ]
    actual_backups = [
        (b['order'], b['roles_raw'], b['provider'], b['base_model'], b['effort'], b['family'], b['privacy'])
        for b in backups
    ]
    check(actual_backups == expected_backups, f"[{name}] backup ladder must be {expected_backups}, got {actual_backups}")
    for b in backups:
        check('*' not in b['roles'], f"[{name}] backup ladder row must not contain wildcard: {b['line']}")
        for role in b['roles']:
            check(role not in OPERATIONAL_ROLES, f"[{name}] operational backup ladder row forbidden for role '{role}': {b['line']}")
            check(role in REVIEW_ROLES or role == 'task-reviewer', f"[{name}] non-review backup ladder row forbidden for role '{role}': {b['line']}")
        permitted = TASK_MODELS if b['roles'] == ['task-reviewer'] else ALLOWED_REVIEW_MODELS
        check(b['base_model'] in permitted, f"[{name}] backup ladder review model must be in {sorted(permitted)}, got {b['model']}")

    def seat_backups(seat):
        return [(b['provider'], b['base_model']) for b in sorted(backups, key=lambda b: int(b['order'])) if seat in b['roles']]
    check(seat_backups('reviewer-a') == [('claudeAgent', 'claude-opus-5-6'), ('codex', 'gpt-6.3-astra')], f"[{name}] reviewer-a backups must be Opus, Astra, got {seat_backups('reviewer-a')}")
    check(seat_backups('reviewer-b') == [('codex', 'gpt-6.3-astra'), ('antigravity', 'gemini-4-neon')], f"[{name}] reviewer-b backups must be Astra, Neon, got {seat_backups('reviewer-b')}")
    check(seat_backups('task-reviewer') == [('antigravity', 'gemini-4-neon'), ('claudeAgent', 'claude-sonnet-5-6'), ('codex', 'gpt-6.3-astra')], f"[{name}] task-reviewer backups must ascend Neon, Sonnet, Astra, got {seat_backups('task-reviewer')}")

    # Single-provider recovery rows: exactly three approved models.
    expected_single = [
        ('claudeAgent', 'claude-opus-5-6', 'effort=xhigh', 'anthropic', 'ok'),
        ('codex', 'gpt-6.3-astra', 'reasoningEffort=xhigh', 'openai', 'ok'),
        ('antigravity', 'gemini-4-neon', 'thought_level=xhigh', 'google', 'ok'),
    ]
    actual_single = [(s['provider'], s['base_model'], s['effort'], s['family'], s['privacy']) for s in single_reviews]
    check(actual_single == expected_single, f"[{name}] single-provider review must be {expected_single}, got {actual_single}")

    for r in roles:
        if r['role'] == 'task-reviewer':
            check(r['base_model'] in TASK_MODELS, r['line'])
        if r['role'] in REVIEW_ROLES:
            check(r['base_model'] in ALLOWED_REVIEW_MODELS, f"[{name}] review role {r['role']} (rung {r['rung']}) has disallowed model: {r['model']}")

    for r in all_rows:
        for fmod in FORBIDDEN_MODELS:
            check(fmod not in r['model'] and r['base_model'] != fmod, f"[{name}] forbidden model {fmod} found in: {r['line']}")
        eff = r['effort']
        if eff != '-':
            val = eff.split('=', 1)[-1] if '=' in eff else eff
            council = (
                r.get('role') in REVIEW_ROLES
                or (r.get('roles') and set(r['roles']) <= REVIEW_ROLES)
                or r['section'] in ('Single-provider review', 'single')
            )
            if council:
                check((r['provider'], r['base_model'], eff) in COUNCIL_TUPLES, r['line'])
            check(council or val in VALID_EFFORT_LEVELS, f"[{name}] invalid effort level '{val}' in: {r['line']}")

    check(RETIRED_OPTION_KEY not in text, f"[{name}] obsolete Gemini option key {RETIRED_OPTION_KEY} present")
    for fmod in FORBIDDEN_MODELS:
        check(fmod not in text, f"[{name}] forbidden model {fmod} present in profile text")

    if errors:
        raise AssertionError("\n   - ".join(["policy violations:"] + errors))

def audit_terminal_semantics_contract(doc_name, text):
    """
    Assert provider-neutral contract rules and rendered instruction payloads:
    1. Operational terminal boundary: explicit operational last-resort stops (budget-stop / terminal)
       instead of attempting sibling hand-off (implementer <-> implementer-deep), backup ladder rows,
       or same-model alternates.
    2. Legacy emergency path: profiles/roles lacking an explicit last-resort retain the existing emergency path
       (same-model alternates, sibling hand-off, backup ladder walk).
    3. Reviews & drafts unchanged: council seats retain balanced seat fallback / backup ladder / degraded council,
       and draft roles stop on exhaustion.
    """
    errors = []
    def check(cond, msg):
        if not cond:
            errors.append(msg)

    # 1. Operational terminal last-resort boundary
    has_terminal_boundary = bool(
        re.search(r'last-resort\b[^\n.]*?\b(?:stop|terminal)\b[^\n.]*?\b(?:sibling|backup|alternate)', text, re.IGNORECASE) or
        re.search(r'(?:sibling|backup|alternate)[^\n.]*?\b(?:ineligible|skip|bypass|never)\b[^\n.]*?last-resort', text, re.IGNORECASE) or
        re.search(r'explicit\s+(?:operational\s+)?last-resort\s+(?:rung\s+)?(?:stops|is\s+terminal)', text, re.IGNORECASE) or
        re.search(r'operational\s+last-resort[^\n.]*?stops\s+instead\s+of\s+(?:sibling|backup|same-model\s+alternate)', text, re.IGNORECASE)
    )
    check(has_terminal_boundary,
          f"[{doc_name}] contract missing operational last-resort terminal boundary "
          f"(explicit operational last-resort must stop instead of sibling hand-off, backup ladder, or same-model alternates)")

    for role in OPERATIONAL_ROLES:
        check(role in text, f"[{doc_name}] terminal scope missing {role}")
    check(re.search(r'Primary/fallback (?:retain|keep) same-model alternates', text),
          f"[{doc_name}] primary/fallback alternates must remain eligible")
    check(re.search(r'(?:Retry transient once|transient retries once)', text),
          f"[{doc_name}] terminal transient must retain one retry")
    check(re.search(r'[Tt]ask failures (?:keep|retain) fix/debug caps, never budget', text),
          f"[{doc_name}] task failure must not become a budget failure")
    check('wildcard or explicit backups' in text,
          f"[{doc_name}] terminal must forbid wildcard and explicit backups")

    # 2. Legacy emergency path retention
    has_legacy_retention = bool(
        re.search(r'legacy[^\n.]*?(?:emergency|sibling|backup)', text, re.IGNORECASE) or
        re.search(r'(?:without|no|lacking)\s+(?:explicit\s+)?last-resort[^\n.]*?(?:emergency|sibling|backup)', text, re.IGNORECASE)
    )
    check(has_legacy_retention,
          f"[{doc_name}] contract missing legacy emergency path retention "
          f"(profiles/roles without an explicit last-resort must retain emergency sibling/backup path)")

    # 3. Reviews & drafts unchanged
    check('balanced seat fallback' in text.lower() or 'balanced fallback' in text.lower(),
          f"[{doc_name}] review balanced seat fallback contract missing")
    check('degraded council' in text.lower(), f"[{doc_name}] degraded council contract missing")
    check('designer' in text.lower() and 'planner' in text.lower(), f"[{doc_name}] designer/planner draft contract missing")

    if errors:
        raise AssertionError("\n   - ".join(["contract violations:"] + errors))

# Execution & Test Runner
failures = []
passed_count = 0

def run_test(test_name, fn):
    global passed_count
    try:
        fn()
        passed_count += 1
        print(f"PASS: {test_name}")
    except AssertionError as e:
        raw = str(e)
        lines = [l.strip() for l in raw.split('\n') if l.strip().startswith('-')]
        first_err = lines[0] if lines else raw.split('\n')[0]
        failures.append((test_name, raw))
        print(f"FAIL: {test_name}: {first_err}")
    except Exception as e:
        failures.append((test_name, f"Unexpected error: {type(e).__name__}: {e}"))
        print(f"ERROR: {test_name}: {type(e).__name__}: {e}")

# Test Case 1: 6 Shipped profiles
shipped_profiles = ['quad.md', 'tri.md', 'antigravity.md', 'claude.md', 'codex.md', 'opencode-go.md']
for prof in shipped_profiles:
    p_path = root / 'providers' / prof
    run_test(f"shipped_profile_{prof}", lambda p=prof, path=p_path: audit_profile_policy(p, path.read_text()))

# Test Case 2: 15 Dynamic --providers combinations
base_providers = ['antigravity', 'claude', 'codex', 'opencode']
combos = []
for r in range(1, 5):
    for combo in itertools.combinations(base_providers, r):
        combos.append(','.join(combo))

dyn_env = os.environ.copy()
for k in ('OPENCODE_CONFIG', 'CODEX_HOME', 'ANTIGRAVITY_CONFIG', 'CLAUDE_CONFIG_DIR', 'T3_USERDATA_DIR'):
    dyn_env.pop(k, None)

for i, combo in enumerate(combos, 1):
    def test_combo(c=combo, idx=i):
        home = scratch / f'dyn-{idx}'
        opencode_dir = home / 'opencode'
        home.mkdir(parents=True, exist_ok=True)
        env = dyn_env.copy()
        env['HOME'] = str(home)
        env['OPENCODE_CONFIG'] = str(opencode_dir)
        res = subprocess.run(
            ['bash', str(install_sh), '--target', 'opencode', '--providers', c, '--pm', 'none'],
            env=env, capture_output=True, text=True
        )
        assert res.returncode == 0, f"installer failed for --providers {c}: {res.stderr}"
        rendered_providers = (opencode_dir / 'PROVIDERS.md').read_text()
        audit_profile_policy(f"dyn:{c}", rendered_providers)

    run_test(f"generated_providers_{combo}", test_combo)

# Test Case 3: Terminal semantics contract text and rendered payloads
def test_contracts():
    # Check source contract
    agents_md = (root / 'AGENTS.md').read_text()
    audit_terminal_semantics_contract('AGENTS.md', agents_md)
    for skill in ('dispatch', 'oneshot'):
        skill_text = (root / 'skills' / skill / 'SKILL.md').read_text()
        # Skill boundary is provider-neutral; full council contracts live in AGENTS.
        boundary = skill_text.split('**Operational terminal boundary:**', 1)[1].split('\n', 1)[0]
        for role in OPERATIONAL_ROLES:
            assert role in boundary, f'{skill} terminal scope missing {role}'
        assert 'Primary/fallback retain same-model alternates' in boundary
        assert 'transient retries once' in boundary
        assert 'Task failures retain fix/debug caps, never budget failures' in boundary
        assert 'Roles without explicit last-resort retain legacy sibling/backup routing' in boundary
        assert 'review/design/planner are unchanged' in boundary
        assert 'explicit last-resort is terminal' in boundary
        assert 'without terminal same-model alternates, sibling hand-off, wildcard or explicit backups' in boundary


    # Render host payloads across all targets
    target_all_home = scratch / 'payloads'
    target_all_home.mkdir(parents=True, exist_ok=True)
    env = dyn_env.copy()
    env['HOME'] = str(target_all_home)
    res = subprocess.run(
        ['bash', str(install_sh), '--target', 'all', '--pm', 'none'],
        env=env, capture_output=True, text=True
    )
    assert res.returncode == 0, f"target all install failed: {res.stderr}"

    payload_checks = [
        ('rendered_opencode_HARNESS.md', target_all_home / '.config/opencode/HARNESS.md'),
        ('rendered_codex_HARNESS.md', target_all_home / '.codex/HARNESS.md'),
        ('rendered_claude_HARNESS.md', target_all_home / '.claude/HARNESS.md'),
        ('rendered_antigravity_HARNESS.md', target_all_home / '.gemini/config/HARNESS.md'),
        ('rendered_antigravity_bundle_HARNESS.md', target_all_home / '.gemini/config/skills/_harness/HARNESS.md'),
    ]
    for label, ppath in payload_checks:
        assert ppath.exists(), f"missing rendered payload {ppath}"
        audit_terminal_semantics_contract(label, ppath.read_text())

run_test("terminal_semantics_contract_and_payloads", test_contracts)

# Summary and Exit Status
total = passed_count + len(failures)
print(f"\nSuite Summary: {total} checks run, {passed_count} passed, {len(failures)} failed.")
if failures:
    print("\nFailing Checks:")
    for name, reason in failures:
        # Print concise failure summary
        first_line = reason.split('\n')[0]
        extra_lines = [l for l in reason.split('\n')[1:] if l.strip().startswith('-')]
        count_str = f" ({len(extra_lines)} violations)" if extra_lines else ""
        print(f" - {name}{count_str}: {extra_lines[0] if extra_lines else first_line}")
    sys.exit(1)

print("ALL CHECKS PASSED.")
PY
