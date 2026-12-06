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

print("PASS: core Risk Tiers contracts")
PY
