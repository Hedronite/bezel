let change = import "../../change.ncl" in
change.set "types" { Tag = ["A"], Span = {} }
  (import "../../positive/small/intent.ncl")
