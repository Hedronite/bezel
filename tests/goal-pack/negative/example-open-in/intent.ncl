let change = import "../../change.ncl" in
change.at "examples" 0 (std.record.update "lean" "open Tag renaming A → Z in score [Z, Z] = Row.Pass")
  (import "../../payload/intent.ncl")
