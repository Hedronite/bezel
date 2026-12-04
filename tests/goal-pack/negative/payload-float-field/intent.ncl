let change = import "../../change.ncl" in
change.set "types" (std.record.update "Span" { Valid = { day = "Float" }, Invalid = {} } (import "../../payload/intent.ncl").lean_spec.types)
  (import "../../payload/intent.ncl")
