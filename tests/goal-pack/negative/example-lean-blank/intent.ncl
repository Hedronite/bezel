let change = import "../../change.ncl" in
change.at "examples" 0 (std.record.update "lean" "   ")
  (import "../../payload/intent.ncl")
