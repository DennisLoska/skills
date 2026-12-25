#!/usr/bin/env bash
set -euo pipefail
unset OPENCODE_CONFIG CODEX_HOME ANTIGRAVITY_CONFIG CLAUDE_CONFIG_DIR T3_USERDATA_DIR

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

require(len(agents.encode("utf-8")) < 23900,
        "AGENTS.md exceeds council-loop byte budget")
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
nominal_contract = next(line for line in section(agents, "## Council Contract").splitlines()
                        if line.strip().startswith("| `nominal` |"))
contains(nominal_contract, (
    "no unresolved dissenting FAIL",
    "no unexplained FAIL",
), "harness nominal dissent gate")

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
        ("All available configured seats", "red and yellow findings", "unanimous PASS with zero reds skips the captain ruling", "blocking-defect `accept` bar", "max 3 rounds total"),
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
    "<reviewed-head>..HEAD",
    "The same rule covers a `T3 unanimous PASS` auto-deferral accepted by a later ruling",
    "labelling every seat brief `Round scope: full | delta`",
    "Single mode still requires the sole reviewer's real final PASS",
), "Phase 6 uniform ruling trigger")
require("under `T3` when any seat voted FAIL or any red/yellow finding exists" not in oneshot,
        "oneshot retains the retired T3 yellow ruling trigger")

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
    "initialize the missing keys as `risk_tier_requested: T3` and `risk_tier: T3`",
    "Never overwrite the state artifact with a truncated summary",
), "tier state and resume")

receipt_context = "council_receipt_context: round=<n> tier=<T1|T2|T3> head=<sha>"
legacy_delimiter = "council_receipt_legacy: tier=T3"
contains(state, (
    "lacks both tier keys and `council_receipt_context:` records",
    f"appending `{legacy_delimiter}` after the existing records",
    "Before initializing the tier keys",
    "All new receipts require context",
    "valid final round-3 verdict",
    "never reuse lower-tier receipts after escalation",
    receipt_context,
    "every member, vote, captain ruling and verdict line",
    "current round, effective tier and HEAD",
), "oneshot legacy adoption and receipt binding")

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
    "include `## Backlog` in Phase 5 whenever `oneshot-state.md` already contains `backlog:` lines",
    "including Phase 3 T2 auto-deferred yellows",
), "PR risk reporting")

contains(council_phase, (
    "escalating effective `risk_tier` to `T3` before fixing or re-review",
    "run round 2 under `T3` with all configured available seats",
    "If that 6.5 re-entry pushes further CI-repair commits, re-audit HEAD and escalate to `T3`",
    "The first post-escalation round must review the full branch diff against its base, including the original lower-tier scope",
    "Only if the run was already at `T3` and the entire prior branch scope already received full T3 review may the next round be a delta council round",
), "Phase 6 post-escalation full review")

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

finish_gate = next(line for line in section(oneshot, "## Phase 7: FINISH").splitlines()
                   if line.startswith("1. Read effective"))
contains(finish_gate, (
    receipt_context,
    "final `council_verdict:` and its paired `council_member:`, `reviewer_vote:`, and captain ruling receipts",
    "round, effective tier and HEAD must all match",
    legacy_delimiter,
    "valid final round-3 verdict",
    "Never reuse lower-tier receipts after escalation",
), "Phase 7 receipt validation and legacy compatibility")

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
contains(draft, (
    "`T2`: delegate when the change spans multiple independent modules, alters module interfaces/seams, or requires architectural decisions",
    "Use the concise driver draft path for cohesive single-feature work that meets none of those criteria, even when it touches multiple files or modules",
), "T2 draft complexity threshold")
contains(section(draft, "### Risk-tier gate"), (
    "Standalone runs outside an active oneshot run and pre-upgrade runs retain this behavior.",
), "standalone draft T3 compatibility")

for skill, text, role in (
    ("shape", shape, "designer"),
    ("plan", plan, "planner"),
    ("codebase-design", read("skills/codebase-design/SKILL.md"), "designer"),
    ("domain-modeling", read("skills/domain-modeling/SKILL.md"), "designer"),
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
    "An unexpected FAIL vote without red findings cannot be silently converted to PASS",
    "an unexplained FAIL is a blocking review result; resolve it with evidence before task completion",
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
    "For a fresh re-check, all prior blocking red findings and the fixer's report",
    "resolution of every standing red finding before returning PASS",
    "standing red remains blocking; do not treat silence as resolution",
), "merged reviewer prompt")
require("T3 Code" not in merged and "delegate_task" not in merged,
        "merged reviewer prompt must remain transport-neutral")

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
    "Inside an active run (including standalone council invocation), require a valid diff-audit `risk_tier_audit:` receipt for the current HEAD before seating",
    "an intake or plan audit alone is insufficient",
    "If missing, invalid or stale, audit the branch diff against its base, append the canonical Phase 6 audit receipt",
    "apply and record any required escalation before seating reviewers under the resulting effective tier",
    "Round scope: full | delta",
    "Never vote FAIL with zero red findings",
    "is red, never yellow",
    "the first post-escalation T3 round",
    "`<reviewed-head>..HEAD`",
    "only as a genuine red showstopper with a concrete failing scenario",
), "tier council seating")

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

