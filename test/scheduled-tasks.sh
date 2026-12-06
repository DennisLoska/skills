#!/usr/bin/env bash
# Regression contract for scheduled task v6 templates and renderer.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 - "$ROOT" <<'PY'
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import shutil
import yaml

root = Path(sys.argv[1])
base = root / "scheduled-tasks"
jobs = {
    "security-inspector": ("pr-capable", {"osv-scanner", "zizmor", "actionlint", "gitleaks", "cargo-audit", "pip-audit", "govulncheck"}),
    "codestyle-inspector": ("pr-capable", {"rg", "jq"}),
    "garbage-collector": ("pr-capable", {"knip", "depcheck", "ts-prune", "cargo-machete", "cargo-udeps", "vulture"}),
    "project-board-inspector": ("issues-only", {"jq"}),
}
errors = []

def require(ok, message):
    if not ok:
        errors.append(message)

def front_matter(path):
    text = path.read_text()
    match = re.match(r"^---\n(.*?)\n---\n", text, re.S)
    require(match is not None, f"{path.name}: missing front matter")
    if not match:
        return {}, text
    fields = {}
    for line in match.group(1).splitlines():
        m = re.match(r"^([a-z_]+):\s*(.*)$", line)
        if m:
            fields[m.group(1)] = m.group(2).strip()
        elif line.startswith("  - ") and "optional_tools" in fields:
            fields["optional_tools"] += "\n" + line[4:].strip()
    return fields, text

def run(job, project="acme", registry=None):
    cmd = [str(base / "render.sh"), job, project]
    if registry is not None:
        cmd.append(str(registry))
    return subprocess.run(cmd, text=True, capture_output=True)

example_registry = base / "projects.example.tsv"

