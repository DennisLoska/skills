#!/usr/bin/env bash
# test/single-reviewer-council.sh - regression & contract tests for single-reviewer council mode.
# Validates single-reviewer and unavailable council contracts in all runs:
# state line format, self-review, green-tests gate, provider table policy,
# host payload limits, and retained normal/degraded/captain mode invariants.
set -euo pipefail
export LC_ALL=C
unset OPENCODE_CONFIG CODEX_HOME ANTIGRAVITY_CONFIG CLAUDE_CONFIG_DIR T3_USERDATA_DIR

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL="$ROOT/install.sh"
TMPROOT="${TMPDIR:-/tmp}/harness-single-council-test.$$"

cleanup() {
  if [ -d "$TMPROOT" ]; then
    find "$TMPROOT" -depth -delete
  fi
}
trap cleanup EXIT
mkdir -p "$TMPROOT"

passed=0
pass() { passed=$((passed + 1)); printf 'ok: %s\n' "$1"; }
fail() { printf 'FAIL: %s\n' "$1" >&2; exit 1; }

# ==============================================================================
# 1. Council SKILL.md Contract Audits
# ==============================================================================
COUNCIL_MD="$ROOT/skills/council/SKILL.md"

# 1a. Council recognizes mode=single
grep -qE 'mode=<[^>]*single[^>]*>' "$COUNCIL_MD" || grep -qF 'mode=single' "$COUNCIL_MD" || \
  fail "council SKILL.md recognizes mode=single in verdict modes"
pass "council SKILL.md recognizes mode=single"

# Single review now depends on member availability, not provider counts.
python3 - "$COUNCIL_MD" <<'PYCHECK'
from pathlib import Path
import sys
s = Path(sys.argv[1]).read_text()
for phrase in ('One available reviewer may PASS regardless of provider count',
               'inside or outside oneshot', 'Self-review is allowed',
               'reviewer_vote: PASS|FAIL reviewer=<provider/model> head=<sha>',
               'council_verdict: SKIPPED round=<n> mode=unavailable head=<sha>',
               'zero unresolved accepted findings and green actual checks (no no-tests exception)'):
    assert phrase in s, phrase
assert 'council_providers:' not in s
assert 'providers=<1|2>' not in s
PYCHECK
pass "single review and zero-member SKIPPED retain votes, checks and head binding without provider gates"

# ==============================================================================
# 2. Land SKILL.md Contract Audits
# ==============================================================================
LAND_MD="$ROOT/skills/land/SKILL.md"

# 2a. Land parses effective last council_verdict and accepts mode=single
grep -qE 'nominal\|degraded\|captain\|single|nominal\|degraded\|single\|captain' "$LAND_MD" || \
  grep -qF 'mode=single' "$LAND_MD" || \
  fail "land SKILL.md accepts mode=single in effective last council_verdict pre-merge gate"
pass "land SKILL.md accepts mode=single in pre-merge gate"

# 2b. Land enforces head=<sha> match for single mode
grep -qF 'gh pr merge --squash --match-head-commit <sha>' "$LAND_MD" || \
  fail "land SKILL.md preserves --match-head-commit <sha>"
pass "land SKILL.md preserves match-head-commit enforcement"


# ==============================================================================
# 3. Oneshot SKILL.md Contract Audits
# ==============================================================================
ONESHOT_MD="$ROOT/skills/oneshot/SKILL.md"

# 3a. Phase 6 Council records mode=single
sed -n '/^## Phase 6: COUNCIL/,/^---$/p' "$ONESHOT_MD" | grep -qF 'mode=single' || \
  fail "oneshot SKILL.md Phase 6 recognizes mode=single"
pass "oneshot SKILL.md Phase 6 records mode=single"

