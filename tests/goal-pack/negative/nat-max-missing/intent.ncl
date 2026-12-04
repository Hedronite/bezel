let change = import "../../change.ncl" in
change.set "corpus" (std.record.remove "nat_max" (import "../../payload/intent.ncl").lean_spec.corpus)
  (import "../../payload/intent.ncl")
