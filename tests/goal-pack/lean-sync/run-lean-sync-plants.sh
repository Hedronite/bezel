#!/usr/bin/env bash
# Run lean-sync clean pair (exit 0) and adversarial plants (exit 2).
set -euo pipefail
script_dir=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../.." && pwd)
nu=${NU:-nu}
sync=$root/.agents/skills/goal-pack/lean-sync.nu
stmt_clean=$root/spec/bridle_verdict.statements.lean
spec_clean=$root/spec/bridle_verdict.lean
plants_dir=$script_dir/plants
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

fail() { printf 'run-lean-sync-plants: %s\n' "$*" >&2; exit 1; }

command -v "$nu" >/dev/null || fail "nu not on PATH"
[[ -f "$sync" ]] || fail "missing $sync"
[[ -f "$stmt_clean" ]] || fail "missing $stmt_clean"
[[ -f "$spec_clean" ]] || fail "missing $spec_clean"

run_sync() {
  local s=$1 sp=$2 want=$3 label=$4
  local out rc
  set +e
  out=$("$nu" "$sync" "$s" "$sp" 2>&1)
  rc=$?
  set -e
  if [[ "$want" == "0" ]]; then
    if [[ "$rc" -ne 0 ]]; then
      printf '%s\n' "$out" >&2
      fail "$label: expected exit 0, got $rc"
    fi
    echo "$out" | grep -q '"ok":true' || fail "$label: expected ok:true"
    return
  fi
  if [[ "$rc" -ne 2 ]]; then
    printf '%s\n' "$out" >&2
    fail "$label: expected exit 2, got $rc"
  fi
  echo "$out" | grep -q '"ok":false' || fail "$label: expected ok:false"
}

copy_clean() {
  # Nix/skills-cli copies preserve store read-only bits; remove before refresh.
  rm -f "$work/statements.lean" "$work/spec.lean"
  cp "$stmt_clean" "$work/statements.lean"
  cp "$spec_clean" "$work/spec.lean"
  chmod u+w "$work/statements.lean" "$work/spec.lean"
}

# --- clean pair ---
copy_clean
run_sync "$work/statements.lean" "$work/spec.lean" 0 "clean/bridle"

apply_plant() {
  local id=$1
  local kind=$2 # spec | both
  copy_clean
  local p="$plants_dir/${id}.plant"
  [[ -f "$p" ]] || fail "missing plant $p"
  # shellcheck disable=SC1090
  source "$p"
}

for id in a b c d e f g h i j k l m n o; do
  apply_plant "$id" spec
  run_sync "$work/statements.lean" "$work/spec.lean" 2 "plant/$id"
done

echo "run-lean-sync-plants: ok ($((1 + 15)) cases)"