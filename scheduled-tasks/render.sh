#!/usr/bin/env bash
# Render a scheduled-task prompt: preamble + job body, placeholders filled from projects.tsv.
# Usage: scheduled-tasks/render.sh <job-id> <project> [projects.tsv]
set -euo pipefail

dir="$(cd "$(dirname "$0")" && pwd)"
job="${1:?usage: render.sh <job-id> <project> [projects.tsv]}"
project="${2:?usage: render.sh <job-id> <project> [projects.tsv]}"
registry="${3:-$dir/projects.tsv}"
job_file="$dir/jobs/$job.md"

[ -f "$job_file" ] || { echo "render.sh: unknown job: $job" >&2; exit 2; }
[ -f "$registry" ] || { echo "render.sh: registry not found: $registry (copy projects.example.tsv)" >&2; exit 2; }

row="$(RENDER_PROJECT="$project" awk -F '\t' '
  { sub(/\r$/, "") }
  /^[[:space:]]*$/ || /^[[:space:]]*#/ { next }
  ("" $1 == "" ENVIRON["RENDER_PROJECT"]) { print; exit }
' "$registry")"
[ -n "$row" ] || { echo "render.sh: project not in registry: $project" >&2; exit 2; }

repo="$(printf '%s\n' "$row" | awk -F '\t' '{ print $2 }')"
toolchain_col="$(printf '%s\n' "$row" | awk -F '\t' '{ print $3 }')"
[ -n "$repo" ] || { echo "render.sh: missing repo for project: $project" >&2; exit 2; }

front() {
  awk -v k="$1" '
    /^---$/ { n++; next }
    n == 1 {
      if (in_list) {
        if ($0 ~ /^[[:space:]]*-[[:space:]]+/) {
          val = $0
          sub(/^[[:space:]]*-[[:space:]]+/, "", val)
          sub(/[[:space:]]+$/, "", val)
          vals = (vals == "" ? val : vals ", " val)
          next
        }
        in_list = 0
      }
      if (index($0, k ":") == 1) {
        val = substr($0, length(k) + 2)
        sub(/^[[:space:]]+/, "", val)
        sub(/[[:space:]]+$/, "", val)
        if (val == "") {
          in_list = 1
        } else {
          vals = val
          exit
        }
      }
    }
    n >= 2 { exit }
    END { print vals }
  ' "$job_file"
}

id="$(front id)"
title="$(front title)"
version="$(front version)"
mode="$(front mode)"
optional_tools_raw="$(front optional_tools)"

[ -n "$id" ] || { echo "render.sh: missing id in $job_file" >&2; exit 2; }
[ "$id" = "$job" ] || { echo "render.sh: front matter id '$id' does not match job '$job' in $job_file" >&2; exit 2; }
[ -n "$title" ] || { echo "render.sh: missing title in $job_file" >&2; exit 2; }
[ -n "$version" ] || { echo "render.sh: missing version in $job_file" >&2; exit 2; }

optional_tools="$(awk -v s="$optional_tools_raw" '
  BEGIN {
    n = split(s, a, /[[:space:],]+/)
    out = ""
    for (i = 1; i <= n; i++) {
      if (a[i] != "") out = (out == "" ? a[i] : out ", " a[i])
    }
    print out
  }
')"
tools_optional_yaml="$(awk -v s="$optional_tools_raw" '
  BEGIN {
    n = split(s, a, /[[:space:],]+/)
    out = ""
    for (i = 1; i <= n; i++) {
      if (a[i] != "") {
        item = a[i] ": <present|missing>"
        out = (out == "" ? item : out ", " item)
      }
    }
    print out
  }
')"

tools_required_rule='Verify required CLIs (`git`, `gh`) via `command -v`; if either is missing, fast-fail with `missing-cli-<tool>`.'
tools_required_yaml='{ git: <present|missing>, gh: <present|missing> }'

case "$mode" in
  pr-capable)
    checkout_rule='Verify the checkout is clean (`git status --porcelain` is empty) before branching; if dirty, fast-fail with `dirty-working-tree`.'
    toolchain_requirement='required'
    toolchain_rule='Check the repo'\''s pinned toolchain files (`.mise.toml`, `.tool-versions`, `.nvmrc`, `package.json`, `rust-toolchain.toml`, `pyproject.toml`) and verify required runtimes (Node, npm/pnpm/yarn, Bun, Cargo, Go, Python -- whichever the repo uses) and installed dependencies (e.g. `node_modules`, virtualenvs, lockfile caches) are available to run tests, lint, typecheck, and build. Fast-fail with `toolchain-mismatch` or `missing-dependencies` if a required runtime or dependency set is missing.'
    if [ -n "$toolchain_col" ]; then
      toolchain_rule="${toolchain_rule} Project toolchain: ${toolchain_col}."
    fi
    toolchain_yaml='{ runtime: "<tool@version|missing|not-checked>", dependencies: <installed|missing|not-checked> }'
    provider_requirement='required'
    provider_rule='Call `orchestrator_capabilities` once and confirm `antigravity` / `gemini-4-neon` (with `thought_level: "high"`) is reachable for the mandatory fresh review; if unavailable, record `unreachable` and fast-fail with `review-model-unreachable`.'
    blocker_tokens='`missing-cli-<tool>`, `gh-auth-failed`, `gh-repo-inaccessible`, `git-remote-unreachable`, `dirty-working-tree`, `toolchain-mismatch`, `missing-dependencies`, `review-model-unreachable`'
    ;;
  issues-only)
    checkout_rule='Check `git status --porcelain` and record `clean` or `dirty`; if the checkout is dirty, do not modify it -- inspect `<remote>/<default-branch>` directly via git read commands.'
    toolchain_requirement='n/a'
    toolchain_rule='Not applicable for `issues-only` jobs (no code changes, builds, or tests are run). Record `toolchain: n/a`.'
    toolchain_yaml='n/a'
    provider_requirement='non-blocking'
    provider_rule='Call `orchestrator_capabilities` once and record whether `antigravity` / `gemini-4-neon` (`thought_level: "high"`) is `ok` or `unreachable`. This check is non-blocking for `issues-only` jobs (no code review is needed).'
    blocker_tokens='`missing-cli-<tool>`, `gh-auth-failed`, `gh-repo-inaccessible`, `git-remote-unreachable`'
    ;;
  *)
    echo "render.sh: invalid or missing mode in $job_file: ${mode:-<empty>} (expected pr-capable or issues-only)" >&2
    exit 2
    ;;
