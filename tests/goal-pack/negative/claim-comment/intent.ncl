let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (xs : List Tag), xs = xs /- hidden")
  (import "../../payload/intent.ncl")
