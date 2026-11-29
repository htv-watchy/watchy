#!/usr/bin/env bash
# Usage: use_core.sh <app dir> <path to core/ from the app dir>
# If the app's pubspec.yaml depends on watchy_core, writes a pubspec_overrides.yaml that points
# it at this checkout's core/ and sets core=true in $GITHUB_OUTPUT; otherwise core=false.
# pubspec_overrides.yaml replaces the pubspec's dependency_overrides, so it keeps those too.
set -euo pipefail
app=$1 core=$2
if ! grep -q '^  watchy_core:' "$app/pubspec.yaml"; then
  echo "::notice::$app doesn't depend on watchy_core yet: nothing to check."
  echo "core=false" >> "${GITHUB_OUTPUT:-/dev/stdout}"
  exit 0
fi
{
  if grep -q '^dependency_overrides:' "$app/pubspec.yaml"; then
    sed -n '/^dependency_overrides:/,/^[^ #]/p' "$app/pubspec.yaml" | sed '1!{/^[^ #]/d}'
  else
    echo "dependency_overrides:"
  fi
  printf '  watchy_core:\n    path: %s\n' "$core"
} > "$app/pubspec_overrides.yaml"
cat "$app/pubspec_overrides.yaml"
echo "core=true" >> "${GITHUB_OUTPUT:-/dev/stdout}"
