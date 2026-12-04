let law = import "../../../.agents/skills/goal-pack/law.ncl" in
let payload = import "../payload/intent.ncl" in
let base =
  std.record.from_array
    (std.array.filter (fun e => e.field != "lean_spec") (std.record.to_array payload)) in
((law & base) & { lean_spec = import "./lean_spec_mutant.json" }).out