let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "says" "\u{3164} \u{3164}")
  (import "../../payload/intent.ncl")
