#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
[[ $(git branch --show-current) == main ]] || { echo "Switch to main first." >&2; exit 1; }
[[ -z $(git status --porcelain) ]] || { echo "Commit or stash local changes first." >&2; exit 1; }
git pull --ff-only origin main
make install
