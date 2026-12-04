# one zero width space
let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "says" "\u{200b}")
  (import "../../payload/intent.ncl")