# 3b. Phase 7 Finish validates mode in nominal|degraded|captain|single
sed -n '/^## Phase 7: FINISH/,/^---$/p' "$ONESHOT_MD" | grep -qE 'nominal\|degraded\|captain\|single|nominal\|degraded\|single\|captain' || \
  fail "oneshot SKILL.md Phase 7 gate accepts mode=single"
pass "oneshot SKILL.md Phase 7 validates mode=single"

# 3c. State artifact documentation includes mode=single and canonical format
sed -n '/^## State Artifact/,/^## /p' "$ONESHOT_MD" | grep -qF 'mode=single' || \
  fail "oneshot SKILL.md State Artifact documents mode=single"
pass "oneshot SKILL.md State Artifact documents mode=single"


# ==============================================================================
# 4. AGENTS.md / HARNESS.md Review Contracts
# ==============================================================================
AGENTS_MD="$ROOT/AGENTS.md"

# 4a. Review contracts accept mode=single
sed -n '/^### Review contracts/,/^## /p' "$AGENTS_MD" | grep -qE 'mode=single|nominal.*degraded.*captain.*single' || \
  fail "AGENTS.md Review contracts recognize mode=single"
pass "AGENTS.md Review contracts recognize mode=single"

# 4b. Verdict modes table documents mode=single
sed -n '/^## Council Contract/,/^## /p' "$AGENTS_MD" | grep -qE '`single`' || \
  fail "AGENTS.md Council Contract documents mode=single in verdict modes table"
pass "AGENTS.md Council Contract documents mode=single"

# 4c. Retained legacy mode gates: nominal, degraded, captain
sed -n '/^## Council Contract/,/^## /p' "$AGENTS_MD" | grep -qF '`nominal`' || fail "AGENTS.md retains nominal mode"
sed -n '/^## Council Contract/,/^## /p' "$AGENTS_MD" | grep -qF '`degraded`' || fail "AGENTS.md retains degraded mode"
sed -n '/^## Council Contract/,/^## /p' "$AGENTS_MD" | grep -qF '`captain`' || fail "AGENTS.md retains captain mode"
pass "AGENTS.md retains nominal, degraded, and captain mode gates"

# 4d. AGENTS.md stays within size cap
agents_size="$(wc -c <"$AGENTS_MD")"
[ "$agents_size" -le 24000 ] || fail "AGENTS.md size ($agents_size bytes) exceeds 24000 limit"
pass "AGENTS.md stays within 24000 byte limit ($agents_size bytes)"
agents_lines="$(wc -l <"$AGENTS_MD")"
[ "$agents_lines" -le 150 ] || fail "AGENTS.md line count ($agents_lines) exceeds 150 limit"
pass "AGENTS.md stays within 150 line limit ($agents_lines lines)"


# ==============================================================================
# 5. Shipped Profiles & Single-Provider Review Table Policy
# ==============================================================================
shipped_profiles=(quad tri claude codex antigravity opencode-go)

for prof in "${shipped_profiles[@]}"; do
  prof_file="$ROOT/providers/$prof.md"
  [ -f "$prof_file" ] || fail "missing profile file $prof_file"

  # 5a. Profile has ## Single-provider review section
  grep -qF '## Single-provider review' "$prof_file" || fail "providers/$prof.md missing ## Single-provider review"

  sp_text="$(awk '/^## Single-provider review/{flag=1; next} /^## /{flag=0} flag' "$prof_file")"

  # 5b. Single-provider review permits Claude Code Opus 5.6.
  echo "$sp_text" | grep -qE '\|[[:space:]]*(claudeAgent|claude)[[:space:]]*\|[[:space:]]*claude-opus-5-6[[:space:]]*\|' || \
    fail "providers/$prof.md Single-provider review table must permit Claude Code Opus 5.6"

  # 5c. Antigravity retains Neon, Codex uses GPT 6.3 Astra.
  echo "$sp_text" | grep -qE '\|[[:space:]]*antigravity[[:space:]]*\|[[:space:]]*gemini-4-neon[[:space:]]*\|' || \
    fail "providers/$prof.md Single-provider review table missing Antigravity Neon"
  echo "$sp_text" | grep -qE '\|[[:space:]]*codex[[:space:]]*\|[[:space:]]*gpt-6\.3-astra[[:space:]]*\|' || \
    fail "providers/$prof.md Single-provider review table missing Codex GPT 6.3 Astra"

  for retired_model in gpt-6.1-sol gpt-6.2-sol gpt-6.2-astra; do
    if echo "$sp_text" | grep -qF "$retired_model"; then fail "providers/$prof.md Single-provider review table must not carry $retired_model"; fi
  done

  # 5d. OpenCode must NOT have review models in Single-provider review
  if echo "$sp_text" | grep -qE '\|[[:space:]]*(opencode)[[:space:]]*\|'; then
    fail "providers/$prof.md Single-provider review table must NOT contain OpenCode review models"
  fi

  # 5e. Two configured council seats: A Opus 5.6, B Neon, shared Astra fallback.
  python3 - "$prof_file" <<'PYSEATS'
