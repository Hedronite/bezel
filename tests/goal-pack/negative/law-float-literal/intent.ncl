let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (xs : List Tag), any_fail xs = true → score xs = Row.Fail ∧ 0.5 < 1.5")
  (import "../../payload/intent.ncl")
