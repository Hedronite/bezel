let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (xs : List Tag), any_fail xs = true → score\u{200c} xs = Row.Fail")
  (import "../../payload/intent.ncl")
