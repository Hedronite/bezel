# Nat is reached only through a field of Span
let change = import "../../change.ncl" in
(fun i => change.at "fns" 2 (std.record.update "args" [{ name = "e", type = "Span" }]) (change.corpus "nat_max" 0 i))
  (import "../../payload/intent.ncl")
