let change = import "../../change.ncl" in
change.at "fns" 1 (std.record.update "args" [{ name = "xs", type = "List(Tag)" }, { name = "xs", type = "Bool" }])
  (import "../../payload/intent.ncl")
