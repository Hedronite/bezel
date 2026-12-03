#!/usr/bin/env bash
# Type-check the Lean bridle verdict spec and verify the committed corpus matches --run output byte-for-byte.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LEAN="${LEAN:-lean}"
SPEC="${ROOT}/spec/bridle_verdict.lean"
CORPUS="${ROOT}/conformance/bridle_verdict.json"

if [[ ! -f "$SPEC" ]]; then
  printf 'lean-corpus-check: missing %s\n' "$SPEC" >&2
  exit 1
fi
if [[ ! -f "$CORPUS" ]]; then
  printf 'lean-corpus-check: missing %s\n' "$CORPUS" >&2
  exit 1
fi

if grep -Eq '(^|[[:space:]])(sorry|admit)\b|^\s*axiom\b|native_decide' "$SPEC"; then
  printf 'lean-corpus-check: forbidden proof placeholder in %s\n' "$SPEC" >&2
  exit 1
fi

"$LEAN" "$SPEC"

tmp="$(mktemp)"
trap 'rm -f "$tmp"' EXIT
"$LEAN" --run "$SPEC" >"$tmp"

if ! cmp -s "$CORPUS" "$tmp"; then
  printf 'lean-corpus-check: corpus drift (committed %s vs regenerated)\n' "$CORPUS" >&2
  diff -u "$CORPUS" "$tmp" >&2 || true
  exit 1
fi

printf 'lean-corpus-check: ok (%s cases)\n' "$(python3 -c "import json; print(len(json.load(open('$CORPUS'))['cases']))")"