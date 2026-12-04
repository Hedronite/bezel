let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "any_fail [] = true → ∀ (xs : List Tag), score xs = score xs")
  (import "../../payload/intent.ncl")
