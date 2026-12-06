#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

python3 - <<'PY'
from pathlib import Path
import re

def read(path):
    return Path(path).read_text(encoding="utf-8")

def require(condition, message):
    if not condition:
        raise AssertionError(message)

def contains(text, literals, context):
    for literal in literals:
        require(
            literal in text,
            f"{context}: missing {literal!r}",
        )

def section(text, heading):
    match = re.search(
        rf"^{re.escape(heading)}\s*$",
        text,
        re.MULTILINE,
    )
    require(match is not None, f"missing heading {heading}")
    remaining = text[match.end():]
    next_section = re.search(r"^## ", remaining, re.MULTILINE)
    return remaining[:next_section.start()] if next_section else remaining

agents = read("AGENTS.md")
oneshot = read("skills/oneshot/SKILL.md")
dispatch = read("skills/dispatch/SKILL.md")
shape = read("skills/shape/SKILL.md")
plan = read("skills/plan/SKILL.md")
draft = section(dispatch, "## Draft Delegation Adapter (shape/design/plan only)")

require(len(agents.encode("utf-8")) < 23800,
        "AGENTS.md exceeds Risk Tiers byte budget")
require(len(agents.encode("utf-8")) < 24000,
        "AGENTS.md exceeds installer byte limit")
require(len(agents.splitlines()) <= 150,
        "AGENTS.md exceeds installer line limit")

contains(section(agents, "## Risk Tiers"), (
    "T1",
    "T2",
    "T3",
    "default",
    "risk_tier",
    "monotonic",
    "same-HEAD",
    "cleanup",
    "accepted council red",
    "skills/oneshot/SKILL.md",
), "harness risk contract")
contains(section(agents, "## Risk Tiers"), (
    "standalone skills honor active-run `risk_tier`",
    "outside runs or in legacy state use `T3`",
), "standalone tier resolution")

risk = section(oneshot, "## Risk Tiers")

contains(risk, (
    "`T1`",
    "`T2`",
    "`T3`",
    "fast",
    "standard",
    "critical",
    "default to `T2`",
    "case-insensitively",
    "tier 1 risk level",
    "tier 2 risk level",
    "tier 3 risk level",
    "only when they qualify the `oneshot` execution mode",
    "fast checkout",
    "standard export format",
    "choose the higher tier",
    "legacy `T3`",
), "tier selection")

contains(risk, (
    "Authentication",
    "authorization",
    "permission enforcement",
    "security/trust boundaries",
    "Secrets",
    "credentials",
    "Payments",
    "billing",
    "trading execution",
    "Irreversible",
    "Public releases",
    "high-impact architectural",
    "High-risk-adjacent",
    "`T1` -> `T2`",
    "not filename alone",
    "escalate conservatively to `T3`",
    "Phase 1 intake",
    "Phase 2 plan completion",
    "Phase 3 mid-dispatch",
    "Pre-Phase 4",
    "Pre-Phase 5",
    "Pre-Phase 6",
    "unchanged HEAD",
    "announce escalation immediately",
    "never downgrade",
), "risk escalation and audits")

contains(risk, (
    "| 1. Shape |",
    "| 2. Plan |",
    "| 3. Dispatch |",
    "| 4. Verify |",
    "| 5. Land (PR) |",
    "| 6.5. CI |",
    "| 6. Council |",
    "| 7. Finish |",
    "1 merged Spec + Quality pass",
    "1 fix + fresh re-check",
    "max 1 round",
    "max 3 rounds",
    "reason=tier-limit-T1",
    "red-only blocking",
    "same-HEAD",
    "runtime cleanup",
), "tier phase matrix")

matrix = section(risk, "### Phase matrix")
rows = {}
for line in matrix.splitlines():
    if not line.startswith("|"):
        continue
    cells = tuple(cell.strip() for cell in line.strip("|").split("|"))
    require(len(cells) == 4, f"phase matrix: expected four cells: {line}")
    phase, t1, t2, t3 = cells
    require(phase not in rows, f"phase matrix: duplicate row {phase}")
    rows[phase] = (t1, t2, t3)

require(rows.get("Phase") == ("`T1` fast", "`T2` standard", "`T3` critical"),
        "phase matrix: unexpected tier column order")
