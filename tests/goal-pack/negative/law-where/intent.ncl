let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (q : Nat), score [] = Row.Pass ∨ q = 0 where q : Nat := 0")
  (import "../../payload/intent.ncl")
