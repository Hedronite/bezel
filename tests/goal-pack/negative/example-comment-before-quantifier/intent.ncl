let change = import "../../change.ncl" in
change.at "examples" 0 (std.record.update "lean" "-- closed\n∀ (xs : List Tag), score xs = score xs")
  (import "../../payload/intent.ncl")
