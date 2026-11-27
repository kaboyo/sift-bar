#!/bin/bash
set -euo pipefail

# Outputs a weekly Markdown metrics scorecard for SiftBar using the GitHub CLI (`gh`).
# Usage: bash scripts/monitor_metrics.sh [owner/repo]

REPO="${1:-}"
if [[ -z "$REPO" ]]; then
    ORIGIN_URL="$(git remote get-url origin 2>/dev/null || true)"
    if [[ "$ORIGIN_URL" =~ github\.com[:/]([^/]+/[^/.]+)(\.git)?$ ]]; then
        REPO="${BASH_REMATCH[1]}"
    else
        REPO="kaboyo/sieve-bar"
    fi
fi

if ! command -v gh >/dev/null 2>&1; then
    echo "Error: GitHub CLI (gh) is required." >&2
    exit 1
fi

if [[ -z "${GH_TOKEN:-}" ]] && ! gh auth status >/dev/null 2>&1; then
    echo "Error: gh is not authenticated. Run: gh auth login or set GH_TOKEN" >&2
    exit 1
fi

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

gh api "repos/${REPO}" > "${TMP_DIR}/repo.json" 2>/dev/null || echo "{}" > "${TMP_DIR}/repo.json"
gh api "repos/${REPO}/traffic/views" > "${TMP_DIR}/views.json" 2>/dev/null || echo "{}" > "${TMP_DIR}/views.json"
gh api "repos/${REPO}/traffic/clones" > "${TMP_DIR}/clones.json" 2>/dev/null || echo "{}" > "${TMP_DIR}/clones.json"
gh api "repos/${REPO}/traffic/popular/referrers" > "${TMP_DIR}/referrers.json" 2>/dev/null || echo "[]" > "${TMP_DIR}/referrers.json"
gh api "repos/${REPO}/releases" > "${TMP_DIR}/releases.json" 2>/dev/null || echo "[]" > "${TMP_DIR}/releases.json"
gh api "repos/${REPO}/actions/runs?per_page=5" > "${TMP_DIR}/runs.json" 2>/dev/null || echo "{}" > "${TMP_DIR}/runs.json"

python3 - "${REPO}" "${TMP_DIR}" <<'PY'
import datetime
import json
import os
import sys

repo_name, tmp_dir = sys.argv[1], sys.argv[2]

def load(name, default):
    path = os.path.join(tmp_dir, name)
    try:
        with open(path, "r", encoding="utf-8") as f:
            return json.load(f)
    except Exception:
        return default

repo = load("repo.json", {})
views = load("views.json", {})
clones = load("clones.json", {})
referrers = load("referrers.json", [])
releases = load("releases.json", [])
runs = load("runs.json", {}).get("workflow_runs", [])

now = datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%d %H:%M UTC")
print(f"# SiftBar Metrics Snapshot (`{repo_name}`)")
print(f"_Generated: {now}_\n")

print("## Repository")
print(f"- **Visibility**: {repo.get('visibility', 'unknown').upper()}")
print(f"- **Stars**: {repo.get('stargazers_count', 0)} | **Forks**: {repo.get('forks_count', 0)} | **Open Issues**: {repo.get('open_issues_count', 0)}")
print(f"- **Default Branch**: `{repo.get('default_branch', 'main')}`\n")

print("## 14-Day GitHub Traffic")
if "count" in views:
    print(f"- **Views**: {views.get('count', 0)} total / {views.get('uniques', 0)} unique")
else:
    print("- **Views**: _(set `METRICS_TOKEN` secret with `repo` scope for traffic stats)_")
if "count" in clones:
    print(f"- **Clones**: {clones.get('count', 0)} total / {clones.get('uniques', 0)} unique")
else:
    print("- **Clones**: _(set `METRICS_TOKEN` secret with `repo` scope for traffic stats)_")
if isinstance(referrers, list) and referrers:
    print("- **Top Referrers**:")
    for ref in referrers[:5]:
        print(f"  - `{ref.get('referrer', '?')}`: {ref.get('count', 0)} views ({ref.get('uniques', 0)} unique)")
else:
    print("- **Top Referrers**: _(none recorded yet)_")
print()

print("## Releases & DMG Downloads")
if isinstance(releases, list) and releases:
    for rel in releases[:5]:
        tag = rel.get("tag_name", "untagged")
        assets = rel.get("assets", [])
        if assets:
            for asset in assets:
                print(f"- `{tag}` / `{asset.get('name', 'asset')}`: **{asset.get('download_count', 0)}** downloads")
        else:
            print(f"- `{tag}`: _(no attached assets)_")
else:
    print("- _(no published releases yet)_")
print()

print("## Latest CI / Release Runs")
if isinstance(runs, list) and runs:
    for run in runs[:5]:
        status = run.get("conclusion") or run.get("status") or "unknown"
        name = run.get("name", "workflow")
        branch = run.get("head_branch", "?")
        print(f"- `{name}` (`{branch}`): **{status}**")
else:
    print("- _(no workflow runs found)_")
PY
