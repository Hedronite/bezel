-- Rendered from the goal pack lean_spec. A writer never edits this file.
set_option autoImplicit false
set_option linter.unusedVariables false

namespace DemoSmall

inductive Tag where
  | A
  deriving DecidableEq, Repr, Inhabited

abbrev Sig_keep : Type :=
  (n : Nat) → Nat

def Law_keep_is_identity (keep : Sig_keep) : Prop :=
  ∀ (n : Nat), (keep ∘ id) n = keep n ∧ (λ (m : Nat) ↦ m) n = n ∧ (· = n) n
    ∧ (⟨n, n⟩ : Nat × Nat) = ⟨n, n⟩ ∧ (∃ (m : Nat), m ≤ n ∧ n ≥ m)
    ∧ ¬ (n ≠ n) ∧ (n ∈ [n] ∨ n ∉ [n]) ∧ [n] ⊆ [n] ∧ (n = n ↔ True) ∧ (True → True)
    ∧ (do { let m ← some n; some m } : Option Nat) = some n

def Example_keep_zero (keep : Sig_keep) : Prop :=
  keep 0 = 0

end DemoSmall
