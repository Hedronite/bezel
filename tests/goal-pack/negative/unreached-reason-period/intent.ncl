# not the first function or entry: every reason is read
let change = import "../../change.ncl" in
let base = (import "../../payload/intent.ncl") in
let unreached = base.lean_spec.corpus.unreached in
change.corpus "unreached"
  (std.record.update "combine" (std.record.update "Idle" "." unreached.combine) unreached)
  base
