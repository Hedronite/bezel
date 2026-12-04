let change = import "../../change.ncl" in
change.set "examples" (std.array.slice 0 3 (import "../../payload/intent.ncl").lean_spec.examples)
  (import "../../payload/intent.ncl")
