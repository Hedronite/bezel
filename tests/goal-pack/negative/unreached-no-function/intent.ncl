let change = import "../../change.ncl" in
let base = (import "../../payload/intent.ncl") in
change.corpus "unreached" (std.record.update "nofn" { Skip = "No such function." } base.lean_spec.corpus.unreached) base
