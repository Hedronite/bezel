let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (xs : List Tag), any_fail xs = true → score xs = Row.Fail ∧ \"\u{301}--\u{d4e}\" = \"\u{301}--\u{d4e}\" ∧ sorry")
  (import "../../payload/intent.ncl")