import sys
from pathlib import Path
rows = [[c.strip() for c in line.split('|')[1:-1]] for line in Path(sys.argv[1]).read_text().splitlines() if line.startswith('|')]
roles = [c for c in rows if len(c) == 7 and c[1] in ('primary', 'fallback', 'last-resort') and c[0] in ('reviewer-a', 'reviewer-b', 'reviewer-c')]
assert not [c for c in roles if c[0] == 'reviewer-c'], roles
primaries = {c[0]: c[3] for c in roles if c[1] == 'primary'}
assert primaries == {'reviewer-a': 'claude-opus-5-6', 'reviewer-b': 'gemini-4-neon'}, primaries
assert len(set(primaries.values())) == 2
fallbacks = {c[0]: (c[2], c[3], c[4]) for c in roles if c[1] == 'fallback'}
assert fallbacks == {
    'reviewer-a': ('codex', 'gpt-6.3-astra', 'reasoningEffort=xhigh'),
    'reviewer-b': ('codex', 'gpt-6.3-astra', 'reasoningEffort=xhigh'),
}, fallbacks
section = None
single = []
for raw in Path(sys.argv[1]).read_text().splitlines():
    line = raw.strip()
    if line.startswith('## '):
        section = line[3:].strip()
        continue
    if section == 'Single-provider review' and line.startswith('|'):
        cells = [c.strip() for c in line.split('|')[1:-1]]
        if not cells or cells[0] == 'provider' or all(set(c) <= {'-'} for c in cells):
            continue
        single.append(tuple(cells))
assert len(single) == 3, single
assert set(single) == {
    ('claudeAgent', 'claude-opus-5-6', 'effort=xhigh', 'anthropic', 'ok'),
    ('codex', 'gpt-6.3-astra', 'reasoningEffort=xhigh', 'openai', 'ok'),
    ('antigravity', 'gemini-4-neon', 'thought_level=xhigh', 'google', 'ok'),
}, single
PYSEATS
done
pass "all shipped profiles satisfy single-provider review table policy (Opus 5.6/GPT 6.3 Astra/Neon, OpenCode excluded, two configured A/B seats with shared Astra fallback)"


# ==============================================================================
# 6. Multi-Host Installer Target Compilation & Payload Limits
# ==============================================================================
HOST_HOME="$TMPROOT/install-host"
HOME="$HOST_HOME" "$INSTALL" --target all --pm none </dev/null >"$TMPROOT/install.out" 2>&1 || {
  cat "$TMPROOT/install.out" >&2
  fail "install.sh --target all --pm none failed"
}

