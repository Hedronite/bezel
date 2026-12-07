# law.ncl: public goal-pack law (interface proto-ncl-pack/v0).
# Generic contracts and renderer. Holds no host, seat, person or vault names.
# Compose: law & org overlay & pack intent, then export `.out`.
let LAW_FENCE_MAX = 3800 in
let LAW_STANDING = ["S1", "S2", "S3", "S4"] in
let LAW_FORBIDDEN_PHRASES = ["do not run /goal", "says GO"] in
let LAW_FORBIDDEN = ["pushing main", "force-push", "merging on red CI"] in

# ---------- helpers ----------
let join = std.string.join in
let len = std.string.length in
let starts_with = fun prefix s =>
  len s >= len prefix && std.string.substring 0 (len prefix) s == prefix in
let strip_slash = fun p =>
  if std.string.is_match "/$" p then std.string.substring 0 (len p - 1) p else p in
let paths_collide = fun a0 b0 =>
  let a = strip_slash a0 in
  let b = strip_slash b0 in
  a == b || starts_with (a ++ "/") b || starts_with (b ++ "/") a in
let num = std.string.from_number in
let uniq = fun arr =>
  std.array.fold_left (fun acc x => if std.array.elem x acc then acc else acc @ [x]) [] arr in
let present = std.array.filter (fun x => x != null) in

# ---------- bridle_lock/v1 (optional intent.bridle) ----------
let LAW_SECRET_PATHS = [
  ".env", ".env.*", "*.pem", "*.p12", "*.key", "id_rsa", "id_ed25519",
  ".aws/credentials", "credentials.json",
] in
let LAW_FORBIDDEN_TYPED = [
  "push_main", "force_push", "secret_read", "secret_write", "rm_rf_root_or_home",
] in
let BRIDLE_FORBIDDEN_TYPED_IDS = [
  "push_main", "force_push", "secret_read", "secret_write", "rm_rf_root_or_home",
  "merge_red_ci", "push_tag", "publish_crate", "cargo_on_cockpit", "nix_on_cockpit",
  "lean_on_cockpit", "touch_builder_vm", "add_cargo_dep", "eval_nickel_runtime",
  "mutate_git_in_hook", "flip_live_on", "noreply_author", "private_name_leak",
] in
let BRIDLE_EFFECT_TABLE = {
  ReadSafe = "law",
  WriteInScope = "law_and_evidence",
  LocalCmdUnclear = "law_evidence_and_judgment",
  WriteOutOfScope = "check",
  ExternalIrreversible = "check",
  Secret = "hold_steer_geode",
} in
let BRIDLE_REV_DEFAULT = {
  require_git_worktree = true,
  exclude_git_dir = true,
  require_clean_or_git_tracked = true,
  checkpoint_required = false,
} in
let BRIDLE_ALLOWED_KEYS = [
  "seat", "mode", "harness", "writable_paths", "reversibility",
  "step_gates", "judge_profile", "plugin_budgets",
] in
let bridle_ascii_string_ok = fun label s =>
  if std.typeof s != 'String then "BRIDLE_INVALID: %{label} must be a string"
  else if std.string.contains "\n" s || std.string.contains "\r" s then
    "BRIDLE_INVALID: %{label} holds a line break"
  else if !(std.string.is_match "^(?:[\\x{20}-\\x{7e}])*$" s) then
    "BRIDLE_INVALID: %{label} holds a control character or non-ASCII"
  else null in
let bridle_rel_path_ok = fun label p =>
  present [
    (bridle_ascii_string_ok label p),
    (if len p == 0 then "BRIDLE_INVALID: %{label} must be a non-empty relative path" else null),
    (if std.string.contains ".." p then "BRIDLE_INVALID: %{label} '%{p}' contains .." else null),
    (if std.string.is_match "^/" p then "BRIDLE_INVALID: %{label} '%{p}' must be relative" else null),
  ] in
let bridle_path_list_ok = fun label xs =>
  std.array.flat_map (fun p => bridle_rel_path_ok "%{label}" p) xs in
let seat_harness_for = fun fx roles seat =>
  let seats = if std.record.has_field "seats" fx then fx.seats else [] in
  let hits = std.array.filter (fun s =>
    std.record.has_field "role" s && s.role == seat && std.array.elem s.role roles) seats in
  if std.array.length hits == 0 then ""
  else
    let s = std.array.at 0 hits in
    if std.record.has_field "harness" s then s.harness else "" in
let seat_owned_paths = fun seat steps =>
  uniq (std.array.flat_map (fun s => if s.role == seat then s.paths else []) steps) in
let path_covered_by = fun p owned =>
  let p2 = strip_slash p in
  std.array.any (fun o =>
    let o2 = strip_slash o in
    p2 == o2 || starts_with (o2 ++ "/") p2
  ) owned in
let bridle_reversibility_violations = fun rev =>
  if std.typeof rev != 'Record then ["BRIDLE_INVALID: reversibility must be a record"]
  else
    let fields = std.record.fields rev in
    let bad = std.array.filter (fun k => !(std.array.elem k (std.record.fields BRIDLE_REV_DEFAULT))) fields in
    present [
      (if bad != [] then "BRIDLE_INVALID: reversibility unknown fields: %{join ", " bad}" else null),
      (if std.record.has_field "require_git_worktree" rev && rev.require_git_worktree != true then
        "BRIDLE_INVALID: reversibility.require_git_worktree must stay true" else null),
      (if std.record.has_field "exclude_git_dir" rev && rev.exclude_git_dir != true then
        "BRIDLE_INVALID: reversibility.exclude_git_dir must stay true" else null),
      (if std.record.has_field "require_clean_or_git_tracked" rev
          && std.typeof rev.require_clean_or_git_tracked != 'Bool then
        "BRIDLE_INVALID: reversibility.require_clean_or_git_tracked must be a boolean" else null),
      (if std.record.has_field "checkpoint_required" rev
          && std.typeof rev.checkpoint_required != 'Bool then
        "BRIDLE_INVALID: reversibility.checkpoint_required must be a boolean" else null),
    ] in
let bridle_step_gate_violations = fun gates step_ids =>
  if std.typeof gates != 'Array then ["BRIDLE_INVALID: step_gates must be an array"]
  else std.array.flat_map (fun g =>
    if std.typeof g != 'Record then ["BRIDLE_INVALID: step_gates entry must be a record"]
    else
      let gf = std.record.fields g in
      let gbad = std.array.filter (fun k => !(std.array.elem k ["step", "kit", "tier"])) gf in
      present [
        (if gbad != [] then "BRIDLE_INVALID: step_gates unknown fields: %{join ", " gbad}" else null),
        (if !(std.record.has_field "step" g) then "BRIDLE_INVALID: step_gates entry missing step" else null),
        (if std.record.has_field "step" g && !(std.array.elem g.step step_ids) then
          "BRIDLE_INVALID: step_gates step '%{g.step}' is not a declared step id" else null),
        (if std.record.has_field "kit" g then bridle_ascii_string_ok "step_gates.kit" g.kit else null),
        (if std.record.has_field "tier" g then
          if std.typeof g.tier != 'String then
            "BRIDLE_INVALID: step_gates.tier must be a string"
          else bridle_ascii_string_ok "step_gates.tier" g.tier
        else null),
      ]) gates in
let forbidden_typed_allowlist_violations = fun ids =>
  present (std.array.map (fun id =>
    if std.array.elem id BRIDLE_FORBIDDEN_TYPED_IDS then null
    else "BRIDLE_INVALID: forbidden_typed id '%{id}' is not in the closed allowlist") ids) in
