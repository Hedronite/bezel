let change = import "../../change.ncl" in
change.at "helpers" 3 (std.record.update "lean" "@[local instance high] def cat (a b : List Tag) : List Tag := a ++ b")
  (import "../../payload/intent.ncl")
