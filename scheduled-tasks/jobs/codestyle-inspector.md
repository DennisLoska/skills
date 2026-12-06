---
id: codestyle-inspector
title: Codestyle Inspector
version: 6
mode: pr-capable
optional_tools: rg, jq
---
Keep the codebase coherent on critical and high-importance architectural and convention boundaries. This job covers high-impact pattern drift (broken module boundaries, unsafe error handling, violated architectural rules), not lint noise or minor cosmetic preferences.

### 1. Establish the norms
Read, in this order:
1. `AGENTS.md`, `CLAUDE.md`, `CONTRIBUTING.md`, `GLOSSARY.md`, ADRs (`docs/adr`, `docs/decisions`), and the linter and formatter configs;
2. the dominant pattern in the codebase for each concern.

A documented convention beats the dominant pattern.

### 2. Detect critical/high-importance drift
Prioritize code changed in the last 7 days (`git log --since="7 days ago" --name-only`), compared against the established norm. Then sample the rest of the codebase. Focus only on **critical and high-importance** drift that harms correctness, reliability, security, or architectural boundaries:
- error handling (swallowed errors, unhandled rejections, bypassing canonical error/result boundaries);
- module and layer boundary violations (e.g. shared/client code importing server-only modules, bypassing config/env validation);
- validation and schema bypasses at API or trust boundaries;
- data fetching, HTTP client, or state-management patterns where drift causes bugs or race conditions;
- broken ADR or documented `AGENTS.md` invariants.

Ignore minor stylistic variations, subjective preferences, import ordering, and low-importance cosmetic drift.

### 3. Act
- **Small, high-importance convergence** (5 files or fewer, mechanical, test-covered, critical or high importance): implement on Gemini 4 Neon (without oneshot), review with Gemini 4 Neon (`delegate_task`), ensure the PR is in a mergeable state with green CI, and merge it.
- **Larger high-importance migrations:** file a GitHub issue (`priority:high` or `priority:critical`) that names the canonical pattern (with an exemplar at `path:line`), lists the offenders, and proposes an incremental plan.
- **Unimportant or low-severity drift:** ignore completely.
- Where a lint rule or boundary test can enforce a critical convention in <= 5 files, include it in the fix or issue so the drift cannot recur.
- Type label: `codestyle`.
