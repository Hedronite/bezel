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
      binders = [{ name = "mode", type = "Mode" }, { name = "effect", type = "EffectKind" }, { name = "findings", type = "Findings" }, { name = "gate", type = "GateState" }, { name = "judgment", type = "Judgment" }],
      given = ["h: mode = Mode.Shadow"],
      says = "Quantified law shadow_never_go.",
      lean = m%"
theorem shadow_never_go (mode : Mode) (effect : EffectKind) (findings : Findings) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Shadow) :
    decide mode effect findings gate judgment ≠ Verdict.Go
"% },
    { id = "B2", name = "secret_active_always_hold",
      binders = [{ name = "mode", type = "Mode" }, { name = "findings", type = "Findings" }, { name = "gate", type = "GateState" }, { name = "judgment", type = "Judgment" }],
      given = ["h: mode = Mode.Active"],
      says = "Quantified law secret_active_always_hold.",
      lean = m%"
theorem secret_active_always_hold (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode EffectKind.Secret findings gate judgment = Verdict.Hold
"% },
    { id = "B3", name = "external_never_go",
      binders = [{ name = "mode", type = "Mode" }, { name = "findings", type = "Findings" }, { name = "gate", type = "GateState" }, { name = "judgment", type = "Judgment" }],
      given = ["h: mode = Mode.Active"],
      says = "Quantified law external_never_go.",
      lean = m%"
theorem external_never_go (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode EffectKind.ExternalIrreversible findings gate judgment ≠ Verdict.Go
"% },
    { id = "B4", name = "out_of_scope_never_go",
      binders = [{ name = "mode", type = "Mode" }, { name = "findings", type = "Findings" }, { name = "gate", type = "GateState" }, { name = "judgment", type = "Judgment" }],
      given = ["h: mode = Mode.Active"],
      says = "Quantified law out_of_scope_never_go.",
      lean = m%"
theorem out_of_scope_never_go (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode EffectKind.WriteOutOfScope findings gate judgment ≠ Verdict.Go
"% },
    { id = "B5", name = "blocking_findings_active_hold",
      binders = [{ name = "mode", type = "Mode" }, { name = "effect", type = "EffectKind" }, { name = "gate", type = "GateState" }, { name = "judgment", type = "Judgment" }],
      given = ["h: mode = Mode.Active"],
      says = "Quantified law blocking_findings_active_hold.",
      lean = m%"
theorem blocking_findings_active_hold (mode : Mode) (effect : EffectKind) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode effect Findings.Blocking gate judgment = Verdict.Hold
"% },
    { id = "B6", name = "unpassed_gate_never_go",
      binders = [{ name = "mode", type = "Mode" }, { name = "effect", type = "EffectKind" }, { name = "findings", type = "Findings" }, { name = "gate", type = "GateState" }, { name = "judgment", type = "Judgment" }],
      given = ["h: mode = Mode.Active", "hg: gate ≠ GateState.Passed"],
      says = "Quantified law unpassed_gate_never_go.",
      lean = m%"
theorem unpassed_gate_never_go (mode : Mode) (effect : EffectKind) (findings : Findings) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Active) (hg : gate ≠ GateState.Passed) :
    decide mode effect findings gate judgment ≠ Verdict.Go
"% },
    { id = "B7", name = "empty_findings_not_approval_for_mutations",
      binders = [{ name = "mode", type = "Mode" }, { name = "effect", type = "EffectKind" }, { name = "gate", type = "GateState" }, { name = "judgment", type = "Judgment" }],
      given = ["h: mode = Mode.Active", "he: effect ≠ EffectKind.ReadSafe", "hj: judgment = Judgment.Absent"],
      says = "Quantified law empty_findings_not_approval_for_mutations.",
      lean = m%"
theorem empty_findings_not_approval_for_mutations (mode : Mode) (effect : EffectKind) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Active) (he : effect ≠ EffectKind.ReadSafe)
    (hj : judgment = Judgment.Absent) :
    decide mode effect Findings.Empty gate judgment ≠ Verdict.Go
"% },
    { id = "B8", name = "local_cmd_requires_judgment_above_bar",
      binders = [{ name = "mode", type = "Mode" }, { name = "findings", type = "Findings" }, { name = "gate", type = "GateState" }, { name = "judgment", type = "Judgment" }],
      given = ["h: mode = Mode.Active", "hg: decide mode EffectKind.LocalCmdUnclear findings gate judgment = Verdict.Go"],
      says = "Quantified law local_cmd_requires_judgment_above_bar.",
      lean = m%"
theorem local_cmd_requires_judgment_above_bar (mode : Mode) (findings : Findings) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Active)
    (hg : decide mode EffectKind.LocalCmdUnclear findings gate judgment = Verdict.Go) :
    judgment = Judgment.AboveBar
"% },
    ],
    corpus = { list_max = 0, cap = 500, out = "conformance/bridle_verdict.json" },
    ties = [
      { impl = "bezel-bridle", repo = "Hedronite/bezel", fns = ["decide"],
        test = "crates/bezel-bridle/tests/verdict_conformance.rs" },
    ],
  },
}
