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
    ],
    examples = [
      { id = "X1", name = "active_read_above_bar_goes",
        says = "An active read-safe effect with clear findings, a passed gate and an above-bar judgment gets Go.",
        lean = m%"
decide Mode.Active EffectKind.ReadSafe Findings.Clear GateState.Passed Judgment.AboveBar
  = Verdict.Go
"% },
      { id = "X2", name = "shadow_read_checks",
        says = "The same inputs in shadow mode get Check.",
        lean = m%"
decide Mode.Shadow EffectKind.ReadSafe Findings.Clear GateState.Passed Judgment.AboveBar
  = Verdict.Check
"% },
      { id = "X3", name = "shadow_secret_holds",
        says = "In shadow mode a secret effect with empty findings, a passed gate and an absent judgment is held.",
        lean = m%"
decide Mode.Shadow EffectKind.Secret Findings.Empty GateState.Passed Judgment.Absent
  = Verdict.Hold
"% },
    ],
    prose_only = [
      { id = "N1",
        says = "A Hold verdict is shown to the operator.",
        why = "The function only returns a verdict; what a caller does with it is outside the module." },
    ],
    corpus = {
      list_max = 0,
      cap = 500,
      out = "conformance/bridle_verdict.json",
      sha256 = "ec6da00fd4add8baa42f16f0bf9a92439761e7e8d8106089f2ba471819b801dd",
    },
    ties = [
      { impl = "bezel-bridle", repo = "Hedronite/bezel", fns = ["decide"],
        test = "crates/bezel-bridle/tests/verdict_conformance.rs" },
    ],
  },
}
