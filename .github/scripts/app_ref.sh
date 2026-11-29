#!/usr/bin/env bash
# Usage: app_ref.sh <owner/repo> [branch]
# Writes ref=<branch> to $GITHUB_OUTPUT if the app repo has a branch of that name (a core PR and
# its app change, tested together), otherwise ref=main.
set -euo pipefail
repo=$1 branch=${2:-}
ref=main
if [ -n "$branch" ] && git ls-remote --exit-code --heads "https://github.com/$repo.git" "$branch" >/dev/null 2>&1; then
  ref=$branch
fi
echo "Building $repo at $ref" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
echo "ref=$ref" >> "${GITHUB_OUTPUT:-/dev/stdout}"