for phase, clauses in (
    ("3. Dispatch", (
        ("skip task reviews",),
        ("1 merged Spec + Quality pass", "max 1 fix + fresh re-check", "no final task review"),
        ("separate sequential Stage 1 and Stage 2", "; final task review"),
    )),
    ("6. Council", (
        ("One healthy configured reviewer", "reason=tier-limit-T1", "red-only blocking", "max 1 round while T1"),
        ("All available configured seats", "red-only blocking", "max 1 round while T2"),
        ("All available configured seats", "red and yellow findings", "max 3 rounds total"),
    )),
):
    require(phase in rows, f"phase matrix: missing row {phase}")
    for tier, cell, literals in zip(("T1", "T2", "T3"), rows[phase], clauses):
        contains(cell, literals, f"phase matrix {phase} {tier}")

contains(matrix, (
    "exclude auto-deferred yellows from the captain ruling findings list",
    "blocking reds and FAIL causes only",
), "lower-tier council ruling policy")
council_phase = section(oneshot, "## Phase 6: COUNCIL (consensus with review captain, max 3 rounds)")
contains(council_phase, (
    "exclude auto-deferred yellows from the captain ruling findings list",
    "blocking reds and FAIL causes only",
), "Phase 6 lower-tier captain ruling")

state = section(oneshot, "## State Artifact")
contains(state, (
    "risk_tier_requested",
    "risk_tier",
    "risk_tier_escalation:",
    "risk_tier_audit:",
    "risk_tier_requested: <T1|T2|T3>",
    "risk_tier: <T1|T2|T3>",
    'risk_tier_escalation: from=<T1|T2> to=<T2|T3> phase=<n> reason="<reason>" head=<sha>',
    'risk_tier_audit: phase=<n> head=<sha> result=<ok|escalated> [reason="<reason>"]',
    "task_review: skipped reason=risk-tier-T1 task=<task-id> head=<sha>",
    "immutable",
    "append-only",
    "Never re-apply the `T2` default",
    "never downgrade",
    "legacy `T3`",
    "Never overwrite the state artifact with a truncated summary",
), "tier state and resume")

for heading in (
    "## Phase 1: SHAPE",
    "## Phase 2: PLAN",
    "## Phase 3: DISPATCH",
    "## Phase 4: VERIFY",
    "## Phase 5: LAND - push and file the PR",
    "## Phase 6: COUNCIL (consensus with review captain, max 3 rounds)",
    "## Phase 7: FINISH",
):
    contains(
        section(oneshot, heading),
        ("risk_tier",),
        heading,
    )

contains(section(oneshot, "## Phase 5: LAND - push and file the PR"), (
    "## Risk tier",
    "requested tier",
    "effective tier",
    "escalation events",
), "PR risk reporting")

contains(section(oneshot, "## Phase 7: FINISH"), (
    "Risk tier: <effective> (<name>)",
    "verification SHA",
    "Council verdict",
    "Runtime cleanup:",
    "## Risk tier",
    "## Budget",
    "`T3`",
    "mode=nominal",
), "final risk reporting")

draft = section(dispatch, "## Draft Delegation Adapter (shape/design/plan only)")
contains(draft, (
    "risk_tier",
    "T1",
    "T2",
    "T3",
    "cohesive single-feature",
    "module interfaces/seams",
    "multiple independent modules",
    "architectural decisions",
    "before walking the role ladder",
    "no silent driver fallback",
    "legacy driver drafting path",
    "codebase-design",
    "domain-modeling",
), "draft tier adapter")

for skill, text, role in (
    ("shape", shape, "designer"),
    ("plan", plan, "planner"),
):
    handoff = section(text, "## Profile-driven draft handoff")
    contains(handoff, (
        "risk_tier",
        "`T1`",
        "`T2`",
        "`T3`",
        f"for `{role}` from the active `PROVIDERS.md`",
        "Draft Delegation Adapter",
        "legacy driver path",
        "Worker recursion guard",
        "canonical docs",
    ), f"{skill} tier handoff")

reviews = section(dispatch, "## Review Stages")
contains(reviews, (
    "### T1",
    "### T2",
    "### T3",
    "task_review: skipped reason=risk-tier-T1 task=<task-id> head=<sha>",
    "skip the final task review",
    "merged-reviewer-prompt.md",
    "yellow-only",
    "backlog: <finding line> (auto-deferred: T2 task review)",
    "at most 1 fresh fixer + 1 fresh merged re-check",
    "persistent red",
    "debug",
    "Stage 1",
    "Stage 2",
    "separate, sequential",
    "Never combine",
    "final task review",
    'role: "review"',
    'mode: "async"',
    "shared-checkout",
), "tier task review")

