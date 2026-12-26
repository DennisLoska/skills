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
