# `keep` appears only as the label of a field
let change = import "../../change.ncl" in
change.set "records" { Box = { keep = "Nat" } }
  (change.at "laws" 0 (std.record.update "lean" "∀ (n : Nat), ({ keep := n } : Box) = Box.mk n")
  (import "../../positive/small/intent.ncl"))
