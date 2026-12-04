let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "says" "It fails\nevery time.")
  (import "../../payload/intent.ncl")
