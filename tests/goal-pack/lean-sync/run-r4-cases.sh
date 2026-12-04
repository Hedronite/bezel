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

bridle_stmt=$root/spec/bridle_verdict.statements.lean
r2=$cases/specs/r2
[[ -f "$bridle_stmt" && -d "$r2" ]] || fail "missing bridle statements or r2 specs"

r2_attack_refuse=(
  p-import-next-line.lean p-open-next-line.lean p-extends-next-line.lean
  p-arrow-next-line.lean p-default-next-line.lean p-unterminated-string.lean
  p-unterminated-comment.lean p-helper-symbol-after.lean p-helper-bypass.lean
)
for f in "${r2_attack_refuse[@]}"; do
  run_sync "$stmt" "$r2/$f" 2 "r2/refuse/$f"
done

r2_bridle_refuse=(
  p-law-spacing-bypass.lean p-law-string-bypass.lean
)
for f in "${r2_bridle_refuse[@]}"; do
  run_sync "$bridle_stmt" "$r2/$f" 2 "r2/refuse/$f"
done

loc=$cases/locate-statements.lean
r3=$cases/specs/r3
[[ -f "$loc" && -d "$r3" ]] || fail "missing locate-statements or r3 specs"

r3_refuse=(
  p-quot-deleted-law.lean p-run-cmd.lean p-run-elab.lean p-run-meta.lean
  p-initialize2.lean p-builtin2.lean p-structure-absent.lean p-inductive-absent.lean
  p-kind-swapped.lean
)
for f in "${r3_refuse[@]}"; do
  run_sync "$loc" "$r3/$f" 2 "r3/refuse/$f"
done

n=$(( ${#must_refuse[@]} + ${#must_pass_specs[@]} + 3 + ${#r2_attack_refuse[@]} + ${#r2_bridle_refuse[@]} + ${#r3_refuse[@]} ))
echo "run-r4-cases: ok ($n cases)"