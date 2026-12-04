let change = import "../../change.ncl" in
change.set "helpers" (std.array.filter (fun h => h.name != "rank") (import "../../payload/intent.ncl").lean_spec.helpers)
  (import "../../payload/intent.ncl")
