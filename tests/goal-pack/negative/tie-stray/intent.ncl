let change = import "../../change.ncl" in
change.at "ties" 0 (std.record.update "fns" ["score", "combine", "nope"])
  (import "../../payload/intent.ncl")
