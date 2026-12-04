let change = import "../../change.ncl" in
change.at "helpers" 3 (std.record.update "lean" "def cat (a b : List Tag) : List Tag := c where c : List Tag := a ++ b")
  (import "../../payload/intent.ncl")
