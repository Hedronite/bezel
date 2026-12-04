let change = import "../../change.ncl" in
let base = (import "../../payload/intent.ncl") in
change.set "types" (std.record.update "Row" ["Pass", "Fail", "Gap", "Skip", "Idle", "Unset", "Pass"] base.lean_spec.types) base
