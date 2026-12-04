# Every symbol the law allows in Lean text appears below.
let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (n : Nat), keep n = n -- ∀ ∃ → ← ↔ ↦ λ ∧ ∨ ¬ ≠ ≤ ≥ ∈ ∉ ⊆ ⟨ ⟩ · × ∘")
  (import "../small/intent.ncl")