# 6a. Check installed on-demand payload presence and size limits
for check_tuple in \
  "$HOST_HOME/.codex/HARNESS.md:24000" \
  "$HOST_HOME/.claude/HARNESS.md:24000" \
  "$HOST_HOME/.gemini/config/HARNESS.md:24000" \
  "$HOST_HOME/.gemini/config/skills/_harness/HARNESS.md:24000" \
  "$HOST_HOME/.gemini/config/skills/_harness/PROVIDERS.md:24000" \
  "$HOST_HOME/.config/opencode/HARNESS.md:24000"; do
  file="${check_tuple%%:*}"
  cap="${check_tuple##*:}"
  [ -f "$file" ] || fail "installed target file missing: $file"
  size="$(wc -c <"$file")"
  [ "$size" -lt "$cap" ] || fail "installed file $file size ($size bytes) exceeds cap ($cap bytes)"
done
pass "installed on-demand host payloads exist and stay within instruction size limits"

# 6b. Installed contracts propagate mode=single
grep -qE 'mode=single' "$HOST_HOME/.codex/HARNESS.md" || fail "installed .codex/HARNESS.md missing mode=single"
grep -qE 'mode=single' "$HOST_HOME/.claude/HARNESS.md" || fail "installed .claude/HARNESS.md missing mode=single"
grep -qE 'mode=single' "$HOST_HOME/.gemini/config/skills/_harness/HARNESS.md" || fail "installed .gemini/config/skills/_harness/HARNESS.md missing mode=single"
pass "installed host contracts propagate mode=single across all target hosts"


# ==============================================================================
# 7. Canonical State Format & Gate Validation Scenarios
# ==============================================================================
# Audit real source and installed instruction contracts; no test-only verdict engine.
python3 - "$ROOT" "$HOST_HOME" <<'PYCONTRACT'
import re
import sys
from pathlib import Path
root, home = map(Path, sys.argv[1:])
def section(text, heading):
    return text.split(heading, 1)[1].split('\n## ', 1)[0]
def require(text, *phrases):
    for phrase in phrases:
        assert phrase in text, f"missing contract: {phrase}"
canonical = 'council_verdict: PASS|FAIL round=<n> mode=single reviewer=<provider/model> head=<sha>'
for rel in ('AGENTS.md', 'skills/council/SKILL.md', 'skills/oneshot/SKILL.md'):
    text = (root / rel).read_text()
    require(text, canonical, 'council_verdict: SKIPPED round=<n> mode=unavailable head=<sha>',
            'council_member:', 'head=<sha>')
    assert 'council_providers:' not in text, rel
    assert 'author model conflict' not in text, rel
# Audit every operative review prompt/profile as well as installed consumers.
operative = [root / 'AGENTS.md', root / 'README.md', root / 'docs/skill-model-routing.md']
operative += list((root / 'skills').rglob('*.md')) + list((root / 'providers').glob('*.md'))
for path in operative:
    text = path.read_text()
    for obsolete in ('author model conflict', 'Exclude every author model',
                     'No council seat may review code authored by the identical model',
                     'degraded task-review: single-family host', 'council_providers:',
                     'providers=<1|2>', 'audited oneshot single',
                     'outside audited oneshot', 'Resolve author exclusions'):
        assert obsolete not in text, (path, obsolete)
land = (root / 'skills/land/SKILL.md').read_text()
require(land, 'effective last', 'council_verdict: PASS', 'council_verdict: SKIPPED',
        'mode=unavailable', 'green actual checks', 'zero unresolved accepted findings',
        'same-head available reviewer votes/rulings', '--match-head-commit <sha>',
        'Actual review FAIL', 'stale/missing evidence', 'unrecognized verdict/mode combinations')
configured_verdicts = (
    '2/2 PASS with 2 configured',
    '>= 2/3 PASS with 3 configured',
    '2/2 PASS after losing one of three configured seats',
)
agents = (root / 'AGENTS.md').read_text()
require(agents, *configured_verdicts)
assert 'two use degraded' not in agents, 'AGENTS.md obsolete phrase: two use degraded'
council = (root / 'skills/council/SKILL.md').read_text()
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
for obsolete in (
    'configured three-seat council',
    'two use degraded',
    'all 3, both in degraded mode',
):
    assert obsolete not in council, obsolete