let bridle_violations = fun b roles steps nf secret_paths_all forbidden_typed_all =>
  if std.typeof b != 'Record then ["BRIDLE_INVALID: bridle must be a record"]
  else
    let keys = std.record.fields b in
    let unknown = std.array.filter (fun k => !(std.array.elem k BRIDLE_ALLOWED_KEYS)) keys in
    let step_ids = std.array.map (fun s => s.id) steps in
    let seat = if std.record.has_field "seat" b then b.seat else "" in
    let owned = seat_owned_paths seat steps in
    let mode = if std.record.has_field "mode" b then b.mode else "shadow" in
    let writable_spec = std.record.has_field "writable_paths" b in
    let writable = if writable_spec then b.writable_paths else owned in
    let rev = if std.record.has_field "reversibility" b then b.reversibility else BRIDLE_REV_DEFAULT in
    let gates = if std.record.has_field "step_gates" b then b.step_gates else [] in
    let judge_profile = if std.record.has_field "judge_profile" b then b.judge_profile else "empty" in
    let plugin_budgets = if std.record.has_field "plugin_budgets" b then b.plugin_budgets else {} in
    (present [
      (if unknown != [] then "BRIDLE_INVALID: bridle unknown fields: %{join ", " unknown}" else null),
      (if !(std.record.has_field "seat" b) then "BRIDLE_INVALID: bridle.seat is required" else null),
      (bridle_ascii_string_ok "bridle.seat" seat),
      (if std.record.has_field "seat" b && !(std.array.elem seat roles) then
        "BRIDLE_INVALID: bridle.seat '%{seat}' is not in roles" else null),
      (bridle_ascii_string_ok "bridle.mode" mode),
      (if mode != "shadow" then "BRIDLE_INVALID: bridle.mode must be shadow in P4" else null),
      (if std.record.has_field "harness" b then bridle_ascii_string_ok "bridle.harness" b.harness else null),
      (if writable_spec && std.typeof writable != 'Array then
        "BRIDLE_INVALID: bridle.writable_paths must be an array" else null),
    ])
    @ (if writable_spec && std.typeof writable == 'Array then bridle_path_list_ok "writable_paths" writable else [])
    @ (if writable_spec && std.typeof writable == 'Array then
        std.array.flat_map (fun p =>
          if path_covered_by p owned then [] else
          ["BRIDLE_INVALID: writable_paths '%{p}' is not owned by seat '%{seat}' steps"])
          writable
      else [])
    @ bridle_reversibility_violations rev
    @ bridle_step_gate_violations gates step_ids
    @ present [(if std.record.has_field "judge_profile" b then bridle_ascii_string_ok "judge_profile" judge_profile else null)]
    @ (if std.record.has_field "plugin_budgets" b && std.typeof plugin_budgets != 'Record then
        ["BRIDLE_INVALID: plugin_budgets must be a record"] else [])
    @ forbidden_typed_allowlist_violations forbidden_typed_all
    @ bridle_path_list_ok "secret_paths" secret_paths_all in
let bridle_compile = fun b roles steps fx secret_paths_all forbidden_typed_all =>
  let br_seat = b.seat in
  let br_mode = if std.record.has_field "mode" b then b.mode else "shadow" in
  let br_harness = if std.record.has_field "harness" b && b.harness != "" then b.harness
    else seat_harness_for fx roles br_seat in
  let br_owned = seat_owned_paths br_seat steps in
  let br_writable = if std.record.has_field "writable_paths" b then b.writable_paths else br_owned in
  let rev_in = if std.record.has_field "reversibility" b then b.reversibility else {} in
  let br_rev = {
    require_git_worktree =
      if std.record.has_field "require_git_worktree" rev_in then rev_in.require_git_worktree
      else BRIDLE_REV_DEFAULT.require_git_worktree,
    exclude_git_dir =
      if std.record.has_field "exclude_git_dir" rev_in then rev_in.exclude_git_dir
      else BRIDLE_REV_DEFAULT.exclude_git_dir,
    require_clean_or_git_tracked =
      if std.record.has_field "require_clean_or_git_tracked" rev_in
      then rev_in.require_clean_or_git_tracked
      else BRIDLE_REV_DEFAULT.require_clean_or_git_tracked,
    checkpoint_required =
      if std.record.has_field "checkpoint_required" rev_in then rev_in.checkpoint_required
      else BRIDLE_REV_DEFAULT.checkpoint_required,
  } in
  {
    schema_version = "bridle_lock/v1",
    mode = br_mode,
    seat = br_seat,
    harness = br_harness,
    writable_paths = br_writable,
    secret_paths = secret_paths_all,
    forbidden_typed = forbidden_typed_all,
    effect_table = BRIDLE_EFFECT_TABLE,
    reversibility = br_rev,
    step_gates = if std.record.has_field "step_gates" b then b.step_gates else [],
    judge_profile = if std.record.has_field "judge_profile" b then b.judge_profile else "empty",
    plugin_budgets = if std.record.has_field "plugin_budgets" b then b.plugin_budgets else {},
  } in

# ---------- lean_spec helpers (optional intent field) ----------
let pow = fun base exp =>
  std.array.fold_left (fun acc _ => acc * base) 1 (std.array.replicate exp 0) in
let lists = fun k n =>
  std.array.fold_left (fun acc i => acc + pow k i) 0 (std.array.range 0 (n + 1)) in
let list_inner = fun t =>
  if std.string.is_match "^List\\(.+\\)$" t then
    std.string.substring 5 (len t - 1) t
  else null in
let is_builtin_type = fun t => std.array.elem t ["Nat", "Bool"] in
let has_float = fun t =>
  std.string.contains "F32" t || std.string.contains "Float" t || std.string.contains "float" t in
let type_known = fun types records name =>
  is_builtin_type name
  || (std.typeof types == 'Record && std.record.has_field name types)
  || (std.typeof records == 'Record && std.record.has_field name records) in
let path_base = fun p =>
  if std.string.contains "#" p then
    std.string.substring 0 (std.string.find "#" p).index p
  else p in
let field_type_strings = fun types records name =>
  if std.record.has_field name types then
    let def = std.record.get name types in
    if std.typeof def == 'Array then []
    else if std.typeof def == 'Record then
      std.array.flat_map (fun ctor =>
        let v = ctor.value in
        if std.typeof v == 'Record then
          std.array.filter (fun x => std.typeof x == 'String)
            (std.array.map (fun f => f.value) (std.record.to_array v))
        else []) (std.record.to_array def)
    else []
  else if std.record.has_field name records then
    let rdef = std.record.get name records in
    if std.typeof rdef != 'Record then []
    else
      std.array.filter (fun x => std.typeof x == 'String)
        (std.array.map (fun fname =>
          std.record.get fname rdef) (std.record.fields rdef))
  else [] in

# optional lean_spec field, with a default; only used after the shape check
let opt = fun key fallback r =>
  if std.record.has_field key r then std.record.get key r else fallback in

# ---------- lean_spec shape: one total validator, closed records ----------
# Runs before anything else reads the record. Every access is guarded by the
# type that was checked, so a malformed record yields TYPE_SHAPE, never a crash.
# membership is a field test: constant cost per token
let set_of = fun arr =>
  std.record.from_array (std.array.map (fun x => { field = x, value = true }) arr) in
let in_set = fun set x => std.record.has_field x set in
let LEAN_IDENT = "^[A-Za-z_][A-Za-z0-9_']*$" in
let LEAN_TOKEN = "--[^\\n]*|[0-9][0-9_]*\\.[0-9]*([eE][+-]?[0-9]+)?|[0-9][0-9_]*[eE][+-]?[0-9]+|[0-9][0-9A-Za-z_]*|\\.?[[\\p{L}--λ]_][[\\p{L}--λ]\\p{N}_']*(\\.[[\\p{L}--λ]_][[\\p{L}--λ]\\p{N}_']*)*|:=|=>|\\|\\||&&|::|\\S" in
let LEAN_UNSAFE = "/-|-/|\"|```|#[A-Za-z]" in
let LEAN_COMMANDS = ["def", "theorem", "lemma", "axiom", "opaque", "instance", "structure",
  "inductive", "class", "abbrev", "example", "namespace", "end", "section", "open",
  "set_option", "attribute", "macro", "macro_rules", "syntax", "notation", "elab",
  "initialize", "import", "universe", "variable", "export", "mutual", "private",
  "protected", "partial", "unsafe", "noncomputable", "sorry", "admit", "native_decide",
  "builtin_initialize", "elab_rules", "declare_syntax_cat", "infix", "infixl", "infixr",
  "prefix", "postfix", "where"] in
let LEAN_COMMAND_SET = set_of LEAN_COMMANDS in
# regexes used per token are applied once, so Nickel compiles each once
let find_tokens = std.string.find_all LEAN_TOKEN in
let is_comment = std.string.is_match "^--" in
let is_decimal = std.string.is_match
  "^[0-9][0-9_]*(\\.[0-9]*([eE][+-]?[0-9]+)?|[eE][+-]?[0-9]+)$" in
let is_float_word = std.string.is_match "^\\.?[\\p{L}_].*(Float|F32)|^\\.?(Float|F32)" in
let is_lean_name = std.string.is_match "^[\\p{L}_]" in
let is_dot_name = std.string.is_match "^\\.[\\p{L}_]" in
let lean_tokens = fun s =>
  std.array.filter (fun t => !(is_comment t))
    (std.array.map (fun m => m.matched) (find_tokens s)) in
let is_blank = fun s => std.string.is_match "^\\s*$" s in
# a word counts only if it holds a letter
let find_words = std.string.find_all "\\S+" in
let has_letter = std.string.is_match "\\p{L}" in
let is_sentence = fun s =>
  std.array.length (std.array.filter (fun w => has_letter w.matched) (find_words s)) >= 2 in
let shape_err = fun path detail => "TYPE_SHAPE: %{path}: %{detail}" in
# Nickel drops a regex match that starts or ends inside a grapheme cluster, and
# contains, split and find_all do the same. A test that author text holds no X
# is therefore sound only anchored at both ends: every code point is in a class.
# Format characters (bidi controls, zero width, tag characters) and the other
# default-ignorable code points (variation selectors, fillers) make a page read
# differently from what is parsed.
let no_format = std.string.is_match "^[^\\p{Cf}]*$" in
let no_ignorable = std.string.is_match "^[^\\p{Default_Ignorable_Code_Point}]*$" in
# a comment marker hides the rest of a rendered page; matched over the whole
# string, so no grapheme boundary can drop it
let holds_comment = std.string.is_match "(?s)^.*(<!--|%%).*$" in
let no_line_break = std.string.is_match
  "^[^\\n\\r\\x{b}\\x{c}\\x{85}\\x{2028}\\x{2029}]*$" in
let no_code_fence = std.string.is_match "^(?:`{0,2}[^`])*`{0,2}$" in
# wikilink opener: anchored so grapheme joins cannot drop a second '['
let no_wikilink_opener = std.string.is_match "^([^\\[]|\\[[^\\[])*$" in
let norm_ws = fun s =>
  std.string.replace_regex "[ \\t\\r\\n]+" " " (std.string.lowercase s) in
# all Lean text: printable ASCII except the double quote, newline, and these
# symbols. With nothing else, each code point is its own grapheme, so the token
# checks below see every character.
let lean_allowed = std.string.is_match
  "^[\\x{20}\\x{21}\\x{23}-\\x{7e}\\n∀∃→←↔↦λ∧∨¬≠≤≥∈∉⊆⟨⟩·×∘]*$" in
let path_allowed = std.string.is_match "^[A-Za-z0-9_./#@+=,:~-]*$" in
let FORMAT_CHARS = "must not hold Unicode format characters" in
let shape_text = fun path v =>
  if std.typeof v != 'String then [shape_err path "expected string"]
  else if is_blank v then [shape_err path "must not be empty"]
  else if !(no_line_break v) || !(no_code_fence v) then
    [shape_err path "must be one line without a code fence"]
  else if !(no_format v) then [shape_err path FORMAT_CHARS]
  else if !(no_ignorable v) then [shape_err path "must not hold invisible characters"]
  else if holds_comment v then [shape_err path "must not hold comment markers"]
  else [] in
# A sentence may be blank here, and `says` absent: SAYS_MISSING, reported later.
let shape_says = fun path v =>
  if std.typeof v == 'String && is_blank v then [] else shape_text path v in
let shape_match = fun regex what path v =>
  if std.typeof v == 'String && std.string.is_match regex v then []
  else [shape_err path "expected %{what}"] in
let shape_ident = shape_match LEAN_IDENT "an identifier" in
let shape_namespace = shape_match
  "^[A-Za-z_][A-Za-z0-9_']*(\\.[A-Za-z_][A-Za-z0-9_']*)*$" "a dotted identifier" in
let shape_id = shape_match "^[A-Za-z][A-Za-z0-9_-]*$" "an id" in
let shape_sha256 = shape_match "^[0-9a-f]{64}$" "64 lower-case hex digits" in
let shape_path = fun path v =>
  if std.typeof v != 'String || is_blank v then [shape_err path "expected a relative path"]
  else if !(path_allowed v) || std.string.is_match "\\s" v || std.string.is_match "^[/~]" v
    || std.string.is_match "/$" v || std.string.is_match "(^|/)\\.\\.?(/|$)" v then
    [shape_err path "expected a relative path without spaces, '.' or '..' parts"]
  else [] in
let shape_repo_path = fun path v =>
  let base = shape_path path v in
  if base != [] then base
  else shape_match "(^|/)[A-Za-z_][A-Za-z0-9_']*\\.lean$"
    "a .lean file whose name is a Lean module name" path v in
let shape_json_path = fun path v =>
  let base = shape_path path v in
  if base != [] then base else shape_match "\\.json$" "a .json file" path v in
let shape_int = fun lo hi path v =>
  if std.typeof v != 'Number then [shape_err path "expected integer"]
  else if std.string.is_match "\\." (std.string.from_number v) then [shape_err path "expected integer"]
  else if v < lo || v > hi then [shape_err path "integer must be between %{num lo} and %{num hi}"]
  else [] in
# nothing in lean text may comment out, quote or run something past its end
let shape_lean_text = fun path v =>
  if std.typeof v != 'String then [shape_err path "expected string"]
  else if !(no_format v) then [shape_err path FORMAT_CHARS]
  else if !(lean_allowed v) then
    [shape_err path "only printable ASCII without the double quote, newlines and the listed Lean symbols are allowed"]
  else if std.string.is_match LEAN_UNSAFE v then
    # sound only after the allowlist above
    [shape_err path "block comments, string literals, code fences and # commands are not allowed"]
  else [] in
let shape_obj = fun path required removed spec v =>
  if std.typeof v != 'Record then [shape_err path "expected record"]
  else
    std.array.flat_map (fun f =>
      if std.record.has_field f removed then [shape_err "%{path}.%{f}" (std.record.get f removed)]
      else if std.record.has_field f spec then
        let check = std.record.get f spec in
        check "%{path}.%{f}" (std.record.get f v)
      else [shape_err path "unknown field %{f}"]) (std.record.fields v)
    @ std.array.flat_map (fun f =>
      if std.record.has_field f v then []
      else [shape_err path "missing required field %{f}"]) required in
let shape_list = fun min item path v =>
  if std.typeof v != 'Array then [shape_err path "expected array"]
  else if std.array.length v < min then [shape_err path "must not be empty"]
  else std.array.flat_map (fun i => item "%{path}[%{num i}]" (std.array.at i v))
    (std.array.range 0 (std.array.length v)) in
let shape_map = fun min item path v =>
  if std.typeof v != 'Record then [shape_err path "expected record"]
  else if std.array.length (std.record.fields v) < min then [shape_err path "must not be empty"]
  else std.array.flat_map (fun f =>
      shape_ident "%{path} key '%{f}'" f @ item "%{path}.%{f}" (std.record.get f v))
    (std.record.fields v) in
let shape_type_def = fun path def =>
  if std.typeof def == 'Array then
    if std.array.length def == 0 then [shape_err path "enum must be a non-empty string array"]
    else shape_list 1 shape_ident path def
  else if std.typeof def == 'Record then
    if std.record.fields def == [] then [shape_err path "payload type must be a non-empty constructor record"]
    else shape_map 1 (shape_map 0 shape_text) path def
  else [shape_err path "type must be a non-empty string array or a non-empty constructor record"] in
let shape_arg = fun path v =>
  shape_obj path ["name", "type"] {} { name = shape_ident, type = shape_text } v in
let shape_fn = fun path v =>
  shape_obj path ["name", "args", "returns"] {}
    { name = shape_ident, args = shape_list 1 shape_arg, returns = shape_text } v in
# `lean` may be absent or blank here: that is HELPER_UNFROZEN, reported later.
let REMOVED_HELPER_FIELDS = {
  args = "removed field: the lean text is the only source",
  returns = "removed field: the lean text is the only source",
} in
let shape_helper = fun path v =>
  shape_obj path ["name"] REMOVED_HELPER_FIELDS
    { name = shape_ident, lean = shape_lean_text } v in
let REMOVED_LAW_FIELDS = {
  binders = "removed field: quantify inside lean",
  given = "removed field: state hypotheses inside lean",
  exists = "removed field: quantify inside lean",
} in
let shape_law = fun path v =>
  shape_obj path ["id", "name", "lean"] REMOVED_LAW_FIELDS
    { id = shape_id, name = shape_ident, says = shape_says, lean = shape_lean_text } v in
let shape_example = fun path v =>
  shape_obj path ["id", "name", "lean"] REMOVED_LAW_FIELDS
    { id = shape_id, name = shape_ident, says = shape_says,
      lean = fun p x =>
        if std.typeof x == 'String && is_blank x then [shape_err p "must not be empty"]
        else shape_lean_text p x } v in
let shape_prose = fun path v =>
  shape_obj path ["id", "why"] {} { id = shape_id, says = shape_says, why = shape_says } v in
let shape_corpus = fun path v =>
  shape_obj path ["list_max", "cap", "out"]
    { domains = "removed field: it had no meaning" }
    {
      list_max = shape_int 0 16,
      nat_max = shape_int 0 100000,
      cap = shape_int 1 1000000000,
      out = shape_json_path,
      expect_map = shape_map 0 shape_text,
      unreached = shape_map 0 (shape_map 1 shape_says),
      sha256 = shape_sha256,
    } v in
let shape_tie = fun path v =>
  shape_obj path ["impl", "repo", "fns", "test"] {}
    { impl = shape_text, repo = shape_text, fns = shape_list 1 shape_ident, test = shape_path } v in

# does a type expression reach one that `hit` accepts
let rec type_reaching = fun hit types records t visiting =>
  if hit t then true
  else if list_inner t != null then type_reaching hit types records (list_inner t) visiting
  else if std.array.elem t visiting || !type_known types records t || is_builtin_type t then false
  else std.array.any (fun d => type_reaching hit types records d (visiting @ [t]))
    (field_type_strings types records t) in

let lean_spec_shape_errors = fun ls =>
  let base = shape_obj "lean_spec"
    ["repo_path", "namespace", "types", "fns", "laws", "corpus", "ties"] {}
    {
      repo_path = shape_repo_path,
      namespace = shape_namespace,
      types = shape_map 0 shape_type_def,
      records = shape_map 0 (shape_map 1 shape_text),
      fns = shape_list 1 shape_fn,
      helpers = shape_list 0 shape_helper,
      laws = shape_list 1 shape_law,
      examples = shape_list 0 shape_example,
      prose_only = shape_list 0 shape_prose,
      corpus = shape_corpus,
      ties = shape_list 0 shape_tie,
    } ls in
  if base != [] then base
  else
    # a missing or zero bound would silently shrink a domain to one value
    let records = opt "records" {} ls in
    let reached = fun hit => std.array.any (fun fn =>
      std.array.any (fun a => type_reaching hit ls.types records a.type []) fn.args) ls.fns in
    let nat_used = reached (fun t => t == "Nat") in
    let list_used = reached (fun t => list_inner t != null) in
    (if nat_used && !(std.record.has_field "nat_max" ls.corpus) then
       [shape_err "lean_spec.corpus" "missing required field nat_max (a function argument uses Nat)"]
     else if nat_used && ls.corpus.nat_max < 1 then
       [shape_err "lean_spec.corpus.nat_max" "must be at least 1 (a function argument uses Nat)"]
     else [])
    @ (if list_used && ls.corpus.list_max < 1 then
         [shape_err "lean_spec.corpus.list_max" "must be at least 1 (a function argument uses List)"]
       else []) in

# ---------- lean_spec types and domain size ----------
let rec user_type_names_in = fun types records t =>
  if std.typeof t != 'String then []
  else if list_inner t != null then user_type_names_in types records (list_inner t)
  else if is_builtin_type t then []
  else if type_known types records t then [t]
  else [] in
let direct_user_deps = fun types records name =>
  uniq (std.array.flat_map (fun ty => user_type_names_in types records ty)
    (field_type_strings types records name)) in
let rec type_reaches = fun types records current goal visited =>
  if current == goal && std.array.length visited > 0 then true
  else if std.array.elem current visited then false
  else
    std.array.any (fun d => type_reaches types records d goal (visited @ [current]))
      (direct_user_deps types records current) in
let cyclic_type_names = fun types records =>
  std.array.filter (fun n => type_reaches types records n n []) (
    std.record.fields types @ std.record.fields records) in
let rec type_size_visit = fun types records list_max nat_max name visiting =>
  if std.typeof name != 'String then 0
  else if !is_builtin_type name && type_known types records name && std.array.elem name visiting then 0
  else if has_float name then 0
  else if list_inner name != null then
    lists (type_size_visit types records list_max nat_max (list_inner name) visiting) list_max
  else if name == "Nat" then nat_max + 1
  else if name == "Bool" then 2
  else if !type_known types records name then 0
  else if std.record.has_field name types then
    let visit1 = visiting @ [name] in
    let def = std.record.get name types in
    if std.typeof def == 'Array then std.array.length def
    else if std.typeof def == 'Record then
      std.array.fold_left (fun acc entry =>
        let v = entry.value in
        if std.typeof v == 'Record && std.array.length (std.record.fields v) == 0 then acc + 1
        else if std.typeof v == 'Record then
          acc + std.array.fold_left (fun inner entry =>
            inner * type_size_visit types records list_max nat_max entry.value visit1) 1
            (std.record.to_array v)
        else acc) 0 (std.record.to_array def)
    else 0
  else if std.record.has_field name records then
    let rdef = std.record.get name records in
    if std.typeof rdef != 'Record then 0
    else
      let visit1 = visiting @ [name] in
      std.array.fold_left (fun acc ft =>
        acc * type_size_visit types records list_max nat_max ft visit1) 1
        (std.array.map (fun fname => std.record.get fname rdef) (std.record.fields rdef))
  else 0 in
let type_size = fun types records list_max nat_max name =>
  type_size_visit types records list_max nat_max name [] in
let arg_types = fun args => std.array.map (fun a => a.type) args in
let fn_domain = fun types records corpus fn =>
  let lm = corpus.list_max in
  let nm = if std.record.has_field "nat_max" corpus then corpus.nat_max else 0 in
  std.array.fold_left (fun acc arg =>
    acc * type_size types records lm nm arg.type) 1 fn.args in
let corpus_total = fun ls =>
  let types = ls.types in
  let records = if std.record.has_field "records" ls then ls.records else {} in
  std.array.fold_left (fun acc fn =>
    acc + fn_domain types records ls.corpus fn) 0 ls.fns in
let path_owned = fun steps target =>
  let base = path_base target in
  std.array.any (fun s =>
    std.array.any (fun p =>
      let pb = path_base p in
      paths_collide p target || paths_collide pb target || paths_collide p base
        || paths_collide pb base) s.paths) steps in
let rec classify_expr = fun types records t =>
  if std.typeof t != 'String then 'unknown
  else if has_float t then 'float
  else if list_inner t != null then classify_expr types records (list_inner t)
  else if is_builtin_type t then 'ok
  else if !type_known types records t then 'unknown
  else 'ok in
let all_schema_type_exprs = fun types records =>
  uniq (std.array.flat_map (field_type_strings types records) (
    std.record.fields types @ std.record.fields records)) in

# constructors of a declared enum or payload type
let type_ctors = fun types name =>
  if !(std.record.has_field name types) then []
  else
    let def = std.record.get name types in
    if std.typeof def == 'Array then def else std.record.fields def in

# ---------- lean_spec names ----------
let LEAN_RESERVED_PREFIXES = ["Law_", "Example_", "Sig_", "Domain_", "Unreached_"] in
let LEAN_KEYWORDS = ["_", "forall", "exists", "fun", "let", "in", "if", "then", "else", "match",
  "with", "do", "return", "by", "at", "have", "show", "from", "where", "termination_by",
  "decreasing_by", "deriving", "extends", "def", "theorem", "lemma", "axiom", "opaque",
  "instance", "structure", "inductive", "class", "abbrev", "example", "namespace", "end",
  "section", "open", "set_option", "attribute", "macro", "syntax", "notation", "elab",
  "initialize", "import", "universe", "variable", "export", "mutual", "private", "protected",
  "partial", "unsafe", "noncomputable", "sorry", "for", "while", "Prop", "Type", "Sort"] in
let LEAN_BUILTIN_TYPES = ["Nat", "Bool", "List", "Prop"] in
let LEAN_KEYWORD_SET = set_of LEAN_KEYWORDS in
let name_reserved = fun n =>
  in_set LEAN_KEYWORD_SET n
  || std.array.any (fun p => starts_with p n) LEAN_RESERVED_PREFIXES in
let repeated = fun arr =>
  uniq (std.array.filter (fun x =>
    std.array.length (std.array.filter (fun y => y == x) arr) > 1) arr) in

let lean_name_violations = fun ls =>
  let types = ls.types in
  let records = opt "records" {} ls in
  let helpers = opt "helpers" [] ls in
  let examples = opt "examples" [] ls in
  let prose = opt "prose_only" [] ls in
  let type_names = std.record.fields types in
  let record_names = std.record.fields records in
  let fn_names = std.array.map (fun f => f.name) ls.fns in
  let helper_names = std.array.map (fun h => h.name) helpers in
  let law_names = std.array.map (fun l => l.name) ls.laws in
  let example_names = std.array.map (fun e => e.name) examples in
  let inner_names =
    std.array.flat_map (type_ctors types) type_names
    @ std.array.flat_map (fun n =>
        let def = std.record.get n types in
        if std.typeof def == 'Record then
          std.array.flat_map (fun c => std.record.fields (std.record.get c def)) (std.record.fields def)
        else []) type_names
    @ std.array.flat_map (fun n => std.record.fields (std.record.get n records)) record_names
    @ std.array.flat_map (fun s => std.array.map (fun a => a.name) s.args) ls.fns in
  let defined = type_names @ record_names @ fn_names @ helper_names in
  let reserved = uniq (
    std.array.filter name_reserved (
      std.string.split "." ls.namespace @ defined @ law_names @ example_names @ inner_names)
    @ std.array.filter (fun n => std.array.elem n LEAN_BUILTIN_TYPES) defined) in
  # one namespace holds types, records, functions, helpers, laws and examples
  let claims = uniq law_names @ uniq example_names in
  let shared = repeated (type_names @ record_names @ fn_names @ helper_names @ claims) in
  let per_signature = std.array.flat_map (fun s =>
    let args = std.array.map (fun a => a.name) s.args in
    repeated args
    @ std.array.filter (fun a => std.array.elem a (type_names @ record_names)) args) ls.fns in
  let dup_ctors = std.array.flat_map (fun n => repeated (type_ctors types n)) type_names in
  let collisions = uniq (shared @ per_signature @ dup_ctors) in
  let ids = std.array.map (fun x => x.id) (ls.laws @ examples @ prose) in
  let dup_claims = uniq (repeated ids @ repeated law_names @ repeated example_names) in
  std.array.map (fun n => "NAME_RESERVED: '%{n}' is a keyword, a built-in type or has a reserved prefix") reserved
  @ std.array.map (fun n => "NAME_COLLISION: '%{n}' is declared more than once") collisions
  @ (if dup_claims == [] then []
     else ["LAW_ID_DUP: duplicate law, example or prose id or name %{join ", " dup_claims}"]) in

# ---------- lean_spec frozen names: what a law or example may refer to ----------
# Fails closed: an Init name missing from this list is refused, and can be
# written qualified (Nat.x, List.x) instead.
let LEAN_INIT = ["Nat", "Bool", "List", "Option", "Prod", "Sum", "Unit", "Int", "String",
  "Char", "Array", "Fin", "True", "False", "true", "false", "not", "and", "or", "decide",
  "id", "max", "min", "Eq", "Ne", "And", "Or", "Not", "Iff", "Exists", "Decidable"] in
let LEAN_INIT_CTORS = ["true", "false", "zero", "succ", "nil", "cons", "some", "none",
  "inl", "inr", "intro", "mk"] in
let LEAN_BINDERS = ["∀", "forall", "∃", "exists", "fun", "λ", "let", "|"] in
let LEAN_OPEN = ["(", "{", "[", "⟨", "⦃"] in
let LEAN_CLOSE = [")", "}", "]", "⟩", "⦄"] in
let LEAN_BINDER_END = [",", "=>", "↦", ":="] in
let LEAN_BINDER_TYPE = [":", "∈", "<", ">", "≤", "≥", "⊆", "∉"] in

let LEAN_INIT_SET = set_of LEAN_INIT in
let LEAN_INIT_CTOR_SET = set_of LEAN_INIT_CTORS in
let LEAN_BINDER_SET = set_of LEAN_BINDERS in
let LEAN_OPEN_SET = set_of LEAN_OPEN in
let LEAN_CLOSE_SET = set_of LEAN_CLOSE in
let LEAN_BINDER_END_SET = set_of LEAN_BINDER_END in
let LEAN_BINDER_TYPE_SET = set_of LEAN_BINDER_TYPE in

# names introduced by quantifiers, lambdas, let and match patterns
let lean_binders = fun toks =>
  let step = fun st t =>
    if !st.on then
      if in_set LEAN_BINDER_SET t then { on = true, depth = 0, typing = false, names = st.names }
      else st
    else if in_set LEAN_OPEN_SET t then
      { on = true, depth = st.depth + 1, typing = false, names = st.names }
    else if in_set LEAN_CLOSE_SET t then
      { on = true, depth = st.depth - 1, typing = false, names = st.names }
    else if st.depth <= 0 && in_set LEAN_BINDER_END_SET t then
      { on = false, depth = 0, typing = false, names = st.names }
    else if in_set LEAN_BINDER_TYPE_SET t then
      { on = true, depth = st.depth, typing = true, names = st.names }
    else if !st.typing && is_lean_name t && !(std.string.contains "." t)
      && !(in_set LEAN_BINDER_SET t) then
      { on = true, depth = st.depth, typing = false, names = st.names @ [t] }
    else st in
  (std.array.fold_left step { on = false, depth = 0, typing = false, names = [] } toks).names in

let lean_known_name = fun ctx binders t =>
  let local_t =
    if starts_with (ctx.namespace ++ ".") t
    then std.string.substring (len ctx.namespace + 1) (len t) t
    else t in
  let parts = std.string.split "." local_t in
  let head = std.array.first parts in
  if std.array.elem head binders || std.array.elem head ctx.values then true
  else if std.array.elem head ctx.type_names then
    std.array.length parts == 1
    || std.array.elem (std.array.at 1 parts) (ctx.members head)
  else in_set LEAN_INIT_SET head in

# names in a claim that nothing frozen declares
let lean_unknown_names = fun ctx toks =>
  let binders = lean_binders toks in
  let check = fun i =>
    let t = std.array.at i toks in
    if is_dot_name t then
      # `.Ctor` shorthand; after a closing bracket it is a projection
      let before = if i == 0 then "" else std.array.at (i - 1) toks in
      let ctor = std.array.first (std.string.split "." (std.string.substring 1 (len t) t)) in
      if in_set LEAN_CLOSE_SET before || std.array.elem ctor ctx.all_ctors
        || in_set LEAN_INIT_CTOR_SET ctor then [] else [t]
    else if !(is_lean_name t) || in_set LEAN_KEYWORD_SET t || in_set LEAN_BINDER_SET t then []
    else if i + 1 < std.array.length toks && std.array.at (i + 1) toks == ":="
      && std.array.elem t ctx.record_fields then []
    else if lean_known_name ctx binders t then []
    else [t] in
  uniq (std.array.flat_map check (std.array.range 0 (std.array.length toks))) in

# does the claim refer to this function (not merely bind a variable of that name)
# a name before `:=` is a field label, not a use
let lean_refers_to = fun ns claim name =>
  !(std.array.elem name claim.binders)
  && std.array.any (fun i =>
       let t = std.array.at i claim.toks in
       (t == name || t == "%{ns}.%{name}" || starts_with "%{name}." t)
       && !(i + 1 < std.array.length claim.toks && std.array.at (i + 1) claim.toks == ":="))
     (std.array.range 0 (std.array.length claim.toks)) in

let lean_frozen_violations = fun ls =>
  let types = ls.types in
  let records = opt "records" {} ls in
  let helpers = opt "helpers" [] ls in
  let examples = opt "examples" [] ls in
  let has_body = fun h => std.record.has_field "lean" h && !(is_blank h.lean) in
  let frozen = std.array.filter has_body helpers in
  let float_errors = fun what toks =>
    if std.array.any is_float_word toks || std.array.any is_decimal toks then
      ["SPEC_FLOAT: %{what} lean uses Float"]
    else [] in
  let helper_errors = std.array.flat_map (fun h =>
    if !(has_body h) then ["HELPER_UNFROZEN: helper '%{h.name}' has no lean body"]
    else
      let toks = lean_tokens h.lean in
      let defines = std.array.length toks > 1
        && std.array.at 0 toks == "def" && std.array.at 1 toks == h.name in
      let extra = std.array.filter (in_set LEAN_COMMAND_SET)
        (if std.array.length toks > 0
         then std.array.slice 1 (std.array.length toks) toks else []) in
      (if defines && extra == [] then []
       else ["HELPER_UNFROZEN: helper '%{h.name}' lean must be exactly one `def %{h.name}`"])
      @ float_errors "helper '%{h.name}'" toks) helpers in
  let ctx = {
    namespace = ls.namespace,
    values = std.array.map (fun f => f.name) ls.fns @ std.array.map (fun h => h.name) frozen,
    type_names = std.record.fields types @ std.record.fields records,
    members = fun n =>
      if std.record.has_field n types then type_ctors types n
      else std.record.fields (std.record.get n records) @ ["mk"],
    all_ctors = std.array.flat_map (type_ctors types) (std.record.fields types),
    record_fields = std.array.flat_map (fun n => std.record.fields (std.record.get n records))
      (std.record.fields records),
  } in
  let claim_errors = fun kind c =>
    let toks = lean_tokens c.lean in
    let commands = std.array.filter (in_set LEAN_COMMAND_SET) toks in
    if commands != [] then
      ["TYPE_SHAPE: %{kind} %{c.id}: lean must be one proposition, found '%{std.array.first commands}'"]
    else
    # a Float name is reported once, as SPEC_FLOAT
    let unknown = std.array.filter (fun t => !(is_float_word t)) (lean_unknown_names ctx toks) in
    float_errors "%{kind} %{c.id}" toks
    @ (if unknown == [] then []
       else ["HELPER_UNFROZEN: %{kind} %{c.id} uses '%{join "', '" unknown}', not a function, type, frozen helper or known Init name"]) in
  helper_errors
  @ std.array.flat_map (claim_errors "law") ls.laws
  @ std.array.flat_map (claim_errors "example") examples in

# ---------- lean_spec semantics (shape already clean) ----------
let lean_return_tags = fun types fn =>
  if fn.returns == "Bool" then ["true", "false"] else type_ctors types fn.returns in

let lean_expect_map_violations = fun ls =>
  let given = opt "expect_map" {} ls.corpus in
  let keys = std.record.fields given in
  if keys == [] then []
  else
    let results = uniq (std.array.flat_map (fun fn => type_ctors ls.types fn.returns) ls.fns) in
    let unknown = std.array.filter (fun k => !(std.array.elem k results)) keys in
    let missing = std.array.filter (fun r => !(std.array.elem r keys)) results in
    let same = repeated (std.array.map (fun k => std.record.get k given) keys) in
    (if unknown == [] then []
     else ["EXPECT_MAP_UNKNOWN: %{join ", " unknown} is not a result constructor"])
    @ (if missing == [] then []
       else ["EXPECT_MAP_PARTIAL: no entry for %{join ", " missing}"])
    @ (if same == [] then []
       else ["EXPECT_MAP_NOT_INJECTIVE: more than one constructor maps to %{join ", " same}"]) in

let lean_unreached_violations = fun ls =>
  let unreached = opt "unreached" {} ls.corpus in
  std.array.flat_map (fun name =>
    let matching = std.array.filter (fun f => f.name == name) ls.fns in
    if matching == [] then ["UNREACHED_UNKNOWN: unreached names no function '%{name}'"]
    else
      let tags = lean_return_tags ls.types (std.array.first matching) in
      std.array.flat_map (fun tag =>
        if std.array.elem tag tags then []
        else ["UNREACHED_UNKNOWN: '%{name}' cannot return '%{tag}'"])
        (std.record.fields (std.record.get name unreached)))
    (std.record.fields unreached) in

let lean_violations = fun ls steps =>
  if ls == null then [] else
  let shape_vs = lean_spec_shape_errors ls in
  if shape_vs != [] then shape_vs else
  let type_defs = ls.types in
  let record_defs = opt "records" {} ls in
  let helpers = opt "helpers" [] ls in
  let examples = opt "examples" [] ls in
  let prose = opt "prose_only" [] ls in
  let corpus = ls.corpus in
  let cyclic = cyclic_type_names type_defs record_defs in
  let cycle_vs = std.array.map (fun n =>
    "TYPE_RECURSIVE: type %{n} is self or mutually recursive") cyclic in
  let exprs = uniq (
    std.array.flat_map (fun fn => arg_types fn.args @ [fn.returns]) ls.fns
    @ all_schema_type_exprs type_defs record_defs) in
  let cls = std.array.map (classify_expr type_defs record_defs) exprs in
  let unquant = std.array.map (fun l => l.id) (std.array.filter (fun l =>
    !(std.string.is_match "^\\s*(∀|forall($|[\\s({\\[⦃]))" l.lean)) ls.laws) in
  let unreached = opt "unreached" {} corpus in
  let silent =
    std.array.map (fun x => x.id) (std.array.filter (fun x =>
      !(std.record.has_field "says" x) || !(is_sentence x.says)) (ls.laws @ examples @ prose))
    @ std.array.map (fun p => "%{p.id} why") (std.array.filter (fun p => !(is_sentence p.why)) prose)
    @ std.array.flat_map (fun f =>
        let reasons = std.record.get f unreached in
        std.array.map (fun tag => "unreached %{f}.%{tag}")
          (std.array.filter (fun tag => !(is_sentence (std.record.get tag reasons)))
            (std.record.fields reasons))) (std.record.fields unreached) in
  let claim_words = fun c =>
    let words = lean_tokens c.lean in
    { id = c.id, toks = words, binders = lean_binders words } in
  let example_claims = std.array.map claim_words examples in
  let bare = std.array.filter (fun fn =>
    !(std.array.any (fun c => lean_refers_to ls.namespace c fn.name) example_claims)) ls.fns in
  # an early refusal only: the shape of an example is the judge's to check
  let quantified = std.array.filter (fun c =>
    let words = std.array.filter (fun t => t != "(") c.toks in
    std.array.length words > 0
      && std.array.elem (std.array.first words) ["∀", "forall", "∃", "exists"]) example_claims in
  let aimless = std.array.filter (fun c =>
    !(std.array.any (fun fn => lean_refers_to ls.namespace c fn.name) ls.fns))
    (std.array.map claim_words ls.laws) in
  let total = if cyclic == [] then corpus_total ls else 0 in
  let cap = corpus.cap in
  let fn_names = std.array.map (fun f => f.name) ls.fns in
  let stray_ties = uniq (std.array.flat_map (fun t =>
    std.array.filter (fun f => !(std.array.elem f fn_names)) t.fns) ls.ties) in
  let tie_vs =
    (if std.array.length ls.ties == 0 then ["TIE_MISSING: lean_spec ties is empty"] else [])
    @ (if stray_ties == [] then []
       else ["TIE_MISSING: a tie names no function: %{join ", " stray_ties}"]) in
  let unowned = present [
    (if path_owned steps ls.repo_path then null else "SPEC_UNOWNED: no step path covers repo_path %{ls.repo_path}"),
    (if path_owned steps corpus.out then null else "SPEC_UNOWNED: no step path covers corpus.out %{corpus.out}"),
  ] @ std.array.flat_map (fun t =>
      if path_owned steps t.test then [] else
      ["SPEC_UNOWNED: no step path covers tie test %{t.test}"]) ls.ties in
  cycle_vs @ lean_name_violations ls
  @ lean_frozen_violations ls
  @ (if unquant == [] then []
     else ["LAW_UNQUANTIFIED: laws %{join ", " unquant} do not begin with a universal quantifier"])
  @ (if silent == [] then []
     else ["SAYS_MISSING: %{join ", " silent} has no sentence of two or more words"])
  @ std.array.map (fun c => "LAW_NO_FUNCTION: law %{c.id} mentions no function under test") aimless
  @ std.array.map (fun c => "EXAMPLE_SHAPE: example %{c.id} begins with a quantifier; an example is closed") quantified
  @ std.array.map (fun fn => "EXAMPLE_MISSING: function '%{fn.name}' appears in no example") bare
  @ present [
    (if std.array.elem 'float cls then "SPEC_FLOAT: a type uses float" else null),
    (if std.array.elem 'unknown cls then "TYPE_UNKNOWN: a function, helper or field names an unknown type" else null),
    (if total <= cap then null else "DOMAIN_TOO_LARGE: corpus size %{num total} exceeds cap %{num cap}"),
  ]
  @ lean_expect_map_violations ls
  @ lean_unreached_violations ls
  @ tie_vs @ unowned in

# ---------- lean_spec rendering (validated input only) ----------
let rec lean_type_name = fun t =>
  let inner = list_inner t in
  if inner == null then t
  else if list_inner inner == null then "List %{inner}"
  else "List (%{lean_type_name inner})" in
let render_ctor = fun cname cval =>
  if std.typeof cval == 'Record && std.array.length (std.record.fields cval) == 0 then "  | %{cname}"
  else
    let ps = std.array.map (fun f => "(%{f.field} : %{lean_type_name f.value})") (std.record.to_array cval) in
    "  | %{cname} %{join " " ps}" in
let LEAN_DERIVING = "  deriving DecidableEq, Repr, Inhabited" in
let render_inductive = fun name def =>
  let ctors = if std.typeof def == 'Array then std.array.map (fun c => "  | %{c}") def
    else std.array.map (fun e => render_ctor e.field e.value) (std.record.to_array def) in
  join "\n" (["inductive %{name} where"] @ ctors @ [LEAN_DERIVING]) in
let render_structure = fun name fields_rec =>
  join "\n" (["structure %{name} where"]
    @ std.array.map (fun e => "  %{e.field} : %{lean_type_name e.value}") (std.record.to_array fields_rec)
    @ [LEAN_DERIVING]) in
# declare each type after the types its fields use
let rec lean_type_order = fun types records done todo =>
  if todo == [] then done
  else
    let ready = std.array.filter (fun n =>
      std.array.all (fun d => std.array.elem d done) (direct_user_deps types records n)) todo in
    if ready == [] then done @ todo
    else lean_type_order types records (done @ ready)
      (std.array.filter (fun n => !(std.array.elem n ready)) todo) in
let lean_stem = fun repo_path =>
  let file = std.array.last (std.string.split "/" repo_path) in
  std.string.substring 0 (len file - 5) file in
let lean_dir = fun repo_path =>
  std.string.substring 0 (len repo_path - len (lean_stem repo_path) - 5) repo_path in
let lean_frozen_name = fun ls => "%{lean_stem ls.repo_path}_frozen.lean" in
let lean_judge_name = fun ls => "%{lean_stem ls.repo_path}.judge.json" in
let lean_indent = fun text =>
  join "\n" (std.array.map (fun l => if l == "" then "" else "  " ++ l)
    (std.string.split "\n" (std.string.trim text))) in
let lean_frozen = fun ls =>
  let types = ls.types in
  let records = opt "records" {} ls in
  let helpers = opt "helpers" [] ls in
  let order = lean_type_order types records []
    (std.record.fields types @ std.record.fields records) in
  let type_blocks = std.array.map (fun n =>
    if std.record.has_field n types then render_inductive n (std.record.get n types)
    else render_structure n (std.record.get n records)) order in
  let signatures = join "\n" (std.array.map (fun fn =>
    let args = std.array.map (fun a => "(%{a.name} : %{lean_type_name a.type})") fn.args in
    "abbrev Sig_%{fn.name} : Type :=\n  %{join " → " args} → %{lean_type_name fn.returns}") ls.fns) in
  let binders = join " " (std.array.map (fun fn => "(%{fn.name} : Sig_%{fn.name})") ls.fns) in
  let claim = fun prefix c =>
    "def %{prefix}_%{c.name} %{binders} : Prop :=\n%{lean_indent c.lean}" in
  join "\n\n" (
    [ join "\n" [
        "-- Rendered from the goal pack lean_spec. A writer never edits this file.",
        "set_option autoImplicit false",
        "set_option linter.unusedVariables false",
      ],
      "namespace %{ls.namespace}" ]
    @ type_blocks
    @ [signatures]
    @ std.array.map (fun h => std.string.trim h.lean) helpers
    @ std.array.map (claim "Law") ls.laws
    @ std.array.map (claim "Example") (opt "examples" [] ls)
    @ ["end %{ls.namespace}"]) ++ "\n" in
let lean_judge_json = fun ls =>
  let pin = if std.record.has_field "sha256" ls.corpus
    then { corpus_sha256 = ls.corpus.sha256 } else {} in
  let names = fun xs => std.array.map (fun x => x.name) xs in
  let data = {
    spec = ls.repo_path,
    # what the frozen module may declare; the judge refuses anything else
    namespace = ls.namespace,
    types = std.record.fields ls.types,
    records = std.record.fields (opt "records" {} ls),
    helpers = names (opt "helpers" [] ls),
    functions = names ls.fns,
    laws = names ls.laws,
    examples = names (opt "examples" [] ls),
    list_max = ls.corpus.list_max,
    nat_max = opt "nat_max" 0 ls.corpus,
    cap = ls.corpus.cap,
    expect_map = opt "expect_map" {} ls.corpus,
    unreached = opt "unreached" {} ls.corpus,
  } in
  std.serialize 'Json (data & pin) ++ "\n" in

let type_spec_line = fun name def =>
  if std.typeof def == 'Array then "- `%{name}`: %{join ", " def}"
  else
    let ctors = std.array.map (fun e =>
      if std.record.fields e.value == [] then e.field
      else
        let ps = std.array.map (fun f => "%{f.field}: %{f.value}") (std.record.to_array e.value) in
        "%{e.field}(%{join ", " ps})") (std.record.to_array def) in
    "- `%{name}`: %{join ", " ctors}" in
let record_spec_line = fun name def =>
  let ps = std.array.map (fun e => "%{e.field}: %{e.value}") (std.record.to_array def) in
  "- `%{name}` record: %{join ", " ps}" in
let spec_signature = fun s =>
  "`%{s.name}`(%{join ", " (std.array.map (fun a => "%{a.name}: %{a.type}") s.args)}): %{s.returns}" in
let spec_fence = fun text =>
  "  ```lean\n%{lean_indent text}\n  ```" in
# a swapped mapping must be visible to a reader, not only in the data file
let spec_expect_map = fun mapping =>
  if std.record.fields mapping == [] then
    ["- Corpus strings (`expect_map`): none; each result is written as its constructor name"]
  else
    ["- Corpus strings (`expect_map`):", "", "  ```text"]
    @ std.array.map (fun k => "  %{k} -> %{std.serialize 'Json (std.record.get k mapping)}")
      (std.record.fields mapping)
    @ ["  ```"] in
# each sentence with its Lean text under it
let spec_pair = fun c => "- **%{c.id}** %{c.name}: %{c.says}\n\n%{spec_fence c.lean}\n" in
let lean_spec_section = fun slug ls =>
  let records = opt "records" {} ls in
  let helpers = opt "helpers" [] ls in
  let prose = opt "prose_only" [] ls in
  let unreached = opt "unreached" {} ls.corpus in
  let dir = lean_dir ls.repo_path in
  let pin = if std.record.has_field "sha256" ls.corpus then "`%{ls.corpus.sha256}`"
    else "none; the judge refuses until one is recorded" in
  join "\n" ([
    "## Lean spec",
    "",
    "- Spec (writer): `%{ls.repo_path}`",
    "- Frozen (rendered): `%{dir}%{lean_frozen_name ls}`, from `lean/%{slug}/%{lean_frozen_name ls}`",
    "- Judge data (rendered): `%{dir}%{lean_judge_name ls}`, from `lean/%{slug}/%{lean_judge_name ls}`",
    "- Namespace: `%{ls.namespace}`",
    "- Corpus cap: %{num ls.corpus.cap}; computed total: %{num (corpus_total ls)}",
    "- Output: `%{ls.corpus.out}`",
    "- Corpus pin: %{pin}",
  ]
  @ spec_expect_map (opt "expect_map" {} ls.corpus)
  @ [
    "",
    "### Types",
  ]
  @ std.array.map (fun n => type_spec_line n (std.record.get n ls.types)) (std.record.fields ls.types)
  @ (if std.record.fields records == [] then []
     else ["", "### Records"]
       @ std.array.map (fun n => record_spec_line n (std.record.get n records)) (std.record.fields records))
  @ (if helpers == [] then []
     else ["", "### Frozen helpers"]
       @ std.array.map (fun h => "- `%{h.name}`\n\n%{spec_fence h.lean}\n") helpers)
  @ ["", "### Functions"]
  @ std.array.map (fun fn => "- %{spec_signature fn}") ls.fns
  @ ["", "### Laws"]
  @ std.array.map spec_pair ls.laws
  @ ["### Examples"]
  @ std.array.map spec_pair (opt "examples" [] ls)
  @ ["### Not machine-checked"]
  @ (if prose == [] then ["- none"]
     else std.array.map (fun p => "- **%{p.id}** %{p.says} (not formalized: %{p.why})") prose)
  @ (if std.record.fields unreached == [] then []
     else ["", "### Unreached outputs"]
       @ std.array.flat_map (fun f =>
           let tags = std.record.get f unreached in
           std.array.map (fun t => "- `%{f}` never returns `%{t}`: %{std.record.get t tags}")
             (std.record.fields tags)) (std.record.fields unreached))
  @ ["", "### Ties"]
  @ std.array.map (fun t => "- %{t.impl} `%{t.test}`") ls.ties
  @ [""]) in
let lean_rubric_rows = [
  { id = "L1", pass = "QA reads every sentence beside its Lean text, records agree or disagree for each pair, and every pair agrees", fail = "any pair disagrees or has no record" },
  { id = "L2", pass = "the committed corpus equals the regenerated one", fail = "corpus drift or manifest mismatch" },
  { id = "L3", pass = "every tie runs the full corpus with zero skips", fail = "a tie skips cases or is missing" },
] in
let lean_has_repo_path = fun ls =>
  std.typeof ls == 'Record && std.record.has_field "repo_path" ls
    && shape_repo_path "lean_spec.repo_path" ls.repo_path == [] in
# The judge trusts the committed frozen module and data file, so a writer who
# edits them with the corpus passes it. Only this comparison catches that. A
# first corpus exists after the pack is locked, so its pin may be added by hand,
# and only with the approval its review records.
let lean_render_match = fun product slug ls =>
  let dir = lean_dir ls.repo_path in
  "the committed %{dir}%{lean_frozen_name ls} is byte-identical to its render; the committed %{dir}%{lean_judge_name ls} is byte-identical to its render, except that where the render has no corpus_sha256 the committed file may add that one entry, equal to the hash approved in the recorded first-corpus review (renders: foundry/%{product}/lean/%{slug}/; review note: foundry/%{product}/evidence/%{slug}/)" in
let LEAN_RENDER_FAIL = "a pin that differs from a rendered pin, any other difference, or no recorded approval" in
let lean_render_row = fun product slug ls =>
  { id = "L4", pass = lean_render_match product slug ls, fail = LEAN_RENDER_FAIL } in
let lean_fence_extra = fun product slug ls =>
  if !(lean_has_repo_path ls) then
    "LEAN: lean_spec shape invalid; fix TYPE_SHAPE before export."
  else
    "LEAN: judge passes %{ls.repo_path} with %{lean_frozen_name ls}; corpus matches its pin; ties green; %{lean_render_match product slug ls}. Fails: %{LEAN_RENDER_FAIL}." in

# ---------- field contracts (survive every merge, any priority) ----------
let FenceCap = std.contract.custom (fun _label v =>
  if std.typeof v != 'Number then 'Error { message = "FENCE_CAP_WEAKENED: fence_max must be a number" }
  else if v <= LAW_FENCE_MAX then 'Ok v
  else 'Error { message = "FENCE_CAP_WEAKENED: fence_max %{num v} exceeds the law cap %{num LAW_FENCE_MAX}" }) in

let Standing = std.contract.custom (fun _label v =>
  let ids = std.array.map (fun r => r.id) v in
  let missing = std.array.filter (fun s => !(std.array.elem s ids)) LAW_STANDING in
  if missing == [] then 'Ok v
  else 'Error { message = "STANDING_WEAKENED: standing rows missing %{join ", " missing}" }) in

let PhraseFloor = std.contract.custom (fun _label v =>
  let missing = std.array.filter (fun s => !(std.array.elem s v)) LAW_FORBIDDEN_PHRASES in
  if missing == [] then 'Ok v
  else 'Error { message = "PHRASES_WEAKENED: forbidden_phrases dropped %{join ", " missing}" }) in

# Layered additive lists never lose an upper layer. The upper layer declares
# its items once and binds this contract to the same field it sets; field
# contracts survive every later merge, including `| priority 10` and `| force`,
# so a downstream layer can add items but can never silently drop one.
# Overlay: let rules = ["..."] in { org_forbidden | law.list_floor rules = rules }
let ListFloor = fun required =>
  std.contract.custom (fun _label v =>
    if std.typeof v != 'Array then
      'Error { message = "LAYER_WEAKENED: expected an array of strings" }
    else
      let vals = std.array.map (fun x => std.to_string x) v in
      let missing = std.array.filter (fun s => !(std.array.elem s vals)) required in
      if missing == [] then 'Ok v
      else 'Error { message = "LAYER_WEAKENED: final list dropped upper-layer entries: %{join ", " missing}" }) in

# Names that become path segments: product, slug, role. An empty or odd name
# would turn schema/<slug>/ into schema/ and widen every later rename or delete.
let Ident = std.contract.custom (fun _label v =>
  if std.typeof v == 'String && std.string.is_match "^[a-z0-9][a-z0-9-]{0,63}$" v then 'Ok v
  else 'Error { message = "IDENT_INVALID: '%{std.to_string v}' is not a lower-case identifier ([a-z0-9][a-z0-9-]*)" }) in

let Step = {
  id | String,
  title | String,
  role | String | Ident,
  paths | Array String | default = [],
  pass | String,
  fail | String,
  depends_on | Array String | default = [],
} in

# ---------- whole-pack contract: reports every violation at once ----------
let PackValid = std.contract.custom (fun _label v =>
  let fence = v.fence_text in
  let ids = std.array.map (fun s => s.id) v.steps in
  let dup_ids = uniq (std.array.filter
    (fun i => std.array.length (std.array.filter (fun j => j == i) ids) > 1) ids) in
  let bad_ids = uniq (std.array.filter
    (fun i => !(std.string.is_match "^G[0-9]+[a-z]?$" i)) ids) in
  let undeclared = uniq (std.array.filter (fun r => !(std.array.elem r v.roles))
    (std.array.map (fun s => s.role) v.steps)) in
  let claims = std.array.flat_map
    (fun s => std.array.map (fun p => { step = s.id, role = s.role, path = p }) s.paths) v.steps in
  let n = std.array.length claims in
  let overlaps = std.array.flat_map (fun i =>
      std.array.flat_map (fun j =>
          let a = std.array.at i claims in
          let b = std.array.at j claims in
          if j > i && a.role != b.role && paths_collide a.path b.path
          then ["OWNER_OVERLAP: %{a.step} (%{a.role}) %{a.path} collides with %{b.step} (%{b.role}) %{b.path}"]
          else [])
        (std.array.range 0 n))
    (std.array.range 0 n) in
  let seat_texts = fun s => present [
    (if std.record.has_field "role" s then s.role else null),
    (if std.record.has_field "pane_id" s then s.pane_id else null),
    (if std.record.has_field "tab_id" s then s.tab_id else null),
    (if std.record.has_field "harness" s then s.harness else null),
    (if std.record.has_field "model" s then s.model else null),
    (if std.record.has_field "seat_label" s then s.seat_label else null),
    (if std.record.has_field "workspace" s then s.workspace else null),
    (if std.record.has_field "captured" s then s.captured else null),
  ] in
  let fact_bad = fun x =>
    if std.typeof x != 'String then false else
    !(no_line_break x) || !(no_code_fence x) || !(no_format x) || !(no_ignorable x)
    || holds_comment x || !(no_wikilink_opener x) in
  let raw_facts = [v.facts.occupancy, v.facts.workspace, v.facts.captured]
    @ std.array.flat_map seat_texts v.facts.seats in
  let bad_facts = std.array.filter fact_bad raw_facts in
  let fence_norm = norm_ws fence in
  let vs = present [
      (if len fence > v.fence_max
       then "FENCE_OVER_CAP: goal fence is %{num (len fence)} chars (cap %{num v.fence_max})" else null),
      (if std.string.is_match "^(?:[\\x{20}-\\x{7e}]|\\n)*$" fence then null
       else if std.string.is_match "^[\\x{00}-\\x{7F}]*$" fence
       then "FENCE_CONTROL: goal fence holds an ASCII control character"
       else "FENCE_NON_ASCII: goal fence holds a non-ASCII character"),
      (if std.array.length bad_facts == 0 then null
       else "FACTS_INVALID: seat or recon text contains a newline, triple backtick, or wikilink opener"),
    ]
    @ std.array.flat_map
        (fun p => if std.string.contains (norm_ws p) fence_norm
                  then ["FENCE_FORBIDDEN: goal fence contains '%{p}'"] else [])
        v.forbidden_phrases
    @ std.array.map (fun i => "STEP_ID_DUP: step id %{i} appears more than once") dup_ids
    @ std.array.map (fun i => "STEP_ID_INVALID: step id '%{i}' does not match ^G[0-9]+[a-z]?$") bad_ids
    @ std.array.map (fun r => "OWNER_ROLE_UNDECLARED: role %{r} owns a step but is not in roles") undeclared
    @ overlaps
    @ (if v.bridle != null then bridle_violations v.bridle v.roles v.steps v.facts v.secret_paths_all v.forbidden_typed_all else [])
    @ (if v.lean_spec != null then lean_violations v.lean_spec v.steps else []) in
  if vs == [] then 'Ok v
  else 'Error {
    message = "PACK_INVALID: %{num (std.array.length vs)} violation(s)",
    notes = vs,
  }) in

{
  # ---------- helper exports (public, for overlays and pack intents) ----------
  # Bind to any additive list an upper layer sets:
  #   let rules = ["..."] in { org_forbidden | law.list_floor rules = rules }
  list_floor = ListFloor,
  compute_corpus_total = corpus_total,

  # ---------- law knobs: caps tighten only, rows and phrases only grow ----------
  fence_max | FenceCap | default = LAW_FENCE_MAX,
  forbidden_phrases | Array String | PhraseFloor | default = LAW_FORBIDDEN_PHRASES,
  standing | Array { id | String, task | String, pass | String, fail | String } | Standing
    | default = [
      { id = "S1", task = "QA grades every lane that wrote, same turn as READY",
        pass = "QA evidence filed same turn as READY", fail = "QA late or self-grading" },
      { id = "S2", task = "touched Markdown gets YAML frontmatter and resolving wikilinks inside the step",
        pass = "All touched Markdown has valid YAML and resolving wikilinks", fail = "Missing YAML or dangling link" },
      { id = "S3", task = "every finished todo ticked or blocker named",
        pass = "All completed todos ticked or blocker named", fail = "Unticked finished work" },
      { id = "S4", task = "one ready PR per step; merged only after green CI and QA clear",
        pass = "Merged only after green CI and exact-head clear", fail = "Merged on red CI or unverified head" },
    ],
  # Additive lists are per-layer: the law floor, the org overlay, and the pack
  # intent each own a field the law concatenates. `forbidden` is floor-guarded
  # by the law; an overlay guards its own list with `list_floor` (see below).
  forbidden | Array String | ListFloor LAW_FORBIDDEN | default = LAW_FORBIDDEN,
  org_forbidden | Array String | default = [],
  pack_forbidden | Array String | default = [],

  # ---------- product knobs (default: any overlay may set them) ----------
  hub_case | [| 'lower, 'upper |] | default = 'lower,
  doc_owner | String | default = "pm",
  build_rule | String | default = "build on the build host named in the SPEC; never on the cockpit host",
  merge_rule | String | default = "writers never merge; merge only after green CI and exact-head clear",
  date | String | default = "1970-01-01",
  layout | [| 'flat, 'nested |] | default = 'flat,
  status | [| 'awaiting-approval, 'pinged, 'execution-authorized, 'done |] | default = 'awaiting-approval,

  # ---------- pack intent (no defaults: the pack must say these) ----------
  product | String | Ident,
  slug | String | Ident,
  title | String,
  roles | Array Ident,
  steps | Array Step,
  review_body | String,
  spec_body | String,
  # Optional Lean spec record (null keeps G0 render bytes unchanged).
  lean_spec | default = null,
  bridle | default = null,
  secret_paths | Array String | ListFloor LAW_SECRET_PATHS | default = LAW_SECRET_PATHS,
  org_secret_paths | Array String | default = [],
  pack_secret_paths | Array String | default = [],
  forbidden_typed | Array String | ListFloor LAW_FORBIDDEN_TYPED | default = LAW_FORBIDDEN_TYPED,
  org_forbidden_typed | Array String | default = [],
  pack_forbidden_typed | Array String | default = [],
  # Live seat facts, supplied by `materialize.nu --facts` through a temporary
  # wrapper. The default keeps intents without facts byte-identical.
  facts | {
    occupancy | String | default = "unverified",
    workspace | String | default = "",
    captured | String | default = "",
    seats | Array Dyn | default = [],
  } | default = { occupancy = "unverified", workspace = "", captured = "", seats = [] },

  # ---------- derived ----------
  writers = uniq (std.array.map (fun s => s.role) steps),
  facts_norm = fun f => {
    occupancy = if std.record.has_field "occupancy" f then f.occupancy else "unverified",
    workspace = if std.record.has_field "workspace" f then f.workspace else "",
    captured = if std.record.has_field "captured" f then f.captured else "",
    seats = if std.record.has_field "seats" f then f.seats else [],
  },
  active_seats = fun f =>
    let nf = facts_norm f in
    std.array.filter (fun s =>
      std.record.has_field "role" s && std.array.elem s.role roles) nf.seats,
  seat_writes = fun s =>
    if std.record.has_field "writes" s then s.writes else std.array.elem s.role writers,
  seat_idle = fun s =>
    if std.record.has_field "idle_is_fail" s then s.idle_is_fail else true,
  forbidden_all = uniq (forbidden @ org_forbidden @ pack_forbidden),
  secret_paths_all = uniq (secret_paths @ org_secret_paths @ pack_secret_paths),
  forbidden_typed_all = uniq (forbidden_typed @ org_forbidden_typed @ pack_forbidden_typed),
  p_rel = "foundry/%{product}",
  hub_stem = if hub_case == 'upper then std.string.uppercase slug else slug,
  doc_rel = fun dir upper =>
    let stem = "%{upper}-%{slug}" in
    if layout == 'nested then "%{dir}/%{stem}" else "%{stem}",
  link_rel = fun dir upper => "%{p_rel}/%{doc_rel dir upper}",
  file_rel = fun dir upper => "%{doc_rel dir upper}.md",
  wl = {
    hub = "%{p_rel}/%{hub_stem}",
    review = link_rel "reviews" "REVIEW",
    spec = link_rel "specs" "SPEC",
    checklist = link_rel "checklists" "CHECKLIST",
    rubric = link_rel "rubrics" "RUBRIC",
    goal = link_rel "goals" "GOAL",
    status = "%{p_rel}/STATUS",
    goal_schema = "%{p_rel}/schema/%{slug}/goal.schema.json",
    goal_instance = "%{p_rel}/schema/%{slug}/goal.instance.json",
  },
  link = fun t => "[[%{t}]]",
  seat_desc = fun s =>
    let pane = if std.record.has_field "pane_id" s then s.pane_id else "" in
    let tab = if std.record.has_field "tab_id" s then s.tab_id else "" in
    let harness = if std.record.has_field "harness" s then s.harness else "" in
    let model = if std.record.has_field "model" s then s.model else "" in
    let writes = seat_writes s in
    let idle = seat_idle s in
    let loc = if pane != "" then pane else tab in
    let loc_s = if loc == "" then "" else " %{loc}" in
    let harness_s = if harness == "" then "" else " %{harness}" in
    let model_s = if model == "" then "" else " %{model}" in
    "%{s.role}%{loc_s}%{harness_s}%{model_s} writes=%{if writes then "yes" else "no"} idle=%{if idle then "fail" else "ok"}",
  seats_text_for = fun fx =>
    let active = active_seats fx in
    if std.array.length active == 0
    then "%{join ", " roles}; idle is fail"
    else join "; " (std.array.map seat_desc active),
  seats_text = seats_text_for facts,

  fence_text_for = fun fx =>
    let core = [
      "You are PM looping %{product} %{slug}. You write no product code.",
      "",
      "Read after compact, in order: the product repo AGENTS.md, %{link wl.spec}, %{link wl.goal}, %{link wl.checklist}, %{link wl.rubric}, %{link wl.review}, %{link wl.status}.",
      "",
      "DONE only when %{link wl.checklist} %{join ", " (std.array.map (fun s => s.id) steps)} and %{join ", " (std.array.map (fun r => r.id) standing)} pass under %{link wl.rubric}. Paging a seat is not done.",
      "",
      "SQUAD: %{join "; " (std.array.map (fun s => "%{s.id} %{s.role}: %{s.title}") steps)}.",
      "SEATS: %{seats_text_for fx}.",
      "HOSTS: %{build_rule}.",
      "MERGE: %{merge_rule}.",
      "FORBIDDEN: %{join "; " forbidden_all}.",
    ] in
    let tail = if lean_spec != null then ["", lean_fence_extra product slug lean_spec] else [] in
    join "\n" (core @ tail),

  fence_text = fence_text_for facts,

  fm = fun r =>
    let tags = join "\n" (std.array.map (fun t => "  - %{t}") r.tags) in
    let refs = if r.refs == [] then ""
      else "cross_refs:\n" ++ join "\n" (std.array.map (fun t => "  - \"%{link t}\"") r.refs) ++ "\n" in
    let extra = join "" (std.array.map (fun kv => "%{kv.k}: \"%{kv.v}\"\n") r.extra) in
    "---\ntitle: \"%{r.title}\"\ntype: %{r.type}\nstatus: %{r.status}\ndomain: foundry\ncreated: \"%{date}\"\nupdated: \"%{date}\"\nowner: %{doc_owner}\n%{extra}%{refs}tags:\n%{tags}\n---\n\n",

  mkdoc = fun kind body xrefs => {
    title = "%{kind} - %{product} %{slug}",
    content = fm {
        title = "%{kind} - %{product} %{slug}", type = "foundry-doc", status = "spec-locked",
        extra = [{ k = "parent", v = link wl.hub }, { k = "schema", v = link wl.goal_schema }],
        refs = xrefs, tags = [product, slug, std.string.lowercase kind],
      } ++ "# %{kind}-%{slug}\n\n" ++ body ++ "\n",
  },

  checklist_body = join "\n" (
    std.array.flat_map (fun s => ["## %{s.id}", "- [ ] %{s.id} %{s.title} (%{s.role})", ""]) steps
    @ ["## Standing (every step)"]
    @ std.array.map (fun r => "- [ ] %{r.id} %{r.task}") standing),

  rubric_body_base = join "\n" (
    ["| ID | Pass when | Fail when |", "|---|---|---|"]
    @ std.array.map (fun s => "| %{s.id} | %{s.pass} | %{s.fail} |") steps
    @ std.array.map (fun r => "| %{r.id} | %{r.pass} | %{r.fail} |") standing),
  rubric_body = if lean_spec == null then rubric_body_base else
    rubric_body_base ++ "\n" ++ join "\n" (std.array.map (fun r =>
      "| %{r.id} | %{r.pass} | %{r.fail} |")
      (lean_rubric_rows
        @ (if lean_has_repo_path lean_spec then [lean_render_row product slug lean_spec] else []))),

  wiki_vals = {
      hub = link wl.hub, review = link wl.review, spec = link wl.spec, checklist = link wl.checklist,
      rubric = link wl.rubric, goal = link wl.goal, status = link wl.status,
    }
    & std.record.from_array (std.array.map
        (fun w => { field = "brief_%{w}", value = link "%{p_rel}/briefs/%{slug}-%{w}" }) writers),

  schema_id = fun name => "https://hedronite.local/%{product}/schema/%{slug}/%{name}",

  json = fun v => std.serialize 'Json v ++ "\n",

  # Record fields are recursive: `x = x` inside a record literal refers to itself,
  # so outer values are bound with `let` before they are copied into a literal.
  view_for = fun fx =>
    let nf = facts_norm fx in
    let ft = fence_text_for nf in let fm = fence_max in let fp = forbidden_phrases in
    let st = steps in let ro = roles in
    let ls0 = lean_spec in
    let br0 = bridle in
    let spa = secret_paths_all in
    let fta = forbidden_typed_all in
    { fence_text = ft, fence_max = fm, forbidden_phrases = fp, steps = st, roles = ro, facts = nf,
      lean_spec = ls0, bridle = br0, secret_paths_all = spa, forbidden_typed_all = fta },
  view = view_for facts,

  # ---------- the export (interface proto-ncl-pack/v0) ----------
  # `render_with_facts` lets materialize.nu re-render a pack after merging a
  # facts record, without changing the user's pack.ncl expression.
  render_with_facts = fun fx =>
    let nf = facts_norm fx in
    let checked = view_for nf | PackValid in
    let f = fun rel body => { path = "%{p_rel}/%{rel}", content = body, create_only = false } in
    let the_product = product in
    let the_slug = slug in
    let the_status = std.string.from_enum status in
    let the_standing = standing in
    let spec_lean_extra = if checked.lean_spec != null then "\n\n" ++ lean_spec_section slug checked.lean_spec else "" in
    {
      interface = "proto-ncl-pack/v0",
      product = the_product,
      slug = the_slug,
      fence = { chars = len checked.fence_text, cap = checked.fence_max },
      roles = checked.roles,
      owners = std.array.map (fun s => { step = s.id, role = s.role, paths = s.paths }) checked.steps,
      files = [
        { path = "%{p_rel}/STATUS.md", create_only = true,
          content = fm { title = "STATUS - %{product}", type = "living", status = "in-progress",
                         extra = [], refs = [], tags = [product, "status"] }
                    ++ "# STATUS - %{product}\n\nPack `%{slug}` filed %{date} (`%{the_status}`).\n" },
        f "%{hub_stem}.md" (
          fm { title = "%{product} %{slug} pack hub", type = "foundry-doc", status = the_status,
               extra = [{ k = "parent", v = link wl.status }, { k = "schema", v = link wl.goal_schema },
                        { k = "instance", v = link wl.goal_instance }],
               refs = [wl.review, wl.spec, wl.checklist, wl.rubric, wl.goal, wl.status],
               tags = [product, slug, "hub"] }
          ++ "# %{title}\n\n"
          ++ join "\n" [ "- Review: %{link wl.review}", "- Spec: %{link wl.spec}", "- Checklist: %{link wl.checklist}",
                         "- Rubric: %{link wl.rubric}", "- Goal: %{link wl.goal}", "- Status: %{link wl.status}" ]
          ++ "\n"),
        f (file_rel "reviews" "REVIEW") (mkdoc "REVIEW" review_body [wl.spec, wl.checklist, wl.rubric, wl.goal]).content,
        f (file_rel "specs" "SPEC") (mkdoc "SPEC" (spec_body ++ spec_lean_extra ++ "\n\n## File owners\n\n"
            ++ join "\n" (std.array.map (fun s => "- %{s.id} (%{s.role}): %{if s.paths == [] then "no files" else join ", " (std.array.map (fun p => "`%{p}`") s.paths)}") steps))
          [wl.review, wl.checklist, wl.rubric, wl.goal]).content,
        f (file_rel "checklists" "CHECKLIST") (mkdoc "CHECKLIST" checklist_body [wl.spec, wl.rubric, wl.goal, wl.review]).content,
        f (file_rel "rubrics" "RUBRIC") (mkdoc "RUBRIC" rubric_body
            [wl.checklist, wl.spec, wl.goal, wl.review]).content,
        f (file_rel "goals" "GOAL") (mkdoc "GOAL"
            ("## Authorized goal text\n\n```\n%{checked.fence_text}\n```\n\nGoal text: %{num (len checked.fence_text)} characters (cap %{num checked.fence_max}).")
            [wl.spec, wl.checklist, wl.rubric, wl.review, wl.hub, wl.status]).content,
        f "schema/%{slug}/wiki.schema.json" (json {
          "$schema" = "https://json-schema.org/draft/2020-12/schema",
          "$id" = schema_id "wiki.schema.json",
          title = "Wiki-link refs for %{product} %{slug}",
          type = "object",
          additionalProperties = false,
          required = std.record.fields wiki_vals,
          properties = std.record.map (fun _k v => { const = v }) wiki_vals,
        }),
        (let goal_schema_props = {
            id = { type = "string" }, version = { type = "string" },
            status = { enum = ["awaiting-approval", "pinged", "execution-authorized", "done"] },
            wiki = { "$ref" = "./wiki.schema.json" }, squad = { type = "object" },
            sequence = { type = "array" },
            standing = { type = "array", items = { type = "string" } },
            forbidden = { type = "array", items = { type = "string" } },
          } in
          let goal_schema_props2 = if bridle == null then goal_schema_props else
            goal_schema_props & { bridle = { type = "object" } } in
          f "schema/%{slug}/goal.schema.json" (json {
          "$schema" = "https://json-schema.org/draft/2020-12/schema",
          "$id" = schema_id "goal.schema.json",
          title = "Goal pack schema for %{product} %{slug}",
          type = "object",
          required = ["id", "version", "status", "wiki", "squad", "sequence", "standing", "forbidden"],
          properties = goal_schema_props2,
        })),
        (let goal_instance_core = {
          "$schema" = "./goal.schema.json",
          id = "%{std.string.uppercase product}-%{std.string.uppercase slug}-GOAL",
          version = "1.0.0",
          status = the_status,
          wiki = wiki_vals,
          squad = {
            recon = nf.occupancy, workspace = nf.workspace, captured = nf.captured,
            idle_is_fail = true,
            seats = if std.array.length (active_seats nf) == 0 then
              std.array.map (fun r => { role = r, writes = std.array.elem r writers, idle_is_fail = true }) roles
            else
              std.array.map (fun s => {
                role = s.role,
                pane_id = if std.record.has_field "pane_id" s then s.pane_id else "",
                tab_id = if std.record.has_field "tab_id" s then s.tab_id else "",
                harness = if std.record.has_field "harness" s then s.harness else "",
                model = if std.record.has_field "model" s then s.model else "",
                writes = seat_writes s,
                idle_is_fail = seat_idle s,
              }) (active_seats nf),
          },
          sequence = std.array.map (fun s => { step = s.id, ids = [s.id], owner = s.role, depends_on = s.depends_on }) steps,
          standing = std.array.map (fun r => r.id) the_standing,
          forbidden = forbidden_all,
        } in
        let goal_instance_doc = if checked.bridle == null then goal_instance_core else
          goal_instance_core & {
            bridle = bridle_compile checked.bridle checked.roles checked.steps fx secret_paths_all forbidden_typed_all,
          } in
        f "schema/%{slug}/goal.instance.json" (json goal_instance_doc)),
        f "schema/%{slug}/README.md" (
          fm { title = "Schema README - %{product} %{slug}", type = "foundry-doc", status = "spec-locked",
               extra = [{ k = "parent", v = link wl.hub }], refs = [wl.goal, wl.spec],
               tags = [product, slug, "schema"] }
          ++ "# Schema graph - %{product} %{slug}\n\n- `goal.instance.json` -> `goal.schema.json` -> `wiki.schema.json`\n"),
      ]
      @ std.array.map (fun w =>
          f "briefs/%{slug}-%{w}.md" (
            fm { title = "Brief - %{product} %{slug} (%{w})", type = "foundry-doc", status = "spec-locked",
                 extra = [{ k = "parent", v = link wl.hub }, { k = "schema", v = link wl.goal_schema }],
                 refs = [wl.spec, wl.checklist, wl.rubric, wl.goal], tags = [product, slug, "brief", w] }
            ++ "# Brief - %{w} (%{product}/%{slug})\n\nDark until PM pages. Read %{link wl.spec}, %{link wl.checklist}, and %{link wl.rubric}.\n"))
        writers
      @ (if checked.lean_spec != null then [
        f "lean/%{the_slug}/%{lean_frozen_name checked.lean_spec}" (lean_frozen checked.lean_spec),
        f "lean/%{the_slug}/%{lean_judge_name checked.lean_spec}" (lean_judge_json checked.lean_spec),
      ] else []),
    },
  out =
    let rwf = render_with_facts in
    let r = rwf facts in
    r & {
      render_with_facts | not_exported = rwf,
      with_facts | not_exported = fun fx => rwf fx,
    },
}
