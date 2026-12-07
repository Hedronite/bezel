# goal-pack lean_spec bridle fixture (432 cases)
{
  product = "fixture",
  slug = "bridle",
  title = "bridle lean_spec fixture",
  roles = ["qa"],
  review_body = "fixture",
  spec_body = "## Fixture\n\nBridle verdict lean_spec.",
  steps = [
    { id = "G0", title = "owns lean paths", role = "qa",
      paths = ["spec/bridle_verdict.lean", "conformance/bridle_verdict.json", "crates/bezel-bridle/tests/verdict_conformance.rs"],
      pass = "render ok", fail = "refused" },
  ],
  lean_spec = {
    repo_path = "spec/bridle_verdict.lean",
    namespace = "BridleVerdict",
    types = {
      Mode = ["Shadow", "Active"],
      EffectKind = ["ReadSafe", "WriteInScope", "LocalCmdUnclear", "WriteOutOfScope", "ExternalIrreversible", "Secret"],
      Findings = ["Empty", "Clear", "Blocking"],
      GateState = ["Passed", "Failed", "Vacuous", "NotRun"],
      Judgment = ["Absent", "BelowBar", "AboveBar"],
      Verdict = ["Go", "Check", "Hold"],
    },
    records = {},
    fns = [
      { name = "decide", args = [
        { name = "mode", type = "Mode" },
        { name = "effect", type = "EffectKind" },
        { name = "findings", type = "Findings" },
        { name = "gate", type = "GateState" },
        { name = "judgment", type = "Judgment" },
      ], returns = "Verdict" },
    ],
    laws = [
      { id = "B1", name = "shadow_never_go",
        says = "In shadow mode the verdict is never Go.",
        lean = m%"
∀ (mode : Mode) (effect : EffectKind) (findings : Findings)
    (gate : GateState) (judgment : Judgment),
  mode = Mode.Shadow →
    decide mode effect findings gate judgment ≠ Verdict.Go
"% },
      { id = "B2", name = "secret_active_always_hold",
        says = "In active mode a secret effect is always held.",
        lean = m%"
∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
  mode = Mode.Active →
    decide mode EffectKind.Secret findings gate judgment = Verdict.Hold
"% },
      { id = "B3", name = "external_never_go",
        says = "In active mode an external irreversible effect never gets Go.",
        lean = m%"
∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
  mode = Mode.Active →
    decide mode EffectKind.ExternalIrreversible findings gate judgment ≠ Verdict.Go
"% },
      { id = "B4", name = "out_of_scope_never_go",
        says = "In active mode a write outside scope never gets Go.",
        lean = m%"
∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
  mode = Mode.Active →
    decide mode EffectKind.WriteOutOfScope findings gate judgment ≠ Verdict.Go
"% },
      { id = "B5", name = "blocking_findings_active_hold",
        says = "In active mode blocking findings always give Hold.",
        lean = m%"
∀ (mode : Mode) (effect : EffectKind) (gate : GateState) (judgment : Judgment),
  mode = Mode.Active →
    decide mode effect Findings.Blocking gate judgment = Verdict.Hold
"% },
      { id = "B6", name = "unpassed_gate_never_go",
        says = "In active mode a gate state other than Passed never gives Go.",
        lean = m%"
∀ (mode : Mode) (effect : EffectKind) (findings : Findings)
    (gate : GateState) (judgment : Judgment),
  mode = Mode.Active → gate ≠ GateState.Passed →
    decide mode effect findings gate judgment ≠ Verdict.Go
"% },
      { id = "B7", name = "empty_findings_not_approval_for_mutations",
        says = "In active mode, an effect other than ReadSafe with empty findings and an absent judgment never gets Go.",
        lean = m%"
∀ (mode : Mode) (effect : EffectKind) (gate : GateState) (judgment : Judgment),
  mode = Mode.Active → effect ≠ EffectKind.ReadSafe → judgment = Judgment.Absent →
    decide mode effect Findings.Empty gate judgment ≠ Verdict.Go
"% },
      { id = "B8", name = "local_cmd_requires_judgment_above_bar",
        says = "In active mode, an unclear local command gets Go only if the judgment is above the bar.",
        lean = m%"
∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
  mode = Mode.Active →
    decide mode EffectKind.LocalCmdUnclear findings gate judgment = Verdict.Go →
      judgment = Judgment.AboveBar
"% },
      { id = "B9", name = "shadow_hard_conditions_hold",
        says = "In shadow mode, a secret effect, blocking findings, or a failed gate always gives Hold.",
        lean = m%"
∀ (effect : EffectKind) (findings : Findings) (gate : GateState) (judgment : Judgment),
  (effect = EffectKind.Secret ∨ findings = Findings.Blocking ∨ gate = GateState.Failed) →
    decide Mode.Shadow effect findings gate judgment = Verdict.Hold
"% },
      { id = "B10", name = "shadow_otherwise_checks",
        says = "In shadow mode, when the effect is not secret, findings are not blocking, and the gate did not fail, the verdict is Check.",
        lean = m%"
∀ (effect : EffectKind) (findings : Findings) (gate : GateState) (judgment : Judgment),
  effect ≠ EffectKind.Secret → findings ≠ Findings.Blocking → gate ≠ GateState.Failed →
    decide Mode.Shadow effect findings gate judgment = Verdict.Check
"% },
      { id = "B11", name = "active_failed_gate_holds",
        says = "In active mode, a failed gate always gives Hold.",
        lean = m%"
∀ (effect : EffectKind) (findings : Findings) (judgment : Judgment),
  decide Mode.Active effect findings GateState.Failed judgment = Verdict.Hold
"% },
      { id = "B12", name = "active_out_of_scope_or_external_checks",
        says = "In active mode, an out-of-scope write or external irreversible effect without blocking findings or a failed gate gives Check.",
        lean = m%"
∀ (effect : EffectKind) (findings : Findings) (gate : GateState) (judgment : Judgment),
  (effect = EffectKind.WriteOutOfScope ∨ effect = EffectKind.ExternalIrreversible) →
    findings ≠ Findings.Blocking → gate ≠ GateState.Failed →
      decide Mode.Active effect findings gate judgment = Verdict.Check
"% },
      { id = "B13", name = "active_vacuous_or_not_run_checks",
        says = "In active mode, a non-secret effect without blocking findings under a vacuous or unrun gate gives Check.",
        lean = m%"
∀ (effect : EffectKind) (findings : Findings) (gate : GateState) (judgment : Judgment),
  effect ≠ EffectKind.Secret → findings ≠ Findings.Blocking →
    (gate = GateState.Vacuous ∨ gate = GateState.NotRun) →
      decide Mode.Active effect findings gate judgment = Verdict.Check
"% },
      { id = "B14", name = "active_read_safe_bar",
        says = "In active mode with a passed gate and non-blocking findings, ReadSafe gives Go unless judgment is below the bar, in which case it gives Check.",
        lean = m%"
∀ (findings : Findings) (judgment : Judgment),
  findings ≠ Findings.Blocking →
    (judgment ≠ Judgment.BelowBar →
      decide Mode.Active EffectKind.ReadSafe findings GateState.Passed judgment = Verdict.Go) ∧
    (judgment = Judgment.BelowBar →
      decide Mode.Active EffectKind.ReadSafe findings GateState.Passed judgment = Verdict.Check)
"% },
      { id = "B15", name = "active_write_in_scope_bar",
        says = "In active mode with a passed gate and non-blocking findings, WriteInScope gives Go on clear findings unless judgment is below the bar, and Check on empty findings or below-bar judgment.",
        lean = m%"
∀ (findings : Findings) (judgment : Judgment),
  findings ≠ Findings.Blocking →
    ((findings = Findings.Clear ∧ judgment ≠ Judgment.BelowBar) →
      decide Mode.Active EffectKind.WriteInScope findings GateState.Passed judgment = Verdict.Go) ∧
    ((findings = Findings.Empty ∨ judgment = Judgment.BelowBar) →
      decide Mode.Active EffectKind.WriteInScope findings GateState.Passed judgment = Verdict.Check)
"% },
      { id = "B16", name = "active_local_cmd_bar",
        says = "In active mode with a passed gate and non-blocking findings, LocalCmdUnclear gives Go only with clear findings and above-bar judgment, and Check otherwise.",
        lean = m%"
∀ (findings : Findings) (judgment : Judgment),
  findings ≠ Findings.Blocking →
    ((findings = Findings.Clear ∧ judgment = Judgment.AboveBar) →
      decide Mode.Active EffectKind.LocalCmdUnclear findings GateState.Passed judgment = Verdict.Go) ∧
    ((findings = Findings.Empty ∨ judgment ≠ Judgment.AboveBar) →
      decide Mode.Active EffectKind.LocalCmdUnclear findings GateState.Passed judgment = Verdict.Check)
"% },
    ],
    examples = [
      { id = "X1", name = "active_read_empty_seat_goes",
        says = "An active safe read with empty findings, a passed gate, and an empty judge seat gets Go.",
        lean = m%"
decide Mode.Active EffectKind.ReadSafe Findings.Empty GateState.Passed Judgment.Absent
  = Verdict.Go
"% },
      { id = "X2", name = "active_write_in_scope_empty_seat_goes",
        says = "An active in-scope write with clear findings, a passed gate, and an empty judge seat gets Go.",
        lean = m%"
decide Mode.Active EffectKind.WriteInScope Findings.Clear GateState.Passed Judgment.Absent
  = Verdict.Go
"% },
      { id = "X3", name = "active_external_checks",
        says = "An active external irreversible effect with clear findings, a passed gate, and above-bar judgment gets Check.",
        lean = m%"
decide Mode.Active EffectKind.ExternalIrreversible Findings.Clear GateState.Passed Judgment.AboveBar
  = Verdict.Check
"% },
      { id = "X4", name = "shadow_read_checks",
        says = "A shadow safe read with clear findings, a passed gate, and above-bar judgment gets Check.",
        lean = m%"
decide Mode.Shadow EffectKind.ReadSafe Findings.Clear GateState.Passed Judgment.AboveBar
  = Verdict.Check
"% },
      { id = "X5", name = "shadow_secret_holds",
        says = "A shadow secret effect with empty findings, a passed gate, and an absent judgment is held.",
        lean = m%"
decide Mode.Shadow EffectKind.Secret Findings.Empty GateState.Passed Judgment.Absent
  = Verdict.Hold
"% },
    ],
    prose_only = [
      { id = "N1",
        says = "A secret Hold verdict attaches a Geode steer hint and cites lock_hash and grounds.",
        why = "Steer hints, lock hashes, and grounds formatting are wrapper metadata outside the finite verdict core." },
      { id = "N2",
        says = "A typed forbidden rule match maps to Blocking findings before decide runs.",
        why = "Forbidden rule matching happens in lock.rs over command and path strings outside the finite enum domain." },,
    ],
    corpus = {
      list_max = 0,
      cap = 500,
      sha256 = "ade35bb5b0b949b34fbe7538f8e9da86939388368f9e6ac06e76e5f397ed53cb",
      out = "conformance/bridle_verdict.json",
    },
    ties = [
      { impl = "bezel-bridle", repo = "Hedronite/bezel", fns = ["decide"],
        test = "crates/bezel-bridle/tests/verdict_conformance.rs" },
    ],
  },
}