oneshot = (root / 'skills/oneshot/SKILL.md').read_text()
assert 'reason=tier-limit-T1' in oneshot, 'oneshot missing reason=tier-limit-T1'
assert 'unselected configured seats' in oneshot, 'oneshot must scope tier-limit-T1 to unselected configured seats'
assert re.search(r'nominal\b[^\n.]{0,80}\b(?:2|two) configured', oneshot), \
    'oneshot must distinguish nominal with 2 configured seats'
assert re.search(r'degraded\b[^\n.]{0,80}\b(?:3|three) configured', oneshot), \
    'oneshot must distinguish degraded with 3 configured seats'
assert 'reason=tier-limit-T1' in land, 'land missing reason=tier-limit-T1'
assert 'configured members' in land, 'land must scope attempts/skips and tier-limit-T1 to configured members'
assert re.search(r'nominal\b[^\n.]{0,80}\b(?:2|two) configured', land), \
    'land must distinguish nominal with 2 configured seats'
assert re.search(r'degraded\b[^\n.]{0,80}\b(?:3|three) configured', land), \
    'land must distinguish degraded with 3 configured seats'
quality_prompt = (root / 'skills/dispatch/quality-reviewer-prompt.md').read_text()
assert 'full 3-seat branch loop' not in quality_prompt, 'quality prompt keeps obsolete 3-seat loop'
assert 'full configured council branch loop' in quality_prompt, \
    'quality prompt must reference full configured council branch loop'
for harness in ('.codex/HARNESS.md', '.claude/HARNESS.md', '.gemini/config/HARNESS.md',
                '.gemini/config/skills/_harness/HARNESS.md', '.config/opencode/HARNESS.md'):
    text = (home / harness).read_text()
    require(text, canonical, 'council_member:', 'council_verdict: SKIPPED',
            'green actual verification', 'The same model may author and review.',
            *configured_verdicts)
    require(text, '| `nominal` |', '| `degraded` |', '| `captain` |', '| `single` |')
# Installer copies actual source skills; inspect every installed copy without assuming host layout.
for skill in ('council', 'oneshot', 'land'):
    copies = list(home.rglob(f'{skill}/SKILL.md'))
    assert len(copies) >= 4, (skill, copies)
    for copy in copies:
        assert copy.read_text() == (root / 'skills' / skill / 'SKILL.md').read_text(), copy
print('ok: source and all installed contracts enforce single boundaries and normal retention')
PYCONTRACT
pass "real installed contracts: availability, self-review, fresh heads, green checks and retained modes"

# ==============================================================================
# 8. Compacted Claude-Only Single-Provider Captain-Seat Scoping Regression
# ==============================================================================
CLAUDE_HOME="$TMPROOT/claude-compacted"
CLAUDE_CFG="$CLAUDE_HOME/.claude"
HOME="$CLAUDE_HOME" CLAUDE_CONFIG_DIR="$CLAUDE_CFG" "$INSTALL" --target claude --profile claude --pm none </dev/null >"$TMPROOT/claude-install.out" 2>&1 || {
  cat "$TMPROOT/claude-install.out" >&2
  fail "install.sh --target claude --profile claude --pm none failed"
}

CLAUDE_PROVIDERS="$CLAUDE_CFG/PROVIDERS.md"
[ -f "$CLAUDE_PROVIDERS" ] || fail "installed Claude PROVIDERS.md missing: $CLAUDE_PROVIDERS"
[ ! -e "$CLAUDE_CFG/CLAUDE.md" ] || fail "installer should not generate user-owned CLAUDE.md"
claude_size="$(wc -c <"$CLAUDE_PROVIDERS")"
[ "$claude_size" -lt 24000 ] || fail "installed Claude PROVIDERS.md size ($claude_size bytes) exceeds 24000 limit"

