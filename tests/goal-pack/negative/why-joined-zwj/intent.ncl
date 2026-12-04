let change = import "../../change.ncl" in
change.at "prose_only" 0 (std.record.update "why" "It is about the\u{200D} reader of the result.")
  (import "../../payload/intent.ncl")
