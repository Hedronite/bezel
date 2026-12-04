let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "name" "Law_first")
  (import "../../payload/intent.ncl")
