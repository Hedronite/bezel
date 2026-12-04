let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "decide Mode.Shadow EffectKind.Secret Findings.Empty GateState.Passed Judgment.Absent = Verdict.Hold")
  (import "../../bridle/intent.ncl")
