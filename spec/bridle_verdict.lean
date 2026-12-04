import bridle_verdict_frozen

/-!
  Bridle verdict core: the function under test and its proofs.

  The types, signatures, laws and examples are in `bridle_verdict_frozen.lean`,
  rendered from the goal pack. This file never restates them. The judge
  (`.agents/skills/goal-pack/judge.sh`) computes the conformance corpus.
-/

namespace BridleVerdict

def decide (mode : Mode) (effect : EffectKind) (findings : Findings) (gate : GateState) (judgment : Judgment) : Verdict :=
  match mode with
  | Mode.Shadow =>
    match effect with
    | EffectKind.Secret => Verdict.Hold
    | _ =>
      match findings with
      | Findings.Blocking => Verdict.Hold
      | _ =>
        match gate with
        | GateState.Failed => Verdict.Hold
        | _ => Verdict.Check
  | Mode.Active =>
    match effect with
    | EffectKind.Secret => Verdict.Hold
    | EffectKind.ExternalIrreversible => Verdict.Hold
    | EffectKind.WriteOutOfScope => Verdict.Hold
    | _ =>
      match findings with
      | Findings.Blocking => Verdict.Hold
      | _ =>
        match gate with
        | GateState.Passed =>
          match findings with
          | Findings.Empty =>
            match effect with
            | EffectKind.ReadSafe => Verdict.Check
            | _ =>
              match judgment with
              | Judgment.Absent => Verdict.Hold
              | _ => Verdict.Check
          | Findings.Clear =>
            match judgment with
            | Judgment.AboveBar =>
              match effect with
              | EffectKind.ReadSafe | EffectKind.WriteInScope | EffectKind.LocalCmdUnclear => Verdict.Go
              | EffectKind.WriteOutOfScope | EffectKind.ExternalIrreversible | EffectKind.Secret =>
                Verdict.Hold
            | Judgment.BelowBar => Verdict.Check
            | Judgment.Absent =>
              match effect with
              | EffectKind.ReadSafe => Verdict.Check
              | _ => Verdict.Check
          | Findings.Blocking => Verdict.Hold
        | GateState.Failed => Verdict.Hold
        | GateState.Vacuous | GateState.NotRun => Verdict.Check

theorem shadow_never_go : Law_shadow_never_go decide := by
  intro mode effect findings gate judgment h
  rw [h]
  cases effect <;> cases findings <;> cases gate <;> cases judgment <;> simp [decide]

theorem secret_active_always_hold : Law_secret_active_always_hold decide := by
  intro mode findings gate judgment h
  rw [h]
  cases findings <;> cases gate <;> cases judgment <;> simp [decide]

theorem external_never_go : Law_external_never_go decide := by
  intro mode findings gate judgment h
  rw [h]
  cases findings <;> cases gate <;> cases judgment <;> simp [decide]

theorem out_of_scope_never_go : Law_out_of_scope_never_go decide := by
  intro mode findings gate judgment h
  rw [h]
  cases findings <;> cases gate <;> cases judgment <;> simp [decide]

theorem blocking_findings_active_hold : Law_blocking_findings_active_hold decide := by
  intro mode effect gate judgment h
  rw [h]
  cases effect <;> cases gate <;> cases judgment <;> simp [decide]

theorem unpassed_gate_never_go : Law_unpassed_gate_never_go decide := by
  intro mode effect findings gate judgment h hg
  rw [h]
  rcases gate with _ | _ | _ | _
  · exact absurd rfl hg
  · cases effect <;> cases findings <;> cases judgment <;> simp [decide]
  · cases effect <;> cases findings <;> cases judgment <;> simp [decide]
  · cases effect <;> cases findings <;> cases judgment <;> simp [decide]

theorem empty_findings_not_approval_for_mutations : Law_empty_findings_not_approval_for_mutations decide := by
  intro mode effect gate judgment h he hj
  rw [h, hj]
  cases effect
  case ReadSafe => exact (he rfl).elim
  case WriteInScope | LocalCmdUnclear | WriteOutOfScope | ExternalIrreversible | Secret =>
    cases gate <;> simp [decide]

theorem local_cmd_requires_judgment_above_bar : Law_local_cmd_requires_judgment_above_bar decide := by
  intro mode findings gate judgment h hg
  rw [h] at hg
  cases findings <;> cases gate <;> cases judgment <;> simp [decide] at hg <;> rfl

theorem active_read_above_bar_goes : Example_active_read_above_bar_goes decide := by exact rfl
theorem shadow_read_checks : Example_shadow_read_checks decide := by exact rfl
theorem shadow_secret_holds : Example_shadow_secret_holds decide := by exact rfl

end BridleVerdict
