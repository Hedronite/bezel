let change = import "../../change.ncl" in
change.corpus "expect_map" (std.record.update "Nope" "nope" { Pass = "pass", Fail = "fail", Gap = "gap", Skip = "skip", Idle = "idle", Unset = "unset" })
  (import "../../payload/intent.ncl")
