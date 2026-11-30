#!/usr/bin/env bash
# Undo scripts/break: revert that commit in Git. Argo CD rolls the app back.
set -euo pipefail
cd "$(dirname "$0")/.."
git checkout -q main && git pull -q --rebase
c="$(git log --grep='(scripts/break)' -n 1 --format=%H)"
[ -n "$c" ] || { echo "No break commit found."; exit 1; }
git revert --no-edit "$c" >/dev/null
git push -q
echo "Reverted $(git rev-parse --short "$c"). Argo CD restores the app within a minute."
