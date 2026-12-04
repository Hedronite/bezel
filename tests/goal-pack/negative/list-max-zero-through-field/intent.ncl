# List is reached only through a field of Box
let change = import "../../change.ncl" in
let base = (import "../../positive/small/intent.ncl") in
(fun i => change.set "records" { Box = { items = "List(Nat)" } } (change.at "fns" 0 (std.record.update "args" [{ name = "b", type = "Box" }]) (change.corpus "list_max" 0 i)))
  base
