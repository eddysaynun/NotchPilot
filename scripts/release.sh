#!/bin/bash
# Prepare a GitHub draft without assets. Publishing is a separate explicit action.
set -euo pipefail
cd "$(dirname "$0")/.."
repo=eddysaynun/NotchPilot
version=$(plutil -extract CFBundleShortVersionString raw Info.plist)
tag="v$version"
commit=$(git rev-parse HEAD)
notes="docs/releases/$version.md"
[[ -s "$notes" ]] || { echo "Missing $notes" >&2; exit 1; }
[[ "$(git branch --show-current)" == main && -z "$(git status --porcelain)" ]] || { echo "Use a clean main branch." >&2; exit 1; }
[[ "$(gh api "repos/$repo/commits/main" --jq .sha)" == "$commit" ]] || { echo "Push main before releasing." >&2; exit 1; }
[[ -z "$(git ls-remote --tags origin "refs/tags/$tag")" ]] || { echo "Release tag already exists." >&2; exit 1; }
gh release create "$tag" --repo "$repo" --draft --target "$commit" \
   --title "NotchPilot $version" --notes-file "$notes"
