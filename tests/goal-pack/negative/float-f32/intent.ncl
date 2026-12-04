let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (x : F32), score [] = Row.Pass")
  (import "../../payload/intent.ncl")