t1_reviews = reviews.split("### T1", 1)[1].split("### T2", 1)[0]
t2_reviews = reviews.split("### T2", 1)[1].split("### T3", 1)[0]
t3_reviews = reviews.split("### T3", 1)[1]

contains(t1_reviews, (
    "skip per-task",
    "skip the final task review",
    "risk-tier-T1",
), "T1 task review skip")

contains(t2_reviews, (
    "merged-reviewer-prompt.md",
    "auto-deferred: T2 task review",
    "at most 1 fresh fixer + 1 fresh merged re-check",
    "persistent red",
    "omit the separate final task review",
), "T2 review cap")

contains(t3_reviews, (
    "Stage 1",
    "spec-reviewer-prompt.md",
    "Stage 2",
    "quality-reviewer-prompt.md",
    "separate, sequential",
    "Never combine",
    "final task review",
), "T3 review ordering")
require(
    t3_reviews.index("spec-reviewer-prompt.md")
    < t3_reviews.index("quality-reviewer-prompt.md"),
    "T3 spec review must precede quality review",
)

require(Path("skills/dispatch/merged-reviewer-prompt.md").is_file(),
        "merged task reviewer prompt is missing")
merged = read("skills/dispatch/merged-reviewer-prompt.md")
contains(merged, (
    "task-reviewer",
    "`high`",
    'role: "review"',
    'mode: "async"',
    'isolation: "shared"',
    "fresh clientRequestId",
    "tester-written",
    "GLOSSARY.md",
    "security",
    "data integrity",
    "spec compliance",
    "code quality",
    "FAIL only for red",
    "yellow-only review returns PASS",
    "path:line: emoji severity: problem. fix.",
    "Tests status:",
    "Never edit",
), "merged reviewer prompt")

templates = section(dispatch, "## Prompt Templates")
contains(templates, (
    "merged-reviewer-prompt.md",
    "spec-reviewer-prompt.md",
    "quality-reviewer-prompt.md",
), "task reviewer templates")

print("PASS: tier draft delegation and task review contracts")

print("PASS: core Risk Tiers contracts")

council = read("skills/council/SKILL.md")
verify = read("skills/verify/SKILL.md")
land = read("skills/land/SKILL.md")

request = section(council, "## Request phase")
contains(request, (
    "risk_tier",
    "T1",
    "A -> B -> C",
    "one healthy configured reviewer",
    "reason=tier-limit-T1",
    "T2/T3",
    "all available configured seats",
    "reviewer_vote: PASS|FAIL reviewer=<provider/model> head=<sha>",
), "tier council seating")

merge = section(council, "## Merge phase")
contains(merge, (
    "T1/T2",
    "upgrade",
    "correctness",
    "security",
    "data-loss",
    "backlog: <finding line> (auto-deferred: T<1|2> red-only review)",
), "tier council severity classification")

ruling = section(council, "## Captain ruling")
contains(ruling, (
    "T1/T2",
    "zero reds",
    "skip the captain ruling",
    "FAIL vote",
    "T3",
    "red/yellow",
    "captain overruled:",
), "tier council captain")

verdict = section(council, "## Verdict phase")
contains(verdict, (
    "`T3`",
    "mode=nominal",
    "green actual checks",
    "unresolved",
    "zero reviewers",
), "tier council verdict")

rounds_heading = "## Round loop (max 3 review rounds total)"
rounds = section(council, rounds_heading)
contains(rounds, (
    "max 1 round",
    "accepted red",
    "unresolved real FAIL",
    "before dispatching any fixer",
    'risk_tier_escalation: from=T<1|2> to=T3 phase=6 reason="Accepted council red requires fresh review after fix" head=<sha>',
    "round 2 under T3",
    "all available configured seats",
    "cumulative",
    "15 real reviewer dispatches",
    "Phase 6.5",
    "same-HEAD",
    "round-3 FAIL",
), "council tier escalation")

contains(section(council, "## No test suite"), (
    "`T3`",
    "`mode=nominal`",
    "T1/T2",
    "provisional: no-tests",
    "no-tests decision: proceed",
), "council no-tests tier gate")

contains(council, (
    "Preserve all canonical keys",
    "risk_tier_requested",
    "risk_tier",
    "risk_tier_escalation:",
    "risk_tier_audit:",
    "Never overwrite the state artifact with a truncated summary",
), "council tier state preservation")