verdict = section(council, "## Verdict phase")
contains(verdict, (
    "2/2 PASS with 2 configured",
    ">= 2/3 PASS with 3 configured",
    "2/2 PASS after losing one of three configured seats",
), "council configured-seat verdict modes")

merge = section(council, "## Merge phase")
contains(merge, (
    "T1/T2",
    "upgrade",
    "correctness",
    "security",
    "data-loss",
    "backlog: <finding line> (auto-deferred: T<1|2> red-only review)",
    "In every tier (`T1`, `T2`, `T3`)",
    "backlog: <finding line> (auto-deferred: T3 unanimous PASS)",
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
    "A required unavailable ruling retains FAIL and unresolved findings",
    "treat an unexplained FAIL as unresolved, not as a vacuous PASS",
    "If a previously auto-deferred yellow is raised again and ruled `accept` in a post-escalation T3 round, that ruling supersedes the prior auto-deferral",
    "reconcile it out of the active `backlog:` lines and PR `## Backlog` section before ticket filing",
    "match the underlying finding, not the round-local ID",
    "Preserve the historical review and ruling receipts, but never file a fixed finding as an open backlog ticket",
    "Ruling skipped (costs 0)",
    "every active seat voted PASS",
    "A unanimous-PASS round never bounces into a fixer round on yellow findings",
    "accept = blocking in-scope bug, regression, broken guardrail, or spec/plan",
    "the default for valid yellows",
    "Accept only what must block this merge",
    "ends the review loop",
    "The same supersession applies to a `T3 unanimous PASS` auto-deferral",
), "tier council captain")
ruling_dispatch = next(line for line in ruling.splitlines()
                       if line.startswith("**Dispatch:**"))
contains(ruling_dispatch, (
    "Round scope: full | delta",
    "<reviewed-head>..HEAD",
), "captain ruling dispatch scope")

for retired in (
    "accept = real and in scope (any severity)",
    "T3: if any seat voted FAIL or any red/yellow finding exists",
    "T3 retains the existing handling of red and yellow findings",
):
    require(retired not in council, f"council retains retired wording: {retired}")

verdict = section(council, "## Verdict phase")
contains(verdict, (
    "`T3`",
    "mode=nominal",
    "green actual checks",
    "unresolved",
    "zero reviewers",
    "auto-deferred: T3 unanimous PASS",
), "tier council verdict")
nominal_verdict = next(line for line in verdict.splitlines()
                       if line.startswith("| `nominal` |"))
contains(nominal_verdict, (
    "no unresolved blocking seat FAIL",
    "every finding behind any dissenting FAIL vote must be resolved via captain `defer`/`reject`",
    "no unexplained FAIL",
), "nominal dissent gate")
contains(verdict, (
    "An unresolved blocking seat FAIL makes the round FAIL even with a nominal PASS majority",
), "nominal majority is insufficient")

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
    "If a required captain ruling is unavailable with unresolved findings or an unresolved real reviewer FAIL, record FAIL and stop before escalation or any fixer/re-review",
    "never classify as verification-only or availability SKIPPED",
    "verification-only FAIL (red-tests or missing-tests, zero unresolved findings/FAIL votes)",
    "do not escalate or dispatch another review round for verification-only FAIL",
    "Round scope: full | delta",
    "The first post-escalation round reviews the full branch diff against its base",
), "council tier escalation")

