#!/bin/bash
# Local launchers only dispatch the cloud workflow. No build or signing runs here.
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:-verify}"
case "$mode" in
    verify|draft|publish) ;;
    *) echo "Usage: $0 [verify|draft|publish]" >&2; exit 2 ;;
esac
repo=eddysaynun/NotchPilot
[[ "$(git branch --show-current)" == main && -z "$(git status --porcelain)" ]] || {
    echo "Use a clean main checkout." >&2; exit 1;
}
sha=$(git rev-parse HEAD)
[[ "$(gh api "repos/$repo/commits/main" --jq .sha)" == "$sha" ]] || {
    echo "Sync main before dispatching." >&2; exit 1;
}
gh workflow run release.yml --repo "$repo" --ref main -f "mode=$mode" -f "expected_sha=$sha"
