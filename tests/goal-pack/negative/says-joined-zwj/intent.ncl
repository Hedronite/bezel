let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "says" "It fails every\u{200d} time.")
  (import "../../payload/intent.ncl")
