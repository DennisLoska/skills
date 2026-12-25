#!/usr/bin/env bash
# Regression: universal effort ceiling and quad review eligibility.
# All installs use throwaway HOME/config roots.
set -euo pipefail
unset OPENCODE_CONFIG CODEX_HOME ANTIGRAVITY_CONFIG CLAUDE_CONFIG_DIR T3_USERDATA_DIR
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d)"
trap 'find "$scratch" -depth -delete' EXIT
mkdir "$scratch/home"
sed 's/reasoningEffort=high/reasoningEffort=xhigh/g' "$ROOT/providers/codex.md" > "$scratch/unsafe.md"
if HOME="$scratch/home" bash "$ROOT/install.sh" --target codex --profile-file "$scratch/unsafe.md" --pm none >"$scratch/out" 2>"$scratch/err"; then
  echo 'FAIL: unsafe GPT effort accepted' >&2; exit 1
fi
rg -q 'effort above high' "$scratch/err"
[ ! -e "$scratch/home/.codex" ]
echo 'ok: unsafe GPT effort rejected before writes'

# Exercise every validator table, valid lower levels, model independence, and
# generated configurations without using the account's real HOME/config.
python3 - "$ROOT" "$scratch" <<'PY'
import os
from pathlib import Path
import subprocess
import sys
root, scratch = map(Path, sys.argv[1:])

# The routed profile fixtures must already expose the refreshed council, deep,
# implementation and operational ladders.
quad_profile = (root / 'providers/quad.md').read_text()
for required in (
    '| reviewer-a | fallback | codex | gpt-6.3-astra | reasoningEffort=xhigh | openai | ok |',
    '| reviewer-b | fallback | codex | gpt-6.3-astra | reasoningEffort=xhigh | openai | ok |',
    '| 5 | reviewer-a,reviewer-b | codex | gpt-6.3-astra | reasoningEffort=xhigh | openai | ok |',
    '| reviewer-b | primary | antigravity | gemini-4-neon | thought_level=xhigh | google | ok |',
    '| 1 | task-reviewer | antigravity | gemini-4-neon | thought_level=medium | google | ok |',
    '| implementer | primary | antigravity | gemini-4-neon | thought_level=high | google | ok |',
    '| implementer-deep | primary | claudeAgent | claude-opus-5-6 | effort=high | anthropic | ok |',
    '| implementer-deep | last-resort | antigravity | gemini-4-neon | thought_level=high | google | ok |',
    '| task-reviewer | last-resort | codex | gpt-6.3-astra | reasoningEffort=medium | openai | ok |',
):
    assert required in quad_profile, f'missing shipped profile policy fixture: {required}'
base = quad_profile
count = 0

def invoke(text, expected, diagnostic=''):
    global count
    count += 1
    assert text != base or expected == 0, 'negative fixture did not change its source'
    profile = scratch / f'case-{count}.md'
    home = scratch / f'home-{count}'
    home.mkdir()
    profile.write_text(text)
    env = os.environ.copy()
    for key in ('OPENCODE_CONFIG', 'CODEX_HOME', 'ANTIGRAVITY_CONFIG', 'CLAUDE_CONFIG_DIR', 'T3_USERDATA_DIR'):
        env.pop(key, None)
    env['HOME'] = str(home)
    result = subprocess.run(['bash', str(root / 'install.sh'), '--target', 'codex', '--profile-file', str(profile), '--pm', 'none'], env=env, capture_output=True, text=True)
    assert result.returncode == expected, (count, result.returncode, result.stderr)
    if diagnostic:
        assert diagnostic in result.stderr, (count, result.stderr)
    if expected:
        assert not (home / '.codex').exists(), count

