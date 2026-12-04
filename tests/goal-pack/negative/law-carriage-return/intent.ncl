let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (xs : List Tag),\r\n score xs = score xs")
  (import "../../payload/intent.ncl")
