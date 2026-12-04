let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "says" "It fails\u{fe0f} every time.")
  (import "../../payload/intent.ncl")
