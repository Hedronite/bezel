#!/usr/bin/env bash
# Checked-in R4 attack and shape cases (rules a–g and R4.8 structure).
set -euo pipefail
script_dir=$(CDPATH= cd -- "$(dirname "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../../.." && pwd)
nu=${NU:-nu}
sync=$root/.agents/skills/goal-pack/lean-sync.nu
cases=$script_dir/cases
stmt=$cases/attack-statements.lean

fail() { printf 'run-r4-cases: %s\n' "$*" >&2; exit 1; }

command -v "$nu" >/dev/null || fail "nu not on PATH"
[[ -f "$sync" && -f "$stmt" ]] || fail "missing lean-sync or attack statements"

run_sync() {
  local s=$1 sp=$2 want=$3 label=$4
  local out rc
  set +e
  out=$("$nu" --no-config-file "$sync" "$s" "$sp" 2>&1)
  rc=$?
  set -e
  if [[ "$want" == "0" ]]; then
    [[ "$rc" -eq 0 ]] || { printf '%s\n' "$out" >&2; fail "$label: expected exit 0, got $rc"; }
    echo "$out" | grep -q '"ok":true' || fail "$label: expected ok:true"
    return
  fi
  [[ "$rc" -eq 2 ]] || { printf '%s\n' "$out" >&2; fail "$label: expected exit 2, got $rc"; }
  echo "$out" | grep -q '"ok":false' || fail "$label: expected ok:false"
}

must_refuse=(
  p-extra-hyp.lean p-concl-true.lean p-binder-swap.lean p-import-init.lean
  p-two-namespace.lean p-example.lean p-hash-check.lean p-field-default.lean
  p-arrow-ctor.lean p-abbrev.lean p-ctor-swap.lean p-helper-parens.lean
  p-open-nat.lean p-set-option.lean p-mutual.lean p-infix.lean p-section.lean
)

must_pass_specs=(
  00-clean.lean p-proof-only.lean p-sorry-comment.lean p-axiom-in-string.lean
  p-private-theorem.lean p-comment-in-span.lean
)

for f in "${must_refuse[@]}"; do
  run_sync "$stmt" "$cases/specs/$f" 2 "refuse/$f"
done

for f in "${must_pass_specs[@]}"; do
  run_sync "$stmt" "$cases/specs/$f" 0 "pass/$f"
done

run_sync "$cases/structure-clean/pass/statements.lean" \
  "$cases/structure-clean/pass/spec.lean" 0 "structure-clean/pass"
run_sync "$cases/structure-clean/refuse-field-name/statements.lean" \
  "$cases/structure-clean/refuse-field-name/spec.lean" 2 "structure-clean/refuse-field-name"
run_sync "$cases/structure-clean/refuse-field-type/statements.lean" \
  "$cases/structure-clean/refuse-field-type/spec.lean" 2 "structure-clean/refuse-field-type"

n=$(( ${#must_refuse[@]} + ${#must_pass_specs[@]} + 3 ))
echo "run-r4-cases: ok ($n cases)"