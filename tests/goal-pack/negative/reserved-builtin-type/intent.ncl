let change = import "../../change.ncl" in
let base = (import "../../payload/intent.ncl") in
change.set "types" (std.record.update "Nat" ["T"] base.lean_spec.types) base
