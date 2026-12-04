inductive EffectKind where
  | ReadSafe
  | WriteInScope
  | LocalCmdUnclear
  | WriteOutOfScope
  | ExternalIrreversible
  | Secret

inductive Findings where
  | Empty
  | Clear
  | Blocking

inductive GateState where
  | Passed
  | Failed
  | Vacuous
  | NotRun

inductive Judgment where
  | Absent
  | BelowBar
  | AboveBar

inductive Mode where
  | Shadow
  | Active

inductive Verdict where
  | Go
  | Check
  | Hold

theorem shadow_never_go (mode : Mode) (effect : EffectKind) (findings : Findings) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Shadow) :
    decide mode effect findings gate judgment ≠ Verdict.Go

theorem secret_active_always_hold (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode EffectKind.Secret findings gate judgment = Verdict.Hold

theorem external_never_go (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode EffectKind.ExternalIrreversible findings gate judgment ≠ Verdict.Go

theorem out_of_scope_never_go (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode EffectKind.WriteOutOfScope findings gate judgment ≠ Verdict.Go

theorem blocking_findings_active_hold (mode : Mode) (effect : EffectKind) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode effect Findings.Blocking gate judgment = Verdict.Hold

theorem unpassed_gate_never_go (mode : Mode) (effect : EffectKind) (findings : Findings) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Active) (hg : gate ≠ GateState.Passed) :
    decide mode effect findings gate judgment ≠ Verdict.Go

theorem empty_findings_not_approval_for_mutations (mode : Mode) (effect : EffectKind) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Active) (he : effect ≠ EffectKind.ReadSafe)
    (hj : judgment = Judgment.Absent) :
    decide mode effect Findings.Empty gate judgment ≠ Verdict.Go

theorem local_cmd_requires_judgment_above_bar (mode : Mode) (findings : Findings) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Active)
    (hg : decide mode EffectKind.LocalCmdUnclear findings gate judgment = Verdict.Go) :
    judgment = Judgment.AboveBar