# Guard replacement fixtures so profile migrations cannot make negative tests no-ops.
for fixture in (
    '| 1 | task-reviewer | antigravity | gemini-4-neon | thought_level=medium |',
    '| codex | gpt-6.3-astra | reasoningEffort=xhigh |',
    '| driver | fallback | codex | gpt-6.3-astra | reasoningEffort=medium |',
    '| implementer | primary | antigravity | gemini-4-neon | thought_level=high | google |',
    '| implementer-deep | primary | claudeAgent | claude-opus-5-6 | effort=high | anthropic | ok |',
    '| implementer-deep | last-resort | antigravity | gemini-4-neon | thought_level=high | google | ok |',
    '| task-reviewer | primary | antigravity | gemini-4-neon | thought_level=medium | google | ok |',
    '| reviewer-b | primary | antigravity | gemini-4-neon | thought_level=xhigh | google | ok |',
):
    assert fixture in base, f'missing live mutation fixture: {fixture}'
for effort in ('xhigh', 'max', 'ultra', 'ultrathink', 'ultracode', 'unknown'):
    diagnostic = 'invalid effort' if effort == 'unknown' else 'effort above high'
    for role in ('driver', 'compaction', 'tester'):
        lines = base.splitlines()
        matched = False
        for i, line in enumerate(lines):
            if line.startswith(f'| {role} | primary |'):
                cells = [c.strip() for c in line.split('|')[1:-1]]
                if cells[2] == 'antigravity':
                    key = 'thought_level'
                elif cells[2] == 'codex':
                    key = 'reasoningEffort'
                elif cells[2] == 'opencode':
                    key = 'variant'
                else:
                    key = 'effort'
                cells[4] = key + '=' + effort
                lines[i] = '| ' + ' | '.join(cells) + ' |'
                matched = True
        assert matched, f'missing {role} primary row'
        mutated = '\n'.join(lines)
        assert mutated != base, f'{role} mutation unchanged'
        invoke(mutated, 1, diagnostic)
    invoke(base.replace('| 1 | task-reviewer | antigravity | gemini-4-neon | thought_level=medium |', f'| 1 | task-reviewer | antigravity | gemini-4-neon | thought_level={effort} |'), 1, diagnostic)
    invoke(base.replace('| codex | gpt-6.3-astra | reasoningEffort=xhigh |', f'| codex | gpt-6.3-astra | reasoningEffort={effort} |'), 0 if effort == 'xhigh' else 1, '' if effort == 'xhigh' else diagnostic)
for effort in ('-', 'reasoningEffort=none', 'reasoningEffort=minimal', 'reasoningEffort=low', 'reasoningEffort=medium', 'reasoningEffort=high'):
    invoke(base.replace('| driver | fallback | codex | gpt-6.3-astra | reasoningEffort=medium |', f'| driver | fallback | codex | gpt-6.3-astra | {effort} |'), 0)