rendered = {}
for job, (mode, expected_tools) in jobs.items():
    path = base / "jobs" / f"{job}.md"
    fields, _ = front_matter(path)
    require(fields.get("version") == "6", f"{job}: version must be 6")
    require(fields.get("mode") == mode, f"{job}: mode must be {mode}")
    require("optional_tools" in fields, f"{job}: optional_tools missing")
    actual = set(re.findall(r"[A-Za-z0-9][A-Za-z0-9._-]*", fields.get("optional_tools", "")))
    require(expected_tools <= actual, f"{job}: optional_tools missing {sorted(expected_tools-actual)}")
    result = run(job, registry=example_registry)
    require(result.returncode == 0, f"{job}: render exited {result.returncode}: {result.stderr.strip()}")
    rendered[job] = result.stdout
    out = result.stdout
    yaml_blocks = re.findall(r"(?m)^[ \t]*```yaml[ \t]*\n(.*?)^[ \t]*```[ \t]*$", out, re.S)
    preflight_block = next((block for block in yaml_blocks if re.search(r"(?m)^[ \t]*preflight:", block)), None)
    require(preflight_block is not None, f"{job}: fenced preflight YAML missing")
    if preflight_block is not None:
        doc = yaml.safe_load(preflight_block)
        expected_keys = {"job", "repo", "visibility", "default_branch", "checkout", "github_auth",
                         "toolchain", "provider_review_model", "tools_required", "tools_optional",
                         "outstanding_work", "status", "blocker"}
        pf = doc.get("preflight") if isinstance(doc, dict) else None
        require(isinstance(pf, dict) and set(pf) == expected_keys, f"{job}: preflight YAML keys mismatch")
        def contains_none(value):
            if value is None: return True
            if isinstance(value, dict): return any(contains_none(k) or contains_none(v) for k, v in value.items())
            if isinstance(value, list): return any(contains_none(item) for item in value)
            return False
        if isinstance(pf, dict):
            require(not contains_none(pf), f"{job}: preflight YAML contains null")
            require(pf.get("tools_required") == {"git": "<present|missing>", "gh": "<present|missing>"}, f"{job}: tools_required YAML mismatch")
            optional = pf.get("tools_optional")
            require(isinstance(optional, dict) and set(optional) == expected_tools and all(v == "<present|missing>" for v in optional.values()), f"{job}: tools_optional YAML mismatch")
            require(pf.get("outstanding_work") == {"open_prs": [], "open_issues": []}, f"{job}: outstanding_work YAML mismatch")
            if mode == "issues-only": require(pf.get("toolchain") == "n/a", f"{job}: issues-only toolchain must be n/a")
            else: require(isinstance(pf.get("toolchain"), dict) and set(pf["toolchain"]) == {"runtime", "dependencies"}, f"{job}: pr-capable toolchain YAML mismatch")
    require(not re.search(r"{{[A-Z0-9_]+}}", re.sub(r"\$\{\{.*?\}\}", "", out)), f"{job}: unexpanded placeholder")
    require("version 6" in out and "acme-org/acme" in out and "acme" in out, f"{job}: rendered identity/version missing")
    require("LINEAR_TEAM" not in out and "LINEAR_PROJECT" not in out and "Linear is retired" in out,
            f"{job}: retired Linear tracker reference remains")
    require("1. **Preflight (required before any work).**" in out, f"{job}: required preflight ground rule missing")
    required = ["preflight:", f"job: {job}", "repo: acme-org/acme", "visibility:", "default_branch:",
                "checkout:", "github_auth:", "toolchain:", "provider_review_model:", "tools_required:",
                "tools_optional:", "outstanding_work:", "open_prs:", "open_issues:", "status:", "blocker:"]
    for item in required:
        require(item in out, f"{job}: preflight missing {item}")
    for tool in expected_tools:
        require(re.search(rf"{re.escape(tool)}:\s*(?:<present\|missing>|present\|missing)", out) is not None,
                f"{job}: preflight tools_optional lacks {tool} present/missing mapping")
    for token in ["gh auth status", "gh repo view acme-org/acme --json nameWithOwner,defaultBranchRef,visibility",
                  "git fetch --all --prune", "If `origin` is a fork of it", "Never commit to `main` or `master`",
                  "orchestrator_capabilities", "antigravity", "gemini-4-neon", 'thought_level: "high"',
                  f"head:sched/{job}", f"--label sched:{job}", "outcome: pr-merged", "outcome: ticket", "outcome: clean",
                  "outcome: blocked", "delegate_task", "No oneshot harness", "use the `oneshot` harness"]:
        require(token in out, f"{job}: required instruction absent: {token}")
    require(re.search(r"(?i)tip sha", out) is not None, f"{job}: tracking tip SHA instruction missing")
    require(re.search(r"preflight:[\s\S]{0,1600}status:\s*<pass\|blocked>[\s\S]{0,200}blocker:\s*<none\|specific-prerequisite>", out) is not None,
            f"{job}: preflight status/blocker schema incomplete")
    require(re.search(r"(?i)(?:include|emit)[^\n]{0,100}preflight:[^\n]{0,180}(?:final report|summary)[^\n]{0,120}outcome:", out) is not None,
            f"{job}: final report preflight ordering instruction missing")
    if mode == "issues-only":
        require("not-checked" in out, f"{job}: skipped checks must document not-checked")
        require(re.search(r"toolchain:\s*(?:n/a|(?:\n\s+[a-z_]+:\s*n/a)+)", out) is not None, f"{job}: issues-only toolchain must be n/a")
        require(re.search(r"(?i)non-blocking", out) is not None, f"{job}: provider check must be explicitly non-blocking")
        require(re.search(r"(?i)dirty[^\n]{0,100}(?:inspect|use)[^\n]{0,100}<remote>/<default-branch>", out) is not None,
                f"{job}: dirty checkout must inspect default branch directly")
        for token in ["missing-cli-<tool>", "gh-auth-failed", "gh-repo-inaccessible", "git-remote-unreachable"]:
            require(token in out, f"{job}: fast-fail blocker token missing: {token}")
        for token in ["dirty-working-tree", "toolchain-mismatch", "missing-dependencies", "review-model-unreachable"]:
            require(token not in out, f"{job}: issues-only fast-fail list must omit {token}")
    else:
        for token in [".mise.toml", "Node", "npm", "Bun", "Cargo", "Python", "dependencies"]:
            require(token.lower() in out.lower(), f"{job}: pinned toolchain/dependency preflight missing {token}")
        require(re.search(r"(?i)checkout[^\n]{0,80}clean", out) is not None, f"{job}: clean checkout required")
        require(re.search(r"(?i)configured provider reachable \(required\)", out) is not None,
                f"{job}: orchestrator provider reachability must be required")
        require(re.search(r"(?i)antigravity.*gemini-4-neon", out) is not None,
                f"{job}: antigravity Gemini review model must be verified")
        for token in ["missing-cli-<tool>", "gh-auth-failed", "gh-repo-inaccessible", "git-remote-unreachable",
                      "dirty-working-tree", "toolchain-mismatch", "missing-dependencies", "review-model-unreachable"]:
            require(token in out, f"{job}: fast-fail blocker token missing: {token}")
    for n in range(2, 11):
        require(re.search(rf"(?m)^{n}\. ", out) is not None, f"{job}: Ground Rule {n} missing")
    require("antigravity/gemini-4-neon" in out, f"{job}: Gemini 4 Neon model policy missing")

require("${{ github.event." in rendered.get("security-inspector", ""),
        "security-inspector: GitHub Actions event expressions must remain literal in rendered output")

