# Every symbol the law allows in Lean text appears below, in code. The renderer
# must keep the text as written, and Lean must parse it (the judge check
# compiles this fixture's frozen module).
let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" m%"
∀ (n : Nat), (keep ∘ id) n = keep n ∧ (λ (m : Nat) ↦ m) n = n ∧ (· = n) n
  ∧ (⟨n, n⟩ : Nat × Nat) = ⟨n, n⟩ ∧ (∃ (m : Nat), m ≤ n ∧ n ≥ m)
  ∧ ¬ (n ≠ n) ∧ (n ∈ [n] ∨ n ∉ [n]) ∧ [n] ⊆ [n] ∧ (n = n ↔ True) ∧ (True → True)
  ∧ (do { let m ← some n; some m } : Option Nat) = some n
"%)
  (import "../small/intent.ncl")
