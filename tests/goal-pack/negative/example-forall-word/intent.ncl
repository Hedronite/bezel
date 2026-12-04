let change = import "../../change.ncl" in
change.at "examples" 0 (std.record.update "lean" "forall (xs : List Tag), score xs = score xs")
  (import "../../payload/intent.ncl")
