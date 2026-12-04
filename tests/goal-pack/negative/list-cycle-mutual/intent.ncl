let change = import "../../change.ncl" in
change.set "types" { Tag = ["A"], Left = { L = { r = "List(Right)" } }, Right = { R = { l = "List(Left)" } } }
  (import "../../positive/small/intent.ncl")
