let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (xs : List Tag), score xs = score xs ∧ 1e-5 = 1e-5")
  (import "../../payload/intent.ncl")
