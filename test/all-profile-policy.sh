#!/usr/bin/env bash
# Regression: policy enforcement across all oneshot profiles.
# Audits 6 shipped profiles (providers/*.md) and installer output for all
# 15 nonempty dynamic --providers combinations rendered into scratch config roots.
# Enforces exact named primary policy, strict review allowlist, and ceiling rules.
set -euo pipefail
unset OPENCODE_CONFIG CODEX_HOME ANTIGRAVITY_CONFIG CLAUDE_CONFIG_DIR T3_USERDATA_DIR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d)"
trap 'find "$scratch" -depth -delete' EXIT

python3 - "$ROOT" "$scratch" <<'PY'
import itertools
import os
from pathlib import Path
import re
import subprocess
import sys

root, scratch = map(Path, sys.argv[1:])
install_sh = root / 'install.sh'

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

EXPECTED = {
    'driver': [N_MED, A_MED, O_MED],
    'designer': [O, A, N],
    'planner': [O, A, N],
    'scout': [deepseek('low'), luna('low'), helium('low')],
    'implementer': [N, S, A],
    'implementer-deep': [O, A, N],
    'tester': [deepseek('medium'), luna('medium'), helium('medium')],
    'patch': [deepseek('medium'), luna('medium'), helium('medium')],
    'task-reviewer': [N_MED, S_MED, A_MED],
    'reviewer-a': [council(O), council(A)],
    'reviewer-b': [council(N), council(A)],
    'compaction': [helium('low'), luna('low')],
}
EXPECTED_BACKUPS = [
    ('1', 'task-reviewer', *N_MED, 'ok'),
    ('2', 'task-reviewer', *S_MED, 'ok'),
    ('3', 'task-reviewer', *A_MED, 'ok'),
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
TASK_MODELS = {N[1], S[1], A[1]}
COUNCIL_TUPLES = {row[:3] for row in map(council, (O, A, N))}
CODEX_MODELS = {'gpt-6.3-astra', 'gpt-6-luna'}
RETIRED_MODELS = {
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
VALID_EFFORT_LEVELS = {'none', 'minimal', 'low', 'medium', 'high'}

def parse_markdown_tables(text):
    """
    Structural parser for profile markdown files.
    Tracks sections and parses markdown tables, ignoring prose, headings,
    header lines, and column dividers.
    """
    section = 'roles'
    roles_table = []
    pools = []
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
        # Skip header rows and markdown table divider rows
        if cells[0] in ('role', 'provider', 'pool', 'order', '---') or all(c.startswith('---') or c == '' for c in cells):
            continue

        if (section in ('Role distribution', 'roles') or section.lower().startswith('role') or
            (len(cells) == 7 and cells[1] in ('primary', 'fallback', 'last-resort'))) and cells[0] not in ('order', 'pool'):
            if len(cells) >= 7:
                row = {
                    'role': cells[0],
                    'rung': cells[1],
                    'provider': cells[2],
                    'model': cells[3],
                    'base_model': cells[3].split('/')[-1],
                    'effort': cells[4],
                    'family': cells[5],
                    'privacy': cells[6],
                    'section': section,
                    'line': line_str,
                }
                roles_table.append(row)
                all_rows.append(row)
        elif section == 'Quota pools':
            pools.append(tuple(cells))
        elif section == 'Backup ladder' or (len(cells) == 7 and cells[0].isdigit()):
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
                'section': section,
                'line': line_str,
            }
            backup_ladder.append(row)
            all_rows.append(row)
        elif section == 'Single-provider review' or (len(cells) == 5 and section.lower().startswith('single-provider')):
            row = {
                'provider': cells[0],
                'model': cells[1],
                'base_model': cells[1].split('/')[-1],
                'effort': cells[2],
                'family': cells[3],
                'privacy': cells[4],
                'section': section,
                'line': line_str,
            }
            single_provider_review.append(row)
            all_rows.append(row)

    return {
        'roles_table': roles_table,
        'pools': pools,
        'backup_ladder': backup_ladder,
        'single_provider_review': single_provider_review,
        'all_rows': all_rows,
    }

def validate_profile_policy(name, text):
    """
    Enforces the exact universal role routing, quota pools, backup ladder,
    single-provider recovery, and effort policy across all profiles.
    """
    tables = parse_markdown_tables(text)
    roles_table = tables['roles_table']
    backup_ladder = tables['backup_ladder']
    single_provider_review = tables['single_provider_review']
    all_rows = tables['all_rows']

    rungs = ('primary', 'fallback', 'last-resort')
    expected_roles = [
        (role, rung, *row, 'ok')
        for role, ladder in EXPECTED.items()
        for rung, row in zip(rungs, ladder)
    ]
    def cells_of(row):
        return tuple(c.strip() for c in row['line'].split('|')[1:-1])

    assert list(map(cells_of, roles_table)) == expected_roles, (
        f"[{name}] role table mismatch: {list(map(cells_of, roles_table))}"
    )
    assert tables['pools'] == EXPECTED_POOLS, f"[{name}] quota pools mismatch: {tables['pools']}"
    assert list(map(cells_of, backup_ladder)) == EXPECTED_BACKUPS, (
        f"[{name}] backup ladder mismatch: {list(map(cells_of, backup_ladder))}"
    )
    assert list(map(cells_of, single_provider_review)) == EXPECTED_SINGLE, (
        f"[{name}] single-provider review mismatch: {list(map(cells_of, single_provider_review))}"
    )

    # Retired model identifiers and obsolete Gemini option keys are forbidden.
    assert RETIRED_OPTION_KEY not in text, f"[{name}] obsolete Gemini option key {RETIRED_OPTION_KEY} present"
    assert not re.search(r'gpt-6\.[0-9]+-sol', text), f"[{name}] retired gpt-6.*-sol model present in profile"
    for retired in RETIRED_MODELS:
        assert retired not in text, f"[{name}] retired model {retired} present in profile"

    # Structural checks retained over every parsed row.
    for row in all_rows:
        assert row['base_model'] not in RETIRED_MODELS, (
            f"[{name}] retired model {row['base_model']} forbidden in shipped profiles: {row['line']}"
        )
        if row['provider'] == 'codex':
            assert row['base_model'] in CODEX_MODELS, (
                f"[{name}] codex rung must use a current OpenAI model {sorted(CODEX_MODELS)}: {row['line']}"
            )
        if row['provider'] == 'antigravity' and row['effort'] != '-':
            assert row['effort'].startswith('thought_level='), (
                f"[{name}] antigravity rung must use thought_level option: {row['line']}"
            )
        eff = row['effort']
        if eff != '-':
            val = eff.split('=', 1)[-1] if '=' in eff else eff
            council_row = (
                row.get('role') in REVIEW_ROLES
                or (row.get('roles') and set(row['roles']) <= REVIEW_ROLES)
                or row['section'] in ('Single-provider review', 'single')
            )
            if council_row:
                assert (row['provider'], row['base_model'], eff) in COUNCIL_TUPLES, row['line']
            assert council_row or val in VALID_EFFORT_LEVELS, (
                f"[{name}] invalid effort level '{val}' in: {row['line']}"
            )

    # Review rows: council uses {Opus 5.6, Astra, Neon}; task-reviewer uses {Neon, Sonnet 5.6, Astra}.
    for r in roles_table:
        if r['role'] == 'task-reviewer':
            assert r['base_model'] in TASK_MODELS, r['line']
        if r['role'] in REVIEW_ROLES:
            assert r['base_model'] in ALLOWED_REVIEW_MODELS, (
                f"[{name}] review role has disallowed model: {r['line']}"
            )
    for r in backup_ladder:
        permitted = TASK_MODELS if r['roles'] == ['task-reviewer'] else ALLOWED_REVIEW_MODELS
        assert r['base_model'] in permitted, (
            f"[{name}] backup row has disallowed model: {r['line']}"
        )
    for r in single_provider_review:
        assert r['base_model'] in ALLOWED_REVIEW_MODELS, (
            f"[{name}] single-provider row must use the closed council review set: {r['line']}"
        )

    # No wildcard or mixed review/non-review backup rows.
    for row in backup_ladder:
        roles = row['roles']
        has_review = any(r in REVIEW_ROLES for r in roles)
        if '*' in roles:
            assert not has_review, f"[{name}] wildcard backup ladder contains review: {row['line']}"
        if has_review:
            non_review = [r for r in roles if r not in REVIEW_ROLES]
            assert not non_review, (
                f"[{name}] backup ladder mixes review and non-review roles ({non_review}): {row['line']}"
            )
        if any(r in ('designer', 'planner') for r in roles):
            other = [r for r in roles if r not in ('designer', 'planner')]
            assert not other, (
                f"[{name}] backup ladder mixes designer/planner with other roles: {row['line']}"
            )

    # Non-review Astra usage is confined to the five driver/draft/implementation rungs.
    non_review_rows = [r for r in roles_table if r['role'] not in REVIEW_ROLES | {'task-reviewer'}]
    assert sum(r['base_model'] == 'gpt-6.3-astra' for r in non_review_rows) == 5, (
        f"[{name}] GPT 6.3 Astra must stay on the five driver/draft/implementation rungs"
    )
    # Shipped profiles configure two council seats (A/B) and no reviewer-c rows.
    assert not [r for r in roles_table if r['role'] == 'reviewer-c'], (
        f"[{name}] shipped profile must not configure reviewer-c"
    )
    # All OpenCode routes only fast Flash models.
    for row in all_rows:
        if row['provider'] == 'opencode':
            bm = row['base_model'].lower()
            assert 'flash' in bm, (
                f"[{name}] opencode route must be fast flash model, got: {row['line']}"
            )
            assert 'pro' not in bm and '72b' not in bm and 'r1' not in bm and 'spark' not in bm, (
                f"[{name}] opencode route has pro/nonflash/large model: {row['line']}"
            )

# Audit every self-contained shipped policy before exercising generated bindings.
shipped_order = ['quad.md', 'tri.md', 'antigravity.md', 'claude.md', 'codex.md', 'opencode-go.md']
quad_body = (root / 'providers' / 'quad.md').read_bytes().split(b'\n', 1)[1]
for profile_name in shipped_order:
    profile_path = root / 'providers' / profile_name
    print(f"Auditing shipped profile {profile_name}...")
    body = profile_path.read_bytes().split(b'\n', 1)[1]
    assert body == quad_body, f"{profile_name} body differs from quad.md below line 1"
    validate_profile_policy(profile_name, profile_path.read_text())
    print(f"ok: {profile_name} satisfies policy")

# Audit all 15 nonempty --providers combinations
print("Auditing all 15 dynamic --providers combinations in scratch config roots...")
base_providers = ['antigravity', 'claude', 'codex', 'opencode']
combos = []
for r in range(1, 5):
    for combo in itertools.combinations(base_providers, r):
        combos.append(','.join(combo))

dyn_count = 0
for combo in combos:
    dyn_count += 1
    home = scratch / f'dyn-{dyn_count}'
    opencode_dir = home / 'opencode'
    home.mkdir(parents=True, exist_ok=True)
    env = os.environ.copy()
    for k in ('OPENCODE_CONFIG', 'CODEX_HOME', 'ANTIGRAVITY_CONFIG', 'CLAUDE_CONFIG_DIR', 'T3_USERDATA_DIR'):
        env.pop(k, None)
    env['HOME'] = str(home)
    env['OPENCODE_CONFIG'] = str(opencode_dir)
    res = subprocess.run(
        ['bash', str(install_sh), '--target', 'all', '--providers', combo, '--pm', 'none'],
        env=env, capture_output=True, text=True
    )
    assert res.returncode == 0, f"Installer failed for --providers {combo}: {res.stderr}"
    rendered_providers = (opencode_dir / 'PROVIDERS.md').read_text()
    validate_profile_policy(f"dyn:{combo}", rendered_providers)
    primary = next(r for r in parse_markdown_tables(rendered_providers)['roles_table']
                   if r['role'] == 'implementer' and r['rung'] == 'primary')
    expected_path = 'antigravity'
    assert primary['provider'] == expected_path, f"selection ignored: {combo}"
    manifest = opencode_dir / '.harness-manifest'
    assert f'# providers {combo}' in manifest.read_text()
    for args in (['--force'], ['--verify'], ['--doctor']):
        check = subprocess.run(['bash', str(install_sh), '--target', 'all'] + args,
                               env=env, capture_output=True, text=True)
        assert check.returncode == 0, f"{combo} {args}: {check.stdout} {check.stderr}"
    assert rendered_providers == (opencode_dir / 'PROVIDERS.md').read_text(), f"refresh changed {combo}"
    for path, cap in ((home / '.codex/HARNESS.md', 24000), (home / '.claude/HARNESS.md', 24000),
                      (home / '.gemini/config/HARNESS.md', 24000),
                      (home / '.gemini/config/skills/_harness/HARNESS.md', 24000),
                      (home / '.gemini/config/skills/_harness/PROVIDERS.md', 24000)):
        assert path.stat().st_size < cap, str(path)
    for forbidden in (home / '.codex/AGENTS.md', home / '.claude/CLAUDE.md',
                      home / '.gemini/config/rules/HARNESS.md',
                      home / '.gemini/config/rules/PROVIDERS.md'):
        assert not forbidden.exists(), f"always-on file should not be generated: {forbidden}"
    for agent_md in (home / '.claude/agents').glob('*.md'):
        fm = agent_md.read_text().split('---', 2)[1]
        assert 'Grep' not in fm and 'Glob' not in fm, f"Claude agent frontmatter must omit Grep/Glob: {agent_md}"
    print(f"ok: dynamic profile --providers {combo}: policy, preference, refresh, verify, doctor, host caps")

print("ALL PROFILES SATISFY UNIVERSAL POLICY AUDIT: 6 shipped identical bodies, 15 generated, 45 all-host install/refresh/verify/doctor runs")
PY
