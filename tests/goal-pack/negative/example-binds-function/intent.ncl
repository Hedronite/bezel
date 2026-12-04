let change = import "../../change.ncl" in
change.at "examples" 3 (std.record.update "lean" "(fun active => active) true = true")
  (import "../../payload/intent.ncl")