# Optional third registry column must be literal-safe and ignored for issues-only.
with tempfile.TemporaryDirectory() as td:
    registry = Path(td) / "projects.tsv"
    literal = "node & bun | mise/deps\\n$HOME"
    registry.write_text(f"acme\tacme-org/acme\t{literal}\n")
    for job, (mode, _) in jobs.items():
        result = run(job, registry=registry)
        require(result.returncode == 0, f"{job}: 3-column registry failed: {result.stderr.strip()}")
        if mode == "pr-capable":
            require(literal in result.stdout, f"{job}: toolchain column corrupted or absent")
        else:
            require(re.search(r"toolchain:\s*(?:n/a|(?:\n\s+[a-z_]+:\s*n/a)+)", result.stdout) is not None, f"{job}: third column must not change issues-only toolchain")
    for args, label in [(("unknown-job", "acme", example_registry), "unknown job"),
                        (("security-inspector", "unknown-project", example_registry), "unknown project"),
                        (("security-inspector", "acme", Path(td) / "missing.tsv"), "missing registry")]:
        result = run(*args)
        require(result.returncode != 0, f"renderer must reject {label}")

    numeric = Path(td) / "numeric.tsv"
    numeric.write_text("1\torg/one\n01\torg/zero-one\n")
    result = run("security-inspector", "01", numeric)
    require(result.returncode == 0 and "repo: org/zero-one" in result.stdout and "repo: org/one\n" not in result.stdout,
            "numeric project id 01 must select org/zero-one")

    crlf = Path(td) / "crlf.tsv"
    crlf.write_bytes(b"# comment\r\n\r\nacme\tacme-org/acme\r\n")
    result = subprocess.run([str(base / "render.sh"), "security-inspector", "acme", str(crlf)], capture_output=True)
    require(result.returncode == 0 and b"\r" not in result.stdout, "CRLF/comments/blank lines must render cleanly")

    empty_repo = Path(td) / "empty-repo.tsv"
    empty_repo.write_bytes(b"bad\t\n")
    result = run("security-inspector", "bad", empty_repo)
    require(result.returncode != 0, "empty repo column must be rejected")

# Invalid template inputs must fail in an isolated copy of the public templates.
with tempfile.TemporaryDirectory() as td:
    workspace = Path(td) / "scheduled-tasks"
    shutil.copytree(base, workspace, ignore=shutil.ignore_patterns("projects.tsv"))
    job_file = workspace / "jobs" / "security-inspector.md"
    job_text = job_file.read_text()
    job_file.write_text(re.sub(r"(?m)^id:.*$", "id: wrong-id", job_text, count=1))
    result = subprocess.run([str(workspace / "render.sh"), "security-inspector", "acme", str(workspace / "projects.example.tsv")], text=True, capture_output=True)
    require(result.returncode != 0, "renderer must reject mismatched front matter id")

with tempfile.TemporaryDirectory() as td:
    workspace = Path(td) / "scheduled-tasks"
    shutil.copytree(base, workspace, ignore=shutil.ignore_patterns("projects.tsv"))
    preamble = workspace / "preamble.md"
    preamble.write_text(preamble.read_text() + "\n{{UNKNOWN_PLACEHOLDER}}\n")
    result = subprocess.run([str(workspace / "render.sh"), "security-inspector", "acme", str(workspace / "projects.example.tsv")], text=True, capture_output=True)
    require(result.returncode != 0, "renderer must reject unknown placeholder")

# Public repository hygiene across scheduled-task artifacts and this test.
require((base / "projects.example.tsv").read_text().splitlines() == ["acme\tacme-org/acme"], "projects.example.tsv must contain only the generic acme row")
all_files = [base / "preamble.md", base / "render.sh", base / "README.md", base / "projects.example.tsv",
             base / ".gitignore", *sorted((base / "jobs").glob("*.md")), root / "test/scheduled-tasks.sh"]
for path in all_files:
    text = path.read_text(errors="replace")
    require(re.search(r"/(?:home|Users)/[A-Za-z0-9._-]+", text) is None, f"{path.name}: local home path leaked")
for path in all_files:
    require(re.search(r"github\.com/[A-Za-z0-9._-]+/[A-Za-z0-9._-]+", path.read_text(errors="replace"), re.I) is None,
            f"{path.relative_to(root)}: real GitHub repository URL leaked")

readme = (base / "README.md").read_text()
for item in ["preflight:", "blocker tokens", "mode", "optional_tools", "toolchain"]:
    require(item.lower() in readme.lower(), f"README: v6 preflight contract does not document {item}")

if errors:
    print(f"scheduled-tasks: {len(errors)} assertion(s) failed", file=sys.stderr)
    for error in errors[:40]:
        print(f"FAIL: {error}", file=sys.stderr)
    if len(errors) > 40:
        print(f"... {len(errors)-40} more", file=sys.stderr)
    sys.exit(1)
print("scheduled-tasks: all v6 assertions passed")
PY
