let change = import "../../change.ncl" in
let base = (import "../../payload/intent.ncl") in
change.corpus "unreached" (std.record.update "score" (std.record.update "Not A Ctor" "No such output." base.lean_spec.corpus.unreached.score) base.lean_spec.corpus.unreached) base
