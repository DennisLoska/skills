# Project Icon Design

**Status:** auto-approve: true ("Implement this in auto mode end-to-end")
**Date:** 2026-12-25
**Risk tier:** T2 (standard)

## Purpose

Give the `skills` (Cybernetic SDLC Harness) repository a consistent project icon visible in T3 Code's sidebar and displayed in `README.md`, backed by a root `favicon.svg` for standard favicon and T3 Code auto-discovery.

## Assumptions

- Reuse the existing `docs/assets/logo.svg` (256x256 Cybernetic SDLC Harness mark) as the canonical icon so branding stays consistent with `docs/assets/architecture.svg`.
- Place a byte-identical copy at repo root `favicon.svg` (regular file, not a symlink) so T3 Code auto-discovery works on fresh clones across platforms and matches standard favicon conventions.
- Display `docs/assets/logo.svg` cleanly at the top of `README.md`.
- Update the local T3 Code project `skills` (`03fedc0f-ba4d-4828-b28f-3766caf23102`) `faviconPath` to `/home/dennis/work/skills/favicon.svg` so the icon appears immediately in T3 Code.
- No web app or remote deployment exists for `skills`; "merged and deployed" maps to merging the PR to `master` and updating the local T3 Code project `faviconPath`.

## Approaches Considered

### Approach A (Recommended): Canonical `docs/assets/logo.svg` + Root `favicon.svg` Copy + README Display + T3 Code `faviconPath`

- **Pros:** Visually consistent with existing `docs/assets/logo.svg` and `docs/assets/architecture.svg`; crisp vector SVG at every sidebar and README size; works on all OSes without symlink issues; auto-discovered by T3 Code and browsers; enforced in sync via a bash test.
- **Cons:** Duplicates a small 2.7 KB SVG file at two paths, mitigated by a `cmp -s` regression test.

### Approach B: Symlink `favicon.svg -> docs/assets/logo.svg`

- **Pros:** Single file on disk.
- **Cons:** Symlinks break on Windows checkouts and some static/raw viewers.

### Approach C: Generate a New Raster PNG Icon

- **Pros:** Fresh artwork.
- **Cons:** Breaks visual consistency with existing `logo.svg` / `architecture.svg`, adds binary bloat, and blurs at small sidebar sizes compared to SVG.

**Chosen:** Approach A (auto-approved).

## Design (auto-approved)

### Architecture & Files

1. `docs/assets/logo.svg` (existing, unchanged): canonical 256x256 Cybernetic SDLC Harness vector logo.
2. `favicon.svg` (new): byte-identical copy of `docs/assets/logo.svg` at repository root for T3 Code auto-discovery and standard favicon lookup.
3. `README.md` (modified): display `docs/assets/logo.svg` cleanly above or beside the `# Cybernetic SDLC Harness` heading with descriptive alt text and bounded display width (`64` px).
4. `test/project-icon.sh` (new, executable): lightweight bash test verifying:
   - `docs/assets/logo.svg` and `favicon.svg` both exist as regular files (not symlinks).
   - Both contain a valid `<svg` root element and closing `</svg>`.
   - `cmp -s docs/assets/logo.svg favicon.svg` succeeds (byte-identical).
   - `README.md` references `docs/assets/logo.svg`.
5. Local T3 Code project update (runtime/local, not git-tracked): call `t3_project_update` for project `03fedc0f-ba4d-4828-b28f-3766caf23102` with `faviconPath: "/home/dennis/work/skills/favicon.svg"`.

### Error Handling & Constraints

- No changes to `install.sh`, `skills/`, `agents/`, or `providers/`.
- No emdash characters (U+2014) in any added or modified text.
- Existing test suites under `test/` must continue to pass unchanged.

### Testing

- Run `bash test/project-icon.sh` (TDD red first, then green).
- Run existing test scripts in `test/` during verification to confirm zero regressions.