esac

{
  cat "$dir/preamble.md"
  awk '/^---$/ && n < 2 { n++; next } n >= 2' "$job_file"
} | RENDER_JOB_ID="$job" \
    RENDER_JOB_TITLE="$title" \
    RENDER_TEMPLATE_VERSION="$version" \
    RENDER_PROJECT="$project" \
    RENDER_REPO="$repo" \
    RENDER_OPTIONAL_TOOLS="$optional_tools" \
    RENDER_TOOLS_REQUIRED_RULE="$tools_required_rule" \
    RENDER_CHECKOUT_RULE="$checkout_rule" \
    RENDER_TOOLCHAIN_REQUIREMENT="$toolchain_requirement" \
    RENDER_TOOLCHAIN_RULE="$toolchain_rule" \
    RENDER_TOOLCHAIN_YAML="$toolchain_yaml" \
    RENDER_PROVIDER_REQUIREMENT="$provider_requirement" \
    RENDER_PROVIDER_RULE="$provider_rule" \
    RENDER_BLOCKER_TOKENS="$blocker_tokens" \
    RENDER_TOOLS_REQUIRED_YAML="$tools_required_yaml" \
    RENDER_TOOLS_OPTIONAL_YAML="$tools_optional_yaml" \
    awk '
      BEGIN {
        map["JOB_ID"] = ENVIRON["RENDER_JOB_ID"]
        map["JOB_TITLE"] = ENVIRON["RENDER_JOB_TITLE"]
        map["TEMPLATE_VERSION"] = ENVIRON["RENDER_TEMPLATE_VERSION"]
        map["PROJECT"] = ENVIRON["RENDER_PROJECT"]
        map["REPO"] = ENVIRON["RENDER_REPO"]
        map["OPTIONAL_TOOLS"] = ENVIRON["RENDER_OPTIONAL_TOOLS"]
        map["TOOLS_REQUIRED_RULE"] = ENVIRON["RENDER_TOOLS_REQUIRED_RULE"]
        map["CHECKOUT_RULE"] = ENVIRON["RENDER_CHECKOUT_RULE"]
        map["TOOLCHAIN_REQUIREMENT"] = ENVIRON["RENDER_TOOLCHAIN_REQUIREMENT"]
        map["TOOLCHAIN_RULE"] = ENVIRON["RENDER_TOOLCHAIN_RULE"]
        map["TOOLCHAIN_YAML"] = ENVIRON["RENDER_TOOLCHAIN_YAML"]
        map["PROVIDER_REQUIREMENT"] = ENVIRON["RENDER_PROVIDER_REQUIREMENT"]
        map["PROVIDER_RULE"] = ENVIRON["RENDER_PROVIDER_RULE"]
        map["BLOCKER_TOKENS"] = ENVIRON["RENDER_BLOCKER_TOKENS"]
        map["TOOLS_REQUIRED_YAML"] = ENVIRON["RENDER_TOOLS_REQUIRED_YAML"]
        map["TOOLS_OPTIONAL_YAML"] = ENVIRON["RENDER_TOOLS_OPTIONAL_YAML"]
        count = 0
        failed = 0
      }
      {
        line = $0
        out = ""
        while ((pos = index(line, "{{")) > 0) {
          if (pos > 1 && substr(line, pos - 1, 1) == "$") {
            out = out substr(line, 1, pos + 1)
            line = substr(line, pos + 2)
            continue
          }
          rest = substr(line, pos + 2)
          end = index(rest, "}}")
          if (end == 0) {
            break
          }
          key = substr(rest, 1, end - 1)
          if (key in map) {
            out = out substr(line, 1, pos - 1) map[key]
            line = substr(rest, end + 2)
          } else if (key ~ /^[A-Z0-9_]+$/) {
            printf "render.sh: unexpanded placeholder: {{%s}}\n", key > "/dev/stderr"
            failed = 1
            exit 2
          } else {
            out = out substr(line, 1, pos + 1)
            line = substr(line, pos + 2)
          }
        }
        lines[++count] = out line
      }
      END {
        if (failed) exit 2
        for (i = 1; i <= count; i++) print lines[i]
      }
    '
