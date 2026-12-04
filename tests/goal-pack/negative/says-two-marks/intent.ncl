let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "says" ". !")
  (import "../../payload/intent.ncl")
