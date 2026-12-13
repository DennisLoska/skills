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

# The routed profile fixtures must already expose the new captain recovery and split review models.
quad_profile = (root / 'providers/quad.md').read_text()
for required in (
    '| reviewer-a | fallback | claudeAgent | claude-fable-5-2 | effort=xhigh |',
    '| 7 | reviewer-a | claudeAgent | claude-fable-5-2 | effort=xhigh |',
    '| reviewer-b | primary | codex | gpt-6.3-astra | reasoningEffort=xhigh |',
    '| codex | gpt-6.3-astra | reasoningEffort=xhigh |',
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
    '| 3 | task-reviewer | claudeAgent | claude-opus-5-5 | effort=high |',
    '| codex | gpt-6.3-astra | reasoningEffort=xhigh |',
    '| driver | fallback | codex | gpt-6.3-astra | reasoningEffort=high |',
    '| implementer | primary | antigravity | gemini-4-neon | thinking_level=high | google |',
    '| implementer-deep | primary | codex | gpt-6.3-astra | reasoningEffort=high | openai | ok |',
    '| implementer-deep | last-resort | claudeAgent | claude-opus-5-5 | effort=high | anthropic | ok |',
    '| task-reviewer | primary | claudeAgent | claude-opus-5-5 | effort=high | anthropic | ok |',
):
    assert fixture in base, f'missing live mutation fixture: {fixture}'
for effort in ('xhigh', 'max', 'ultra', 'ultrathink', 'ultracode', 'unknown'):
    diagnostic = 'invalid effort' if effort == 'unknown' else 'effort above high'
    for role in ('driver', 'compaction', 'tester'):
        lines = base.splitlines()
        for i, line in enumerate(lines):
            if line.startswith(f'| {role} | primary |'):
                cells = [c.strip() for c in line.split('|')[1:-1]]
                cells[4] = 'reasoningEffort=' + effort
                lines[i] = '| ' + ' | '.join(cells) + ' |'
        invoke('\n'.join(lines), 1, diagnostic)
    invoke(base.replace('| 3 | task-reviewer | claudeAgent | claude-opus-5-5 | effort=high |', f'| 3 | task-reviewer | claudeAgent | claude-opus-5-5 | effort={effort} |'), 1, diagnostic)
    invoke(base.replace('| codex | gpt-6.3-astra | reasoningEffort=xhigh |', f'| codex | gpt-6.3-astra | reasoningEffort={effort} |'), 0 if effort == 'xhigh' else 1, '' if effort == 'xhigh' else diagnostic)
for effort in ('-', 'reasoningEffort=none', 'reasoningEffort=minimal', 'reasoningEffort=low', 'reasoningEffort=medium', 'reasoningEffort=high'):
    invoke(base.replace('| driver | fallback | codex | gpt-6.3-astra | reasoningEffort=high |', f'| driver | fallback | codex | gpt-6.3-astra | {effort} |'), 0)
invoke(base.replace('| reviewer-c | primary | antigravity | gemini-4-neon | thinking_level=xhigh | google |', '| reviewer-c | primary | codex | gpt-6.3-astra | reasoningEffort=xhigh | openai |'), 1, 'share primary model gpt-6.3-astra')
# The preferred captain can be an implementation model in a profile; runtime
# self-review is allowed without captain handoff.
invoke(base.replace('| implementer | primary | antigravity | gemini-4-neon | thinking_level=high | google |', '| implementer | primary | claudeAgent | claude-opus-5-5 | effort=high | anthropic |'), 0)
allowed = {'gpt-6.3-astra', 'claude-opus-5-5', 'gemini-4-neon'}
captain_only = {'claude-fable-5-2'}
task_allowed = {'claude-opus-5-5', 'claude-fable-5-2', 'gemini-4-neon'}
retired_codex = {'gpt-6.1-sol', 'gpt-6.2-sol', 'gpt-6.2-astra'}
non_review_astra = 0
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
        assert (cells[0], cells[1]) in {('claudeAgent', 'claude-opus-5-5'), ('claudeAgent', 'claude-fable-5-2'), ('antigravity', 'gemini-4-neon'), ('codex', 'gpt-6.3-astra')}, line
    elif len(cells) == 7 and cells[0] in ('task-reviewer', 'reviewer-a', 'reviewer-b', 'reviewer-c'):
        permitted = task_allowed if cells[0] == 'task-reviewer' else ((allowed | captain_only) if cells[:2] == ['reviewer-a', 'fallback'] else allowed)
        assert cells[3] in permitted, line
        if cells[0] == 'task-reviewer':
            assert cells[3] != 'gpt-6.3-astra', f'task-reviewer keeps GPT 6.3 Astra out of its ladder: {line}'
    elif len(cells) == 7 and cells[1] in ('primary', 'fallback', 'last-resort'):
        assert cells[3].split('/')[-1] not in retired_codex, line
        non_review_astra += cells[3].split('/')[-1] == 'gpt-6.3-astra'
assert non_review_astra == 5, non_review_astra
# Audit configured rows rather than forbidden-level prose or negative fixtures.
profiles = sorted((root / 'providers').glob('*.md'))
for profile in profiles:
    section = 'roles'
    for line in profile.read_text().splitlines():
        if line.startswith('## '): section = line[3:]
        cells = [c.strip() for c in line.split('|')[1:-1]]
        if not cells: continue
        if section == 'Backup ladder' and cells[0].isdigit():
            model, effort = cells[3:5]
        elif section == 'Single-provider review' and cells[0] not in ('provider', '---'):
            model, effort = cells[1:3]
        elif len(cells) == 7 and cells[1] in ('primary', 'fallback', 'last-resort'):
            model, effort = cells[3:5]
        else:
            continue
        base_model = model.split('/')[-1]
        assert base_model not in {'gemini-4-carbon', 'gemini-3.8-flash', 'gpt-6.1-sol', 'gpt-6.2-sol', 'gpt-6.2-astra'}, (profile, line)
        council = (section == 'Single-provider review' or (len(cells) == 7 and (cells[0] in ('reviewer-a', 'reviewer-b', 'reviewer-c') or set(cells[1].split(',')) <= {'reviewer-a', 'reviewer-b', 'reviewer-c'})))
        assert (council and effort in {'effort=xhigh', 'reasoningEffort=xhigh', 'thinking_level=xhigh'}) or effort == '-' or effort.split('=', 1)[-1] in {'none', 'minimal', 'low', 'medium', 'high'}, (profile, line)
print(f'ok: {count} installer validation cases and quad review route audit')
print(f'ok: {len(profiles)} shipped profiles audited for configured effort and retired models')
PY
