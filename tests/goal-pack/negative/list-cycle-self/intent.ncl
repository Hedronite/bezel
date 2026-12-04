let change = import "../../change.ncl" in
change.set "types" { Tag = ["A"], Node = { N = { k = "List(Node)" } } }
  (import "../../positive/small/intent.ncl")
