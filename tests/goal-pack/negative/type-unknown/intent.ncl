let change = import "../../change.ncl" in
change.at "fns" 0 (fun f => std.record.update "args" ([{ name = "mode", type = "NoSuchType" }] @ std.array.slice 1 5 f.args) f)
  (import "../../bridle/intent.ncl")
