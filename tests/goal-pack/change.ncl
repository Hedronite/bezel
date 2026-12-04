# One-defect negatives: each is a valid fixture intent with a single change.
{
  # lean_spec.<key> := value
  set = fun key value intent =>
    std.record.update "lean_spec" (std.record.update key value intent.lean_spec) intent,
  drop = fun key intent =>
    std.record.update "lean_spec" (std.record.remove key intent.lean_spec) intent,
  corpus = fun key value intent =>
    set "corpus" (std.record.update key value intent.lean_spec.corpus) intent,
  # apply f to element i of the lean_spec.<key> array
  at = fun key i f intent =>
    let items = std.record.get key intent.lean_spec in
    set key (std.array.map (fun j =>
        if j == i then f (std.array.at j items) else std.array.at j items)
      (std.array.range 0 (std.array.length items))) intent,
}