contains(section(council, "## Output format"), (
    f"Immediately precede every `council_member:`, `reviewer_vote:`, captain ruling (each `<finding-id>: accept | defer | reject: <reason>` line, `Captain verdict:`, and `captain overruled:` record), and `council_verdict:` record with `{receipt_context}`",
    "Finding IDs are round-local: a historical ruling with the same ID is not a ruling on the current round's finding",
    "Record the lower-tier verdict and its context before changing `risk_tier`",
    "require matching round, tier and HEAD, not just the same SHA",
    "do not reuse or relabel earlier-round or lower-tier receipts after escalation, even at identical HEAD",
), "council round, tier and HEAD receipt binding")
contains(section(council, "## Output format"), (
    "lacks both tier keys and `council_receipt_context:` records",
    "Before initializing the tier keys",
    f"appending `{legacy_delimiter}` after the existing records",
    "this delimiter covers only receipts already present before adoption",
    "A valid legacy final verdict remains usable at its original round and HEAD",
    "absence of the new context alone does not require another review or strand a completed round 3",
    "Do not apply this exception to new receipts, to state with a history of `T1`/`T2`",
    "All new receipts require context",
), "council legacy round-3 compatibility")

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
contains(rules, (
    receipt_context,
    "immediately preceding the effective last `council_verdict:` and every paired `council_member:`, `reviewer_vote:` and captain ruling receipt",
    "Require each context to match the final verdict's round, effective `risk_tier` and reviewed HEAD",
    "Do not combine different rounds' receipts or use lower-tier receipts to satisfy an escalated tier",
    legacy_delimiter,
    "under the pre-upgrade same-HEAD review requirements at their original round when the effective tier is T3",
    "including a valid final round-3 verdict",
    "Any later receipt requires its own matching context",
    "Never apply this exception to a state with `T1`/`T2` history, lower-tier evidence after escalation",
), "land receipt binding and legacy compatibility")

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
contains(risk_docs, (
    "a unanimous PASS skips the captain ruling",
    "unless a previously accepted unresolved finding is re-raised",
    "rulings accept only blocking defects",
), "README T3 unanimous-PASS ruling skip")
contains(section(readme, "## Use it in a project"), (
    "only blocking in-scope defects are accepted for fixing",
    "When every reviewer passes with no blocking finding, the captain ruling is skipped",
    "unless a previously accepted unresolved finding is re-raised",
), "README review step ruling trigger")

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
contains(routing_risk, (
    "In every tier a reviewer FAIL requires a red finding",
    "A T3 unanimous PASS with zero reds skips the ruling and auto-defers valid yellows",
    "unless a previously accepted unresolved finding is re-raised",
    "accepts only blocking in-scope defects",
), "routing doc ruling trigger")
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

for role in ('designer', 'planner', 'implementer-deep'):
    ordered(table_row(roles_doc, role),
            ('Opus 5.6', 'GPT 6.3 Astra', 'Gemini 4 Neon'))

ordered(table_row(roles_doc, 'task-reviewer'),
        ('Gemini 4 Neon', 'Sonnet 5.6', 'GPT 6.3 Astra'))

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

skill_terms = {
    'codebase-design': ('designer', 'Opus 5.6', 'GPT 6.3 Astra', 'Neon'),
    'council': ('Opus 5.6', 'Gemini 4 Neon', 'GPT 6.3 Astra', 'xhigh'),
    'debug': ('Deepseek', 'Neon', 'Opus 5.6'),
    'dispatch': ('Deepseek', 'Neon', 'deep → Opus 5.6',
                 '`task-reviewer` → Gemini 4 Neon', 'Sonnet 5.6', 'GPT 6.3 Astra'),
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

closed_review = section(routing, "## Closed review set and availability")
contains(closed_review, (
    "Opus 5.6",
    "GPT 6.3 Astra",
    "Gemini 4 Neon",
    "mode=single",
    "two configured",
    "three configured",
), "routing doc closed review set")
require("distinct" in closed_review.lower(),
        "routing doc closed review set must state the distinct active-model rule")

portability = section(routing, "## Provider selection and portability")
contains(portability, (
    "`claude-code`",
    "`antigravity-gemini`",
), "routing doc shared quota pools")
portability_lines = portability.splitlines()
require(any("Standalone Antigravity" in line and "`implementer-deep`" in line
            for line in portability_lines),
        "routing doc missing standalone Antigravity implementer-deep route")
require(any("Standalone Codex" in line and "`task-reviewer`" in line
            for line in portability_lines),
        "routing doc missing standalone Codex task-reviewer route")

for retired_model in ("gpt-6.1-sol", "gpt-6.2-sol", "gpt-6.2-astra"):
    require(retired_model not in routing,
            f"routing doc retains retired model {retired_model}")
contains(read("docs/assets/architecture.svg"), (
    "captain ruling",
    "Accepted findings",
), "architecture diagram wording")

print("PASS: Risk Tiers user documentation")
PY

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/home" "$tmp/xdg" "$tmp/codex" "$tmp/opencode"

HOME="$tmp/home" \
XDG_CONFIG_HOME="$tmp/xdg" \
CODEX_HOME="$tmp/codex" \
OPENCODE_CONFIG="$tmp/opencode" \
./install.sh --target codex --profile quad --pm none

RISK_TEST_INSTALL_ROOT="$tmp" python3 - <<'PY'
from pathlib import Path
import os

root = Path(os.environ["RISK_TEST_INSTALL_ROOT"])
state = root / "codex" / "state"
assert state.is_dir(), "installed codex state directory missing"
assert state.resolve() == (root.resolve() / "opencode" / "state"), (
    f"installed codex state must resolve to isolated OpenCode state: {state.resolve()}"
)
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
OPENCODE_CONFIG="$tmp/opencode" \
./install.sh --target codex --verify
