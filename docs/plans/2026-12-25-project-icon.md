# Project Icon Implementation Plan

> **For agentic workers:** REQUIRED SKILL: invoke the dispatch skill via the skill tool to implement this plan task-by-task. Execution is subagent-driven only: never execute inline. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Expose the canonical Cybernetic SDLC Harness icon at repository root (`favicon.svg`) for T3 Code and favicon discovery, display it in `README.md`, and guard consistency with a bash test.

**Auto-approved:** auto-approve: true

**Architecture:** Reuse `docs/assets/logo.svg` as the canonical vector mark, copy it as a regular file to `favicon.svg` at repository root, embed `docs/assets/logo.svg` at the top of `README.md`, and add `test/project-icon.sh` to assert existence, SVG structure, byte-identity, and README embedding. After implementation, configure the local T3 Code project `faviconPath` to `/home/dennis/work/skills/favicon.svg`.

**Tech Stack:** SVG, Markdown, Bash (`test/project-icon.sh`), T3 Code MCP (`t3_project_update`).

---

### Task 1: Root `favicon.svg`, README logo display, and `test/project-icon.sh`

**Files:**
- Create: `test/project-icon.sh`
- Create: `favicon.svg`
- Modify: `README.md:1-5`

- [ ] **Step 1: Write the failing test (`tester` red step, uncommitted)**

Create executable `test/project-icon.sh`:

```bash
#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOGO="${ROOT_DIR}/docs/assets/logo.svg"
FAVICON="${ROOT_DIR}/favicon.svg"
README="${ROOT_DIR}/README.md"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

check_svg() {
  local path="$1"
  [[ -f "$path" && ! -L "$path" ]] || fail "$path must exist as a regular file (not a symlink)"
  [[ -s "$path" ]] || fail "$path must be non-empty"
  grep -q '<svg\b' "$path" || fail "$path must contain an <svg> root element"
  grep -q '</svg>' "$path" || fail "$path must contain a closing </svg> tag"
}

check_svg "$LOGO"
check_svg "$FAVICON"

cmp -s "$LOGO" "$FAVICON" || fail "favicon.svg must be byte-identical to docs/assets/logo.svg"

grep -q 'docs/assets/logo\.svg' "$README" || fail "README.md must display docs/assets/logo.svg"

echo "PASS: project icon checks succeeded"
```

- [ ] **Step 2: Run test to verify it fails**

Run: `bash test/project-icon.sh`
Expected: FAIL with `favicon.svg must exist as a regular file (not a symlink)`

- [ ] **Step 3: Write minimal implementation (`implementer` green step)**

1. Copy `docs/assets/logo.svg` to `favicon.svg` (`cp docs/assets/logo.svg favicon.svg`).
2. Update the top of `README.md` to display `docs/assets/logo.svg` cleanly above `# Cybernetic SDLC Harness`:

```markdown
<p align="left">
  <img src="docs/assets/logo.svg" alt="Cybernetic SDLC Harness logo" width="64" height="64">
</p>

# Cybernetic SDLC Harness
```

- [ ] **Step 4: Run test to verify it passes**

Run: `chmod +x test/project-icon.sh && bash test/project-icon.sh`
Expected: `PASS: project icon checks succeeded`

- [ ] **Step 5: Commit**

```bash
git add favicon.svg README.md test/project-icon.sh
git commit -m "feat: add root favicon.svg and display project logo in README"
```
