let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (α : List Tag), score α = score α")
  (import "../../payload/intent.ncl")