python3 - "$COUNCIL_MD" "$CLAUDE_PROVIDERS" <<'PYCOMPACT'
import sys
from pathlib import Path

council = Path(sys.argv[1]).read_text()
profile_part = Path(sys.argv[2]).read_text()

# 1. Council SKILL.md must define structural table-based captain-seat scoping
#    (model/provider-agnostic) so prose compaction cannot strip the guardrail.
for phrase in (
    "exclusively to `reviewer-a`",
    "captain-seat recovery only",
    "never seats `reviewer-b` or `reviewer-c` concurrently",
):
    assert phrase in council, f"skills/council/SKILL.md missing structural scoping phrase: {phrase}"

# 2. Verify installed Claude profile tables retain the two-seat council,
#    shared Astra fallback and single Claude recovery model.
assert "# Claude provider profile\n" in profile_part, "missing Claude provider profile heading in PROVIDERS.md"

section = "roles"
role_rows = []
backup_rows = []
single_rows = []
for raw in profile_part.splitlines():
    line = raw.strip()
    if line.startswith("## "):
        heading = line[3:].strip()
        if heading in ("Quota pools", "Backup ladder", "Single-provider review", "Project management"):
            section = heading
        else:
            section = "roles"
        continue
    if not line.startswith("|"):
        continue
    cells = [c.strip() for c in line.split("|")[1:-1]]
    if not cells or all(set(c) <= {"-"} for c in cells):
        continue
    if section == "roles" and len(cells) == 7 and cells[0] != "role":
        role_rows.append(cells)
    elif section == "Backup ladder" and len(cells) == 7 and cells[0] != "order":
        backup_rows.append(cells)
    elif section == "Single-provider review" and len(cells) == 5 and cells[0] != "provider":
        single_rows.append(cells)

# Exactly one Claude single-provider model: Opus 5.6.
sp_models = [(c[0], c[1]) for c in single_rows]
claude_sp = [m for p, m in sp_models if p in ("claude", "claudeAgent")]
assert claude_sp == ["claude-opus-5-6"], f"expected one Claude single-provider model, got {claude_sp}"
assert set(sp_models) == {
    ("claudeAgent", "claude-opus-5-6"),
    ("codex", "gpt-6.3-astra"),
    ("antigravity", "gemini-4-neon"),
}, sp_models

council_rows = [c for c in role_rows if c[0].startswith("reviewer-")]
assert not [c for c in council_rows if c[0] == "reviewer-c"], "shipped profile must not configure reviewer-c"
council_opus = [c for c in council_rows if c[3] == "claude-opus-5-6"]
assert council_opus and all(c[0] == "reviewer-a" for c in council_opus), f"unexpected non-reviewer-a Opus council row: {council_opus}"
council_neon = [c for c in council_rows if c[3] == "gemini-4-neon"]
assert council_neon and all(c[0] == "reviewer-b" for c in council_neon), f"unexpected non-reviewer-b Neon council row: {council_neon}"
council_astra = [c for c in council_rows if c[3] == "gpt-6.3-astra"]
assert council_astra, "expected council role rows for gpt-6.3-astra"
assert {c[0] for c in council_astra} == {"reviewer-a", "reviewer-b"}, f"expected Astra on both council seats: {council_astra}"
backup_astra = [c for c in backup_rows if c[3] == "gpt-6.3-astra" and any(r.strip().startswith("reviewer-") for r in c[1].split(","))]
assert backup_astra, "expected council backup row for gpt-6.3-astra"
assert set(r.strip() for r in backup_astra[0][1].split(",")) == {"reviewer-a", "reviewer-b"}, backup_astra
PYCOMPACT
pass "compacted Claude CLAUDE.md preserves two-seat council tables and single Claude Opus recovery ($claude_size bytes)"

printf '\nALL SINGLE-REVIEWER COUNCIL TESTS PASSED: %d assertions\n' "$passed"
