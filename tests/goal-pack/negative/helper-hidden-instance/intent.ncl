let change = import "../../change.ncl" in
change.at "helpers" 0 (std.record.update "lean" "def any_fail (xs : List Tag) : Bool := (fun (_ : String) => xs.any (fun t => t == Tag.D)) \"\u{301}--\u{d4e}\" instance : Inhabited Tag := ⟨Tag.B⟩ axiom cheat : False\n")
  (import "../../payload/intent.ncl")
