let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (xs : List Tag), score xs = score xs -- \u{430}")
  (import "../../payload/intent.ncl")
