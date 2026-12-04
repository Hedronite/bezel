let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "lean" "∀ (xs : List Tag), score xs = score xs\ndef extra : Nat := 0")
  (import "../../payload/intent.ncl")
