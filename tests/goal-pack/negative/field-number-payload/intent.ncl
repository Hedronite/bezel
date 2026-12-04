let change = import "../../change.ncl" in
change.set "types" { Tag = ["A"], Span = { Valid = { day = 1 }, Invalid = {} } }
  (import "../../positive/small/intent.ncl")
