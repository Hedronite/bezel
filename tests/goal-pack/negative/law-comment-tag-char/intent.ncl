let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (xs : List Tag), any_fail xs = true → score xs = Row.Fail -- \u{E0041}")
  (import "../../payload/intent.ncl")
