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
let lean_type_name = fun t =>
  let rec go = fun s =>
    if list_inner s != null then "List " ++ go (list_inner s) else s in
  go t in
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
let strings_only = fun arr =>
  std.array.length (std.array.filter (fun c => (std.typeof c == 'String)) arr) == std.array.length arr in
let shape_err = fun path detail => "TYPE_SHAPE: %{path}: %{detail}" in
let shape_is_int = fun v =>
  if std.typeof v != 'Number then false
  else if std.string.is_match "\\." (std.string.from_number v) then false
  else true in
let shape_string = fun path v =>
  if std.typeof v == 'String then [] else [shape_err path "expected string"] in
let shape_record = fun path v =>
  if std.typeof v == 'Record then [] else [shape_err path "expected record"] in
let shape_array = fun path v =>
  if std.typeof v == 'Array then [] else [shape_err path "expected array"] in
let shape_array_items = fun path arr item_fn =>
  if std.typeof arr != 'Array then [shape_err path "expected array"]
  else std.array.flat_map (fun i => item_fn i (std.array.at i arr))
    (std.array.range 0 (std.array.length arr)) in
let shape_int_range = fun path v lo hi =>
  if !shape_is_int v then [shape_err path "expected integer"]
  else if v < lo || v > hi then [shape_err path "integer must be between %{num lo} and %{num hi}"]
  else [] in
let shape_string_map = fun path map_r =>
  if std.typeof map_r != 'Record then [shape_err path "expected record"]
  else std.array.flat_map (fun e =>
      shape_string "%{path}.%{e.field}" e.value) (std.record.to_array map_r) in
let shape_arg = fun path a =>
  shape_record path a
  @ (if std.typeof a == 'Record then
      (if std.record.has_field "name" a then shape_string "%{path}.name" a.name
       else [shape_err path "missing required field name"])
      @ (if std.record.has_field "type" a then shape_string "%{path}.type" a.type
         else [shape_err path "missing required field type"])
    else []) in
let shape_type_def = fun path def =>
  if std.typeof def == 'Array then
    if std.array.length def == 0 then [shape_err path "enum must be a non-empty string array"]
    else if strings_only def then [] else [shape_err path "enum constructors must be strings"]
  else if std.typeof def == 'Record then
    let ctors = std.record.to_array def in
    if ctors == [] then [shape_err path "payload type must be a non-empty constructor record"]
    else std.array.flat_map (fun e =>
      let cp = "%{path}.%{e.field}" in
      let v = e.value in
      if std.typeof v == 'Record then
        let fs = std.record.to_array v in
        if fs == [] then [] else
          if strings_only (std.array.map (fun f => f.value) fs) then []
          else [shape_err cp "constructor fields must be strings"]
      else [shape_err cp "constructor must be a record of string fields or nullary {}"]) ctors
  else [shape_err path "type must be a non-empty string array or a non-empty constructor record"] in
let shape_row_def = fun path def =>
  shape_record path def
  @ (if std.typeof def == 'Record then
      if std.record.fields def == [] then [shape_err path "record must be a non-empty field map"]
      else if strings_only (std.array.map (fun e => e.value) (std.record.to_array def)) then []
      else [shape_err path "record field types must be strings"]
    else []) in
let shape_fn = fun path fn =>
  shape_record path fn
  @ (if std.typeof fn == 'Record then
      (if std.record.has_field "name" fn then shape_string "%{path}.name" fn.name
       else [shape_err path "missing required field name"])
      @ (if std.record.has_field "returns" fn then shape_string "%{path}.returns" fn.returns
         else [shape_err path "missing required field returns"])
      @ (if std.record.has_field "args" fn then
          shape_array_items "%{path}.args" fn.args
            (fun i a => shape_arg "%{path}.args[%{num i}]" a)
        else [shape_err path "missing required field args"])
    else []) in
let shape_helper = fun path h =>
  shape_fn path h
  @ (if std.typeof h == 'Record && std.record.has_field "lean" h && h.lean != null then
      shape_string "%{path}.lean" h.lean else []) in
let shape_law = fun path l =>
  shape_record path l
  @ (if std.typeof l == 'Record then
      (if std.record.has_field "id" l then shape_string "%{path}.id" l.id
       else [shape_err path "missing required field id"])
      @ (if std.record.has_field "name" l then shape_string "%{path}.name" l.name
         else [shape_err path "missing required field name"])
      @ (if std.record.has_field "says" l then shape_string "%{path}.says" l.says
         else [shape_err path "missing required field says"])
      @ (if std.record.has_field "lean" l then shape_string "%{path}.lean" l.lean
         else [shape_err path "missing required field lean"])
      @ (if std.record.has_field "binders" l then
          shape_array_items "%{path}.binders" l.binders
            (fun i a => shape_arg "%{path}.binders[%{num i}]" a)
        else [shape_err path "missing required field binders"])
      @ (if std.record.has_field "given" l && l.given != null then
          if std.typeof l.given != 'Array then [shape_err "%{path}.given" "expected array"]
          else if strings_only l.given then [] else [shape_err "%{path}.given" "must be an array of strings"]
        else [])
      @ (if std.record.has_field "exists" l && l.exists != null then
          shape_array_items "%{path}.exists" l.exists
            (fun i a => shape_arg "%{path}.exists[%{num i}]" a)
        else [])
    else []) in
let shape_corpus = fun path c =>
  shape_record path c
  @ (if std.typeof c == 'Record then
      (if std.record.has_field "list_max" c then shape_int_range "%{path}.list_max" c.list_max 0 16
       else [shape_err path "missing required field list_max"])
      @ (if std.record.has_field "cap" c then
          if shape_is_int c.cap then
            if c.cap >= 1 then [] else [shape_err "%{path}.cap" "expected integer >= 1"]
          else [shape_err "%{path}.cap" "expected integer >= 1"]
        else [shape_err path "missing required field cap"])
      @ (if std.record.has_field "out" c then shape_string "%{path}.out" c.out
         else [shape_err path "missing required field out"])
      @ (if std.record.has_field "nat_max" c then shape_int_range "%{path}.nat_max" c.nat_max 0 100000
         else [])
      @ (if std.record.has_field "domains" c then shape_string_map "%{path}.domains" c.domains else [])
      @ (if std.record.has_field "expect_map" c then shape_string_map "%{path}.expect_map" c.expect_map else [])
    else []) in
let shape_tie = fun path t =>
  shape_record path t
  @ (if std.typeof t == 'Record then
      (if std.record.has_field "impl" t then shape_string "%{path}.impl" t.impl
       else [shape_err path "missing required field impl"])
      @ (if std.record.has_field "repo" t then shape_string "%{path}.repo" t.repo
         else [shape_err path "missing required field repo"])
      @ (if std.record.has_field "test" t then shape_string "%{path}.test" t.test
         else [shape_err path "missing required field test"])
      @ (if std.record.has_field "fns" t then
          if std.typeof t.fns != 'Array then [shape_err "%{path}.fns" "expected array"]
          else if strings_only t.fns then [] else [shape_err "%{path}.fns" "must be an array of strings"]
        else [shape_err path "missing required field fns"])
    else []) in
let lean_spec_shape_errors = fun ls =>
  let root = "lean_spec" in
  if std.typeof ls != 'Record then [shape_err root "must be a record"]
  else
    let req = fun k =>
      if std.record.has_field k ls then [] else [shape_err root "missing required field %{k}"] in
    req "repo_path" @ req "namespace" @ req "types" @ req "fns" @ req "laws" @ req "corpus" @ req "ties"
    @ (if std.record.has_field "repo_path" ls then shape_string "%{root}.repo_path" ls.repo_path else [])
    @ (if std.record.has_field "namespace" ls then shape_string "%{root}.namespace" ls.namespace else [])
    @ (if std.record.has_field "types" ls then
        let tp = "%{root}.types" in
        if std.typeof ls.types != 'Record then [shape_err tp "expected record"]
        else std.array.flat_map (fun n => shape_type_def "%{tp}.%{n}" (std.record.get n ls.types))
          (std.record.fields ls.types)
      else [])
    @ (if std.record.has_field "records" ls && ls.records != null then
        let rp = "%{root}.records" in
        if std.typeof ls.records != 'Record then [shape_err rp "expected record"]
        else std.array.flat_map (fun n => shape_row_def "%{rp}.%{n}" (std.record.get n ls.records))
          (std.record.fields ls.records)
      else [])
    @ (if std.record.has_field "fns" ls then
        shape_array_items "%{root}.fns" ls.fns
          (fun i fn => shape_fn "%{root}.fns[%{num i}]" fn)
      else [])
    @ (if std.record.has_field "helpers" ls && ls.helpers != null then
        shape_array_items "%{root}.helpers" ls.helpers
          (fun i h => shape_helper "%{root}.helpers[%{num i}]" h)
      else [])
    @ (if std.record.has_field "laws" ls then
        shape_array_items "%{root}.laws" ls.laws
          (fun i law => shape_law "%{root}.laws[%{num i}]" law)
      else [])
    @ (if std.record.has_field "corpus" ls then shape_corpus "%{root}.corpus" ls.corpus else [])
    @ (if std.record.has_field "ties" ls then
        shape_array_items "%{root}.ties" ls.ties
          (fun i tie => shape_tie "%{root}.ties[%{num i}]" tie)
      else []) in
let lean_spec_shape_ok = fun ls => lean_spec_shape_errors ls == [] in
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
  let records = if std.record.has_field "records" ls && ls.records != null then ls.records else {} in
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
let usage_type_exprs = fun ls types records =>
  std.array.flat_map (fun fn => arg_types fn.args @ [fn.returns]) ls.fns
  @ std.array.flat_map (fun l =>
      std.array.map (fun b => b.type) l.binders
      @ (if std.record.has_field "exists" l && l.exists != null then
          std.array.map (fun b => b.type) l.exists else [])) ls.laws
  @ (if std.record.has_field "helpers" ls && ls.helpers != null then
      std.array.flat_map (fun h => arg_types h.args @ [h.returns]) ls.helpers else []) in
let lean_violations = fun ls steps =>
  if ls == null then [] else
  let shape_vs = lean_spec_shape_errors ls in
  if shape_vs != [] then shape_vs else
  let type_defs = ls.types in
  let record_defs = if std.record.has_field "records" ls && ls.records != null then ls.records else {} in
  let corpus = ls.corpus in
  let cyclic = cyclic_type_names type_defs record_defs in
  let cycle_vs = std.array.map (fun n =>
    "TYPE_RECURSIVE: type %{n} is self or mutually recursive") cyclic in
  let exprs = uniq (usage_type_exprs ls type_defs record_defs @ all_schema_type_exprs type_defs record_defs) in
  let cls = std.array.map (classify_expr type_defs record_defs) exprs in
  let law_ids = std.array.map (fun l => l.id) ls.laws in
  let law_names = std.array.map (fun l => l.name) ls.laws in
  let dup_ids = uniq (std.array.filter (fun i =>
    std.array.length (std.array.filter (fun j => j == i) law_ids) > 1) law_ids) in
  let dup_names = uniq (std.array.filter (fun n =>
    std.array.length (std.array.filter (fun x => x == n) law_names) > 1) law_names) in
  let unquant = std.array.map (fun l => l.id) (std.array.filter (fun l =>
    std.array.length l.binders == 0) ls.laws) in
  let total = if cyclic == [] then corpus_total ls else 0 in
  let cap = corpus.cap in
  let tie_vs = if std.array.length ls.ties == 0 then ["TIE_MISSING: lean_spec ties is empty"] else [] in
  let unowned = present [
    (if path_owned steps ls.repo_path then null else "SPEC_UNOWNED: no step path covers repo_path %{ls.repo_path}"),
    (if path_owned steps corpus.out then null else "SPEC_UNOWNED: no step path covers corpus.out %{corpus.out}"),
  ] @ std.array.flat_map (fun t =>
      if path_owned steps t.test then [] else
      ["SPEC_UNOWNED: no step path covers tie test %{t.test}"]) ls.ties in
  cycle_vs @ present [
    (if unquant == [] then null else "LAW_UNQUANTIFIED: laws %{join ", " unquant} have no binder"),
    (if dup_ids == [] && dup_names == [] then null
     else "LAW_ID_DUP: duplicate law id or name %{join ", " (dup_ids @ dup_names)}"),
    (if std.array.elem 'float cls then "SPEC_FLOAT: a type uses float" else null),
    (if std.array.elem 'unknown cls then "TYPE_UNKNOWN: a binder or arg names an unknown type" else null),
    (if total <= cap then null else "DOMAIN_TOO_LARGE: corpus size %{num total} exceeds cap %{num cap}"),
  ] @ tie_vs @ unowned in
let render_ctor = fun cname cval =>
  if std.typeof cval == 'Record && std.array.length (std.record.fields cval) == 0 then "  | %{cname}"
  else if std.typeof cval == 'Record then
    let ps = std.array.map (fun f => "%{f.field} : %{lean_type_name f.value}") (std.record.to_array cval) in
    "  | %{cname} (%{join ", " ps})"
  else "" in
let render_inductive = fun name def =>
  if std.typeof def == 'Array then
    join "\n" (["inductive %{name} where"] @ std.array.map (fun c => "  | %{c}") def)
  else if std.typeof def == 'Record then
    join "\n" (["inductive %{name} where"]
      @ std.array.map (fun e => render_ctor e.field e.value) (std.record.to_array def))
  else "" in
let render_structure = fun name fields_rec =>
  if std.typeof fields_rec != 'Record then ""
  else
    join "\n" (["structure %{name} where"]
      @ std.array.map (fun e => "  %{e.field} : %{lean_type_name e.value}") (std.record.to_array fields_rec)) in
let type_spec_line = fun name def =>
  if std.typeof def == 'Array then "- `%{name}`: %{join ", " def}"
  else if std.typeof def == 'Record then
    let ctors = std.array.map (fun e =>
      if std.typeof e.value == 'Record && std.array.length (std.record.fields e.value) == 0 then e.field
      else if std.typeof e.value == 'Record then
        let ps = std.array.map (fun f => "%{f.field}: %{f.value}") (std.record.to_array e.value) in
        "%{e.field}(%{join ", " ps})"
      else e.field) (std.record.to_array def) in
    "- `%{name}`: %{join ", " ctors}"
  else "- `%{name}`" in
let record_spec_line = fun name def =>
  if std.typeof def != 'Record then "- `%{name}` record: invalid"
  else
    let ps = std.array.map (fun e => "%{e.field}: %{e.value}") (std.record.to_array def) in
    "- `%{name}` record: %{join ", " ps}" in
let lean_spec_section = fun ls =>
  if std.typeof ls != 'Record then "## lean_spec\n\n(shape invalid)\n"
  else
  let records = if std.record.has_field "records" ls && ls.records != null then ls.records else {} in
  let shapes_ok = lean_spec_shape_ok ls in
  let total = if shapes_ok then corpus_total ls else 0 in
  let type_lines = if shapes_ok then
      std.array.map (fun n => type_spec_line n (std.record.get n ls.types)) (std.record.fields ls.types)
    else [] in
  let helper_lines = if std.record.has_field "helpers" ls && ls.helpers != null then
    std.array.flat_map (fun h =>
      if std.record.has_field "lean" h && h.lean != null then
        ["- `%{h.name}`: frozen helper (see statements.lean)"] else []) ls.helpers
  else [] in
  join "\n" ([
    "## Lean spec",
    "",
    "- Repo: `%{ls.repo_path}`",
    "- Namespace: `%{ls.namespace}`",
    "- Corpus cap: %{num ls.corpus.cap}; computed total: %{num total}",
    "- Output: `%{ls.corpus.out}`",
    "",
    "### Types",
  ]
  @ type_lines
  @ (if !shapes_ok || std.record.fields records == [] then []
     else ["", "### Records"]
       @ std.array.map (fun n => record_spec_line n (std.record.get n records)) (std.record.fields records))
  @ (if helper_lines == [] then [] else ["", "### Frozen helpers"] @ helper_lines)
  @ ["", "### Functions"]
  @ std.array.map (fun fn =>
      "- `%{fn.name}`(%{join ", " (std.array.map (fun a => "%{a.name}: %{a.type}") fn.args)}): %{fn.returns}")
    ls.fns
  @ ["", "### Laws"]
  @ std.array.map (fun l => "- **%{l.id}** %{l.name}: %{l.says}") ls.laws
  @ ["", "### Ties"]
  @ std.array.map (fun t => "- %{t.impl} `%{t.test}`") ls.ties
  @ [""]) in
let lean_rubric_rows = [
  { id = "L1", pass = "each law binds at least one input and states a quantified property", fail = "a law has no binder or restates a lookup table" },
  { id = "L2", pass = "the committed corpus equals the regenerated one", fail = "corpus drift or manifest mismatch" },
  { id = "L3", pass = "every tie runs the full corpus with zero skips", fail = "a tie skips cases or is missing" },
] in
let lean_fence_extra = fun ls =>
  if std.typeof ls != 'Record || !lean_spec_shape_ok ls then
    "LEAN: lean_spec shape invalid; fix TYPE_SHAPE before export."
  else
    "LEAN: lean4 checks %{ls.repo_path} exit 0; statements sync; corpus sync; ties green." in
let lean_statements = fun ls =>
  if std.typeof ls != 'Record then ""
  else
  let records = if std.record.has_field "records" ls && ls.records != null then ls.records else {} in
  let shapes_ok = lean_spec_shape_ok ls in
  let inductive_blocks = if shapes_ok then
      std.array.map (fun n => render_inductive n (std.record.get n ls.types)) (std.record.fields ls.types)
    else [] in
  let structure_blocks = if shapes_ok then
      std.array.map (fun n => render_structure n (std.record.get n records)) (std.record.fields records)
    else [] in
  let helper_blocks = if std.record.has_field "helpers" ls && ls.helpers != null then
    present (std.array.map (fun h =>
      if std.record.has_field "lean" h && h.lean != null then h.lean else null) ls.helpers)
  else [] in
  let law_blocks = std.array.map (fun l => l.lean) ls.laws in
  join "\n\n" (inductive_blocks @ structure_blocks @ helper_blocks @ law_blocks) ++ "\n" in
let lean_corpus_json = fun ls =>
  if std.typeof ls != 'Record then "{}"
  else
  let types = ls.types in
  let records = if std.record.has_field "records" ls && ls.records != null then ls.records else {} in
  let shapes_ok = lean_spec_shape_ok ls in
  let per_fn = std.record.from_array (std.array.map (fun fn => {
    field = fn.name,
    value = if shapes_ok then fn_domain types records ls.corpus fn else 0,
  }) ls.fns) in
  (std.serialize 'Json {
    repo_path = ls.repo_path,
    namespace = ls.namespace,
    list_max = ls.corpus.list_max,
    nat_max = if std.record.has_field "nat_max" ls.corpus then ls.corpus.nat_max else 0,
    cap = ls.corpus.cap,
    out = ls.corpus.out,
    domains = per_fn,
    total = if shapes_ok then corpus_total ls else 0,
    expect_map = if std.record.has_field "expect_map" ls.corpus then ls.corpus.expect_map else {},
    ties = ls.ties,
  }) ++ "\n" in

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
  let lower = std.string.lowercase fence in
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
  let bad_text = fun x => std.typeof x == 'String && (
    std.string.contains "\n" x || std.string.contains "\r" x ||
    std.string.contains "```" x || std.string.contains "[[" x) in
  let raw_facts = [v.facts.occupancy, v.facts.workspace, v.facts.captured]
    @ std.array.flat_map seat_texts v.facts.seats in
  let bad_facts = std.array.filter bad_text raw_facts in
  let vs = present [
      (if len fence > v.fence_max
       then "FENCE_OVER_CAP: goal fence is %{num (len fence)} chars (cap %{num v.fence_max})" else null),
      (if std.string.is_match "^[\\x00-\\x7F]*$" fence then null
       else "FENCE_NON_ASCII: goal fence holds a non-ASCII character"),
      (if std.array.length bad_facts == 0 then null
       else "FACTS_INVALID: seat or recon text contains a newline, triple backtick, or wikilink opener"),
    ]
    @ std.array.flat_map
        (fun p => if std.string.contains (std.string.lowercase p) lower
                  then ["FENCE_FORBIDDEN: goal fence contains '%{p}'"] else [])
        v.forbidden_phrases
    @ std.array.map (fun i => "STEP_ID_DUP: step id %{i} appears more than once") dup_ids
    @ std.array.map (fun i => "STEP_ID_INVALID: step id '%{i}' does not match ^G[0-9]+[a-z]?$") bad_ids
    @ std.array.map (fun r => "OWNER_ROLE_UNDECLARED: role %{r} owns a step but is not in roles") undeclared
    @ overlaps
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
    let tail = if lean_spec != null then ["", lean_fence_extra lean_spec] else [] in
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
      "| %{r.id} | %{r.pass} | %{r.fail} |") lean_rubric_rows),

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
    { fence_text = ft, fence_max = fm, forbidden_phrases = fp, steps = st, roles = ro, facts = nf, lean_spec = ls0 },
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
    let spec_lean_extra = if checked.lean_spec != null then "\n\n" ++ lean_spec_section checked.lean_spec else "" in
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
        f "schema/%{slug}/goal.schema.json" (json {
          "$schema" = "https://json-schema.org/draft/2020-12/schema",
          "$id" = schema_id "goal.schema.json",
          title = "Goal pack schema for %{product} %{slug}",
          type = "object",
          required = ["id", "version", "status", "wiki", "squad", "sequence", "standing", "forbidden"],
          properties = {
            id = { type = "string" }, version = { type = "string" },
            status = { enum = ["awaiting-approval", "pinged", "execution-authorized", "done"] },
            wiki = { "$ref" = "./wiki.schema.json" }, squad = { type = "object" },
            sequence = { type = "array" },
            standing = { type = "array", items = { type = "string" } },
            forbidden = { type = "array", items = { type = "string" } },
          },
        }),
        f "schema/%{slug}/goal.instance.json" (json {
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
        }),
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
        f "lean/%{the_slug}/statements.lean" (lean_statements checked.lean_spec),
        f "lean/%{the_slug}/corpus.json" (lean_corpus_json checked.lean_spec),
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
