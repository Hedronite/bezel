let change = import "../../change.ncl" in
change.at "fns" 0 (std.record.update "args" [{ name = "Tag", type = "List(Tag)" }])
  (import "../../payload/intent.ncl")
