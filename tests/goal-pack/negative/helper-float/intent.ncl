let change = import "../../change.ncl" in
change.at "helpers" 3 (std.record.update "lean" "def cat (a b : List Tag) : List Tag := if (a.length.toFloat) == 0 then b else a ++ b")
  (import "../../payload/intent.ncl")