custom_c = base + '\n## Custom roles\n| reviewer-c | primary | codex | gpt-6.3-astra | reasoningEffort=xhigh | openai | ok |\n'
invoke(custom_c, 0)
c_dup = custom_c.replace('| reviewer-c | primary | codex | gpt-6.3-astra |', '| reviewer-c | primary | codex | claude-opus-5-6 |')
assert c_dup != custom_c
invoke(c_dup, 1, 'share primary model claude-opus-5-6')
b_dup = base.replace(
    '| reviewer-b | primary | antigravity | gemini-4-neon | thought_level=xhigh | google | ok |',
    '| reviewer-b | primary | claudeAgent | claude-opus-5-6 | effort=xhigh | anthropic | ok |',
)
assert b_dup != base
invoke(b_dup, 1, 'share primary model claude-opus-5-6')
# The preferred captain can be an implementation model in a profile; runtime
# self-review is allowed without captain handoff.
invoke(base.replace('| implementer | primary | antigravity | gemini-4-neon | thought_level=high | google |', '| implementer | primary | claudeAgent | claude-opus-5-6 | effort=high | anthropic |'), 0)
allowed = {'gpt-6.3-astra', 'claude-opus-5-6', 'gemini-4-neon'}
task_allowed = {'gemini-4-neon', 'claude-sonnet-5-6', 'gpt-6.3-astra'}
retired_codex = {'gpt-6.1-sol', 'gpt-6.2-sol', 'gpt-6.2-astra'}
retired_models = {
    'gemini-4-carbon', 'gemini-3.8-flash',
    'gpt-6.1-sol', 'gpt-6.2-sol', 'gpt-6.2-astra',
    'gemini-4-' + 'hydro' + 'gen',
    'claude-' + 'fa' + 'ble-5-2',
    'claude-opus-5-' + '5',
}
retired_option_key = 'thinking' + '_level'
non_review_astra = 0
task_astra_last_resort = False
section = 'roles'
for line in base.splitlines():
    if line.startswith('## '): section = line[3:].strip()
    cells = [c.strip() for c in line.split('|')[1:-1]]
    if not cells: continue
    if section == 'Backup ladder' and cells[0].isdigit():
        if cells[1] == '*' or any(r.startswith('reviewer-') or r == 'task-reviewer' for r in cells[1].split(',')):
            permitted = task_allowed if cells[1] == 'task-reviewer' else allowed
            assert cells[3] in permitted, line
    elif section == 'Single-provider review' and cells[0] not in ('provider', '---'):
        assert (cells[0], cells[1]) in {('claudeAgent', 'claude-opus-5-6'), ('codex', 'gpt-6.3-astra'), ('antigravity', 'gemini-4-neon')}, line
    elif len(cells) == 7 and cells[0] in ('task-reviewer', 'reviewer-a', 'reviewer-b', 'reviewer-c'):
        permitted = task_allowed if cells[0] == 'task-reviewer' else allowed
        assert cells[3] in permitted, line
        if cells[0] == 'task-reviewer' and cells[1] == 'last-resort':
            assert cells[3] == 'gpt-6.3-astra', line
            task_astra_last_resort = True
    elif len(cells) == 7 and cells[1] in ('primary', 'fallback', 'last-resort'):
        assert cells[3].split('/')[-1] not in retired_codex, line
        non_review_astra += cells[3].split('/')[-1] == 'gpt-6.3-astra'
assert non_review_astra == 5, non_review_astra
assert task_astra_last_resort, 'task-reviewer last-resort must be GPT 6.3 Astra'
# Audit configured rows rather than forbidden-level prose or negative fixtures.
profiles = sorted((root / 'providers').glob('*.md'))
for profile in profiles:
    profile_text = profile.read_text()
    assert retired_option_key not in profile_text, (profile, retired_option_key)
    section = 'roles'
    for line in profile_text.splitlines():
        if line.startswith('## '): section = line[3:].strip()
        cells = [c.strip() for c in line.split('|')[1:-1]]
        if not cells: continue
        if section == 'Backup ladder' and cells[0].isdigit():
            provider, model, effort = cells[2], cells[3], cells[4]
        elif section == 'Single-provider review' and cells[0] not in ('provider', '---'):
            provider, model, effort = cells[0], cells[1], cells[2]
        elif len(cells) == 7 and cells[1] in ('primary', 'fallback', 'last-resort'):
            provider, model, effort = cells[2], cells[3], cells[4]
        else:
            continue
        base_model = model.split('/')[-1]
        assert base_model not in retired_models, (profile, line)
        if provider == 'antigravity' and effort != '-':
            assert effort.startswith('thought_level='), (profile, line)
        council = (section == 'Single-provider review' or (len(cells) == 7 and (cells[0] in ('reviewer-a', 'reviewer-b', 'reviewer-c') or set(cells[1].split(',')) <= {'reviewer-a', 'reviewer-b', 'reviewer-c'})))
        assert (council and effort in {'effort=xhigh', 'reasoningEffort=xhigh', 'thought_level=xhigh'}) or effort == '-' or effort.split('=', 1)[-1] in {'none', 'minimal', 'low', 'medium', 'high'}, (profile, line)
print(f'ok: {count} installer validation cases and quad review route audit')
print(f'ok: {len(profiles)} shipped profiles audited for configured effort and retired models')
PY
