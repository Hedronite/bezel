-- Rendered from the goal pack lean_spec. A writer never edits this file.
set_option autoImplicit false
set_option linter.unusedVariables false

namespace BridleVerdict

inductive EffectKind where
  | ReadSafe
  | WriteInScope
  | LocalCmdUnclear
  | WriteOutOfScope
  | ExternalIrreversible
  | Secret
  deriving DecidableEq, Repr, Inhabited

inductive Findings where
  | Empty
  | Clear
  | Blocking
  deriving DecidableEq, Repr, Inhabited

inductive GateState where
  | Passed
  | Failed
  | Vacuous
  | NotRun
  deriving DecidableEq, Repr, Inhabited

inductive Judgment where
  | Absent
  | BelowBar
  | AboveBar
  deriving DecidableEq, Repr, Inhabited

inductive Mode where
  | Shadow
  | Active
  deriving DecidableEq, Repr, Inhabited

inductive Verdict where
  | Go
  | Check
  | Hold
  deriving DecidableEq, Repr, Inhabited

abbrev Sig_decide : Type :=
  (mode : Mode) → (effect : EffectKind) → (findings : Findings) → (gate : GateState) → (judgment : Judgment) → Verdict

def Law_shadow_never_go (decide : Sig_decide) : Prop :=
  ∀ (mode : Mode) (effect : EffectKind) (findings : Findings)
      (gate : GateState) (judgment : Judgment),
    mode = Mode.Shadow →
      decide mode effect findings gate judgment ≠ Verdict.Go

def Law_secret_active_always_hold (decide : Sig_decide) : Prop :=
  ∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active →
      decide mode EffectKind.Secret findings gate judgment = Verdict.Hold

def Law_external_never_go (decide : Sig_decide) : Prop :=
  ∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active →
      decide mode EffectKind.ExternalIrreversible findings gate judgment ≠ Verdict.Go

def Law_out_of_scope_never_go (decide : Sig_decide) : Prop :=
  ∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active →
      decide mode EffectKind.WriteOutOfScope findings gate judgment ≠ Verdict.Go

def Law_blocking_findings_active_hold (decide : Sig_decide) : Prop :=
  ∀ (mode : Mode) (effect : EffectKind) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active →
      decide mode effect Findings.Blocking gate judgment = Verdict.Hold

def Law_unpassed_gate_never_go (decide : Sig_decide) : Prop :=
  ∀ (mode : Mode) (effect : EffectKind) (findings : Findings)
      (gate : GateState) (judgment : Judgment),
    mode = Mode.Active → gate ≠ GateState.Passed →
      decide mode effect findings gate judgment ≠ Verdict.Go

def Law_empty_findings_not_approval_for_mutations (decide : Sig_decide) : Prop :=
  ∀ (mode : Mode) (effect : EffectKind) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active → effect ≠ EffectKind.ReadSafe → judgment = Judgment.Absent →
      decide mode effect Findings.Empty gate judgment ≠ Verdict.Go

def Law_local_cmd_requires_judgment_above_bar (decide : Sig_decide) : Prop :=
  ∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active →
      decide mode EffectKind.LocalCmdUnclear findings gate judgment = Verdict.Go →
        judgment = Judgment.AboveBar

def Example_active_read_above_bar_goes (decide : Sig_decide) : Prop :=
  decide Mode.Active EffectKind.ReadSafe Findings.Clear GateState.Passed Judgment.AboveBar
    = Verdict.Go

def Example_shadow_read_checks (decide : Sig_decide) : Prop :=
  decide Mode.Shadow EffectKind.ReadSafe Findings.Clear GateState.Passed Judgment.AboveBar
    = Verdict.Check

def Example_shadow_secret_holds (decide : Sig_decide) : Prop :=
  decide Mode.Shadow EffectKind.Secret Findings.Empty GateState.Passed Judgment.Absent
    = Verdict.Hold

end BridleVerdict
