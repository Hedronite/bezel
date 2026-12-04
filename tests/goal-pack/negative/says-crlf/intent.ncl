# CR LF is one grapheme
let change = import "../../change.ncl" in
change.at "laws" 0 (std.record.update "says" "It fails\r\nevery time.")
  (import "../../payload/intent.ncl")
