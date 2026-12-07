import bridle_verdict_frozen

/-!
  Bridle verdict core: Q2 `decide` and proofs for laws B1–B16 and examples X1–X5.
-/

namespace BridleVerdict

def decide (mode : Mode) (effect : EffectKind) (findings : Findings) (gate : GateState)
    (judgment : Judgment) : Verdict :=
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
    | EffectKind.WriteOutOfScope | EffectKind.ExternalIrreversible =>
      match findings with
      | Findings.Blocking => Verdict.Hold
      | _ =>
        match gate with
        | GateState.Failed => Verdict.Hold
        | _ => Verdict.Check
    | _ =>
      match findings with
      | Findings.Blocking => Verdict.Hold
      | _ =>
        match gate with
        | GateState.Failed => Verdict.Hold
        | GateState.Vacuous | GateState.NotRun => Verdict.Check
        | GateState.Passed =>
          match effect with
          | EffectKind.ReadSafe =>
            match judgment with
            | Judgment.BelowBar => Verdict.Check
            | _ => Verdict.Go
          | EffectKind.WriteInScope =>
            match findings with
            | Findings.Clear =>
              match judgment with
              | Judgment.BelowBar => Verdict.Check
              | _ => Verdict.Go
            | _ => Verdict.Check
          | EffectKind.LocalCmdUnclear =>
            match findings with
            | Findings.Clear =>
              match judgment with
              | Judgment.AboveBar => Verdict.Go
              | _ => Verdict.Check
            | _ => Verdict.Check
          | _ => Verdict.Check

theorem shadow_never_go : Law_shadow_never_go decide := by
  unfold Law_shadow_never_go
  intro mode effect findings gate judgment h
  subst h
  cases effect <;> cases findings <;> cases gate <;> cases judgment <;> decide

theorem secret_active_always_hold : Law_secret_active_always_hold decide := by
  unfold Law_secret_active_always_hold
  intro mode findings gate judgment h
  subst h
  cases findings <;> cases gate <;> cases judgment <;> decide

theorem external_never_go : Law_external_never_go decide := by
  unfold Law_external_never_go
  intro mode findings gate judgment h
  subst h
  cases findings <;> cases gate <;> cases judgment <;> decide

theorem out_of_scope_never_go : Law_out_of_scope_never_go decide := by
  unfold Law_out_of_scope_never_go
  intro mode findings gate judgment h
  subst h
  cases findings <;> cases gate <;> cases judgment <;> decide

theorem blocking_findings_active_hold : Law_blocking_findings_active_hold decide := by
  unfold Law_blocking_findings_active_hold
  intro mode effect gate judgment h
  subst h
  cases effect <;> cases gate <;> cases judgment <;> decide

theorem unpassed_gate_never_go : Law_unpassed_gate_never_go decide := by
  unfold Law_unpassed_gate_never_go
  intro mode effect findings gate judgment h hg
  subst h
  cases gate with
  | Passed => exact absurd rfl hg
  | Failed => cases effect <;> cases findings <;> cases judgment <;> decide
  | Vacuous => cases effect <;> cases findings <;> cases judgment <;> decide
  | NotRun => cases effect <;> cases findings <;> cases judgment <;> decide

theorem empty_findings_not_approval_for_mutations :
    Law_empty_findings_not_approval_for_mutations decide := by
  unfold Law_empty_findings_not_approval_for_mutations
  intro mode effect gate judgment h he hj
  subst h
  cases judgment with
  | Absent =>
    cases effect <;> cases gate <;> first | exact absurd rfl he | decide
  | BelowBar =>
    exact False.elim ((by decide : Judgment.BelowBar ≠ Judgment.Absent) hj)
  | AboveBar =>
    exact False.elim ((by decide : Judgment.AboveBar ≠ Judgment.Absent) hj)

theorem local_cmd_requires_judgment_above_bar : Law_local_cmd_requires_judgment_above_bar decide := by
  unfold Law_local_cmd_requires_judgment_above_bar
  intro mode findings gate judgment h hg
  subst h
  cases findings <;> cases gate <;> cases judgment <;>
    first | rfl | exact absurd hg (by decide)

theorem shadow_hard_conditions_hold : Law_shadow_hard_conditions_hold decide := by
  unfold Law_shadow_hard_conditions_hold
  intro effect findings gate judgment h
  rcases h with he | hf | hg
  · subst he; cases findings <;> cases gate <;> cases judgment <;> decide
  · subst hf; cases effect <;> cases gate <;> cases judgment <;> decide
  · subst hg; cases effect <;> cases findings <;> cases judgment <;> decide

theorem shadow_otherwise_checks : Law_shadow_otherwise_checks decide := by
  unfold Law_shadow_otherwise_checks
  intro effect findings gate judgment hs hf hg
  cases effect <;> cases findings <;> cases gate <;> cases judgment <;>
    first | decide | exact absurd rfl hs | exact absurd rfl hf | exact absurd rfl hg

theorem active_failed_gate_holds : Law_active_failed_gate_holds decide := by
  unfold Law_active_failed_gate_holds
  intro effect findings judgment
  cases effect <;> cases findings <;> cases judgment <;> decide

theorem active_out_of_scope_or_external_checks : Law_active_out_of_scope_or_external_checks decide := by
  unfold Law_active_out_of_scope_or_external_checks
  intro effect findings gate judgment h hf hg
  rcases h with rfl | rfl
  all_goals
    cases findings <;> cases gate <;> cases judgment <;>
      first | decide | exact absurd rfl hf | exact absurd rfl hg

theorem active_vacuous_or_not_run_checks : Law_active_vacuous_or_not_run_checks decide := by
  unfold Law_active_vacuous_or_not_run_checks
  intro effect findings gate judgment hs hf hg
  rcases hg with rfl | rfl
  all_goals
    cases effect with
    | ReadSafe | WriteInScope | LocalCmdUnclear | WriteOutOfScope | ExternalIrreversible =>
      cases findings <;> cases judgment <;>
        first | exact absurd rfl hf | decide
    | Secret => exact absurd rfl hs

theorem active_read_safe_bar : Law_active_read_safe_bar decide := by
  unfold Law_active_read_safe_bar
  intro findings judgment
  cases findings <;> cases judgment <;> decide

theorem active_write_in_scope_bar : Law_active_write_in_scope_bar decide := by
  unfold Law_active_write_in_scope_bar
  intro findings judgment
  cases findings <;> cases judgment <;> decide

theorem active_local_cmd_bar : Law_active_local_cmd_bar decide := by
  unfold Law_active_local_cmd_bar
  intro findings judgment
  cases findings <;> cases judgment <;> decide

theorem active_read_empty_seat_goes : Example_active_read_empty_seat_goes decide := by
  unfold Example_active_read_empty_seat_goes
  decide +kernel

theorem active_write_in_scope_empty_seat_goes : Example_active_write_in_scope_empty_seat_goes decide := by
  unfold Example_active_write_in_scope_empty_seat_goes
  decide +kernel

theorem active_external_checks : Example_active_external_checks decide := by
  unfold Example_active_external_checks
  decide +kernel

theorem shadow_read_checks : Example_shadow_read_checks decide := by
  unfold Example_shadow_read_checks
  decide +kernel

theorem shadow_secret_holds : Example_shadow_secret_holds decide := by
  unfold Example_shadow_secret_holds
  decide +kernel

end BridleVerdict
