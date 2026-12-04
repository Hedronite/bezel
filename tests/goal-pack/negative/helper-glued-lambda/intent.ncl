let change = import "../../change.ncl" in
change.at "helpers" 3 (std.record.update "lean" "def cat (a b : List Tag) : List Tag := sorryλ (_ : Nat) => a ++ b")
  (import "../../payload/intent.ncl")
