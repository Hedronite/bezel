let change = import "../../change.ncl" in
change.at "laws" 1 (std.record.update "id" "B1")
  (import "../../bridle/intent.ncl")
