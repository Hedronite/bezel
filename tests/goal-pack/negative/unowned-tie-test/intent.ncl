let change = import "../../change.ncl" in
change.at "ties" 0 (std.record.update "test" "tests/none.rs")
  (import "../../payload/intent.ncl")
