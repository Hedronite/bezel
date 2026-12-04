let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (n : Nat), True")
  (import "../../payload/intent.ncl")