contains(section(verify, "## Pipeline Integration"), (
    "`T1`",
    "`T2`",
    "`T3`",
    "risk_tier",
    "never relax",
    "test suite, lint, typecheck, build",
    "verification exit gate",
    "unresolved cleanup",
    "`mode=nominal`",
    "no-tests",
), "verification tier invariants")

pr = section(land, "## Part 1 - File the PR (oneshot Phase 5)")
contains(pr, (
    "## Risk tier",
    "requested tier",
    "effective tier",
    "escalation events",
    "auto-deferred yellows",
    "## Budget",
    "## Backlog",
    "No emdash anywhere",
), "PR tier and backlog reporting")

backlog = section(land, "## Part 4 - Backlog tickets (after merge)")
contains(backlog, (
    "auto-deferred yellows",
    "backlog:",
    "backlog filed:",
    "## Backlog",
    "deduplicated",
), "auto-deferred ticket filing")

rules = section(land, "## Rules")
contains(rules, (
    "risk_tier",
    "`T3`",
    "`mode=nominal`",
    "T1/T2",
    "green actual verification",
    "--match-head-commit <sha>",
    "zero unresolved accepted findings",
    "reviewer_vote: PASS reviewer=<provider/model> head=<sha>",
    "reason=tier-limit-T1",
    "SKIPPED",
    "final cleanup gate",
), "risk-tier land merge gate")

print("PASS: tier council, verification and land contracts")

readme = read("README.md")
routing = read("docs/skill-model-routing.md")

risk_docs = section(readme, "## Risk Tiers")
contains(risk_docs, (
    "T1",
    "T2",
    "T3",
    "default",
    "oneshot fast",
    "oneshot standard",
    "oneshot tier 3",
    "one available reviewer",
    "merged",
    "red-only",
    "auto-escalate",
    "same-HEAD",
    "cleanup",
    "diagram",
), "README Risk Tiers")

routing_risk = section(routing, "## Risk Tiers and routing")
contains(routing_risk, (
    "T1",
    "T2",
    "T3",
    "default",
    "dispatch frequency",
    "provider model ladders",
    "effort ceilings",
    "review allowlists",
    "risk_tier",
    "tier-limit-T1",
    "no new verdict modes",
), "Risk Tiers routing documentation")

print("PASS: Risk Tiers user documentation")
PY

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/home" "$tmp/xdg" "$tmp/codex"

HOME="$tmp/home" \
XDG_CONFIG_HOME="$tmp/xdg" \
CODEX_HOME="$tmp/codex" \
./install.sh --target codex --profile quad --pm none

RISK_TEST_INSTALL_ROOT="$tmp" python3 - <<'PY'
from pathlib import Path
import os

root = Path(os.environ["RISK_TEST_INSTALL_ROOT"])
harnesses = list(root.rglob("HARNESS.md"))
assert harnesses, "installed HARNESS.md missing"

source = Path("AGENTS.md").read_bytes()
for harness in harnesses:
    installed = harness.read_bytes()
    assert installed == source, (
        f"installed harness differs from AGENTS.md: {harness}"
    )
    assert len(installed) < 24000, (
        f"installed harness exceeds byte ceiling: {harness}"
    )
    assert len(installed.decode("utf-8").splitlines()) <= 150

source_prompt = Path(
    "skills/dispatch/merged-reviewer-prompt.md"
).read_bytes()

prompts = list(root.rglob("merged-reviewer-prompt.md"))
assert prompts, "merged task-review prompt was not installed"

for prompt in prompts:
    assert prompt.read_bytes() == source_prompt, (
        f"installed merged prompt differs from source: {prompt}"
    )
    installed_dispatch = prompt.parent / "SKILL.md"
    assert installed_dispatch.is_file()
    text = installed_dispatch.read_text(encoding="utf-8")
    assert "merged-reviewer-prompt.md" in text
    assert "risk-tier-T1" in text

installed_controllers = [
    path for path in root.rglob("SKILL.md")
    if path.parent.name == "oneshot"
]
assert installed_controllers, "installed oneshot skill missing"

for skill in installed_controllers:
    text = skill.read_text(encoding="utf-8")
    assert "## Risk Tiers" in text
    assert "risk_tier_requested" in text
    assert "risk_tier_escalation:" in text
    assert "risk_tier_audit:" in text

print("PASS: installed Risk Tiers harness and merged-review prompt")
PY

HOME="$tmp/home" \
XDG_CONFIG_HOME="$tmp/xdg" \
CODEX_HOME="$tmp/codex" \
./install.sh --target codex --verify
