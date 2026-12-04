import Lean
import Lean.Replay

/-!
The lean_spec judge. `judge.sh` runs it after building the modules.

It never imports the writer module: it reads the writer's .olean as data,
replays its constants through the kernel on top of the frozen module, and
decides everything from that checked environment, the frozen module's own data
and the compiler's reference index for the frozen module. No check reads Lean
source text.

usage: lean --run Judge.lean FROZEN_DIR WRITER_OLEAN FROZEN_MODULE DATA CORPUS_OUT PIN_OUT

Prints `REFUSE CODE: detail` lines and exits 1, or writes the computed corpus
and the data file's pin and ends with `SEMANTIC_OK`. Corpus ownership (pin and
committed file) is the wrapper's job.
-/

open Lean Meta

namespace LeanJudge

abbrev J := StateT (Array String) IO

/-- Details can hold writer-chosen names, so they are kept to one line. -/
def refuse (code detail : String) : J Unit :=
  modify (·.push s!"REFUSE {code}: {(detail.replace "\n" " ").replace "\r" " "}")

def allowedAxioms : List Name := [``propext, ``Classical.choice, ``Quot.sound]
def reservedPrefixes : List String := ["Law_", "Example_", "Sig_", "Domain_", "Unreached_"]
def derivedClasses : List String := ["DecidableEq", "Repr", "Inhabited"]

/-! ### The data file -/

structure Data where
  spec : String
  ns : Name
  types : List String
  records : List String
  helpers : List String
  functions : List String
  laws : List String
  examples : List String
  listMax : Nat
  natMax : Nat
  cap : Nat
  expectMap : List (String × String)
  unreached : List (String × List (String × String))
  pin : Option String

def dataKeys : List String := ["spec", "namespace", "types", "records", "helpers", "functions",
  "laws", "examples", "list_max", "nat_max", "cap", "expect_map", "unreached", "corpus_sha256"]

def readData (path : String) : IO (Except String Data) := do
  let text ← IO.FS.readFile path
  return do
    let j ← Json.parse text
    let .obj top := j | throw "not a JSON object"
    for (k, _) in top.toList do
      unless dataKeys.contains k do throw s!"unknown key {k}"
    let get {α} [FromJson α] (k : String) : Except String α :=
      (j.getObjValAs? α k).mapError fun e => s!"key {k}: {e}"
    let pairs (k : String) (v : Json) : Except String (List (String × Json)) :=
      match v with
      | .obj m => pure m.toList
      | _ => throw s!"key {k}: expected an object"
    let em ← (← pairs "expect_map" (← j.getObjVal? "expect_map")).mapM fun (k, v) => do
      pure (k, ← v.getStr?)
    let un ← (← pairs "unreached" (← j.getObjVal? "unreached")).mapM fun (f, v) => do
      let entries ← (← pairs s!"unreached.{f}" v).mapM fun (c, r) => do
        let reason ← r.getStr?
        if reason.trimAscii.isEmpty then throw s!"unreached.{f}.{c}: empty reason"
        pure (c, reason)
      pure (f, entries)
    let pin ← match j.getObjVal? "corpus_sha256" with
      | .error _ => pure none
      | .ok v =>
        let s ← v.getStr?
        unless s.length == 64 && s.all (fun c => c.isDigit || ('a' ≤ c && c ≤ 'f')) do
          throw "corpus_sha256: expected 64 lower-case hex digits"
        pure (some s)
    pure {
      spec := ← get "spec", ns := (← get (α := String) "namespace").toName,
      types := ← get "types", records := ← get "records", helpers := ← get "helpers",
      functions := ← get "functions", laws := ← get "laws", examples := ← get "examples",
      listMax := ← get "list_max", natMax := ← get "nat_max", cap := ← get "cap",
      expectMap := em, unreached := un, pin }

/-! ### Small helpers over a checked environment -/

def used (ci : ConstantInfo) : Array Name :=
  let t := ci.type.getUsedConstants
  match ci with
  | .defnInfo v => t ++ v.value.getUsedConstants
  | .thmInfo v => t ++ v.value.getUsedConstants
  | .opaqueInfo v => t ++ v.value.getUsedConstants
  | .inductInfo v => t ++ v.ctors.toArray
  | .recInfo v => t ++ v.rules.toArray.flatMap (fun r => r.rhs.getUsedConstants)
  | _ => t

/-- Own walk: `collectAxioms` trusts a cache stored in the .olean. -/
partial def axiomsOf (env : Environment) (root : Name) : Array Name :=
  go [root] {} #[]
where
  go (todo : List Name) (seen : NameSet) (axs : Array Name) : Array Name :=
    match todo with
    | [] => axs
    | n :: rest =>
      if seen.contains n then go rest seen axs else
      let seen := seen.insert n
      match env.find? n with
      | none => go rest seen (axs.push n)
      | some ci =>
        let axs := match ci with
          | .axiomInfo _ => axs.push n
          | _ => axs
        go ((used ci).toList ++ rest) seen axs

def badAxioms (env : Environment) (n : Name) : Array Name :=
  (axiomsOf env n).filter fun a => !(allowedAxioms.contains a)

def whnfK (env : Environment) (e : Expr) : IO Expr :=
  match Kernel.whnf env {} e with
  | .ok r => pure r
  | .error _ => throw <| IO.userError s!"kernel could not reduce a type: {e}"

def defEqK (env : Environment) (a b : Expr) : Bool :=
  match Kernel.isDefEq env {} a b with
  | .ok r => r
  | .error _ => false

/-- Peel `∀ x1 .. xn, R` into binder names with their (closed) types, and R. -/
partial def peel (env : Environment) (e : Expr) (acc : Array (Name × Expr) := #[]) :
    IO (Array (Name × Expr) × Expr) := do
  match ← whnfK env e with
  | .forallE n d b _ =>
    if b.hasLooseBVars then throw <| IO.userError s!"dependent signature at {n}"
    peel env b (acc.push (n, d))
  | r => pure (acc, r)

def lastStr : Name → String
  | .str _ s => s
  | _ => ""

def userName (n : Name) : Name := (privateToUserName? n).getD n

/-! ### R14: the frozen module declares what the data file names, and no more -/

structure Declared where
  types : List Name
  helpers : List Name
  sigs : List Name
  claims : List Name
  derived : List Name

def declaredOf (d : Data) : Declared :=
  let q (s : String) := Name.str d.ns s
  let types := (d.types ++ d.records).map q
  { types
    helpers := d.helpers.map q
    sigs := d.functions.map fun f => q ("Sig_" ++ f)
    claims := (d.laws.map fun l => q ("Law_" ++ l)) ++ (d.examples.map fun e => q ("Example_" ++ e))
    derived := (d.types ++ d.records).flatMap fun t => derivedClasses.map fun c => q ("inst" ++ c ++ t) }

def Declared.all (d : Declared) : List Name := d.types ++ d.helpers ++ d.sigs ++ d.claims

/-- Constants Lean generates for an inductive or structure. -/
def typeSuffixes : List String := ["rec", "recOn", "casesOn", "brecOn", "below", "noConfusion",
  "noConfusionType", "ctorIdx", "ctorElim", "ctorElimType", "ofNat", "ofNat_ctorIdx", "_sizeOf_inst",
  "_sizeOf_1", "below"]
def ctorSuffixes : List String := ["elim", "sizeOf_spec", "inj", "injEq", "noConfusion", "_flat_ctor"]

/-- Companions Lean adds beside a definition that nothing in the module calls. -/
def uncalledSuffixes : List String := ["_sunfold", "_unsafe_rec", "eq_def"]

def numbered (pre s : String) : Bool :=
  s.startsWith pre && s.length > pre.length &&
    (s.drop pre.length).all fun c => c.isDigit || c == '_'

def isEquationName (s : String) : Bool :=
  s == "eq_def" || s == "eq_unfold" || Meta.isEqnReservedNameSuffix s

/-- Lemmas Lean proves on demand, for instance when `decreasing_by` unfolds a
definition. They are kernel-checked theorems (or a matcher splitter) and change
nothing a claim means. -/
def isRealizedLemma (env : Environment) (n : Name) : Bool :=
  let s := lastStr (userName n)
  (s == "splitter" || ((isEquationName s || numbered "congr_eq_" s || s == "congr_simp")
      && ((env.find? n).map (fun ci => ci matches .thmInfo _)).getD false))
    && env.contains (userName n).getPrefix

/-- Field names of a type's constructors, which name its projections. -/
partial def binderNames : Expr → List String
  | .forallE n _ b _ => lastStr n :: binderNames b
  | _ => []

def members (env : Environment) (type : Name) : List String × List String :=
  match env.find? type with
  | some (.inductInfo i) =>
    let ctors := i.ctors.map lastStr
    let fields := i.ctors.flatMap fun c => ((env.find? c).map fun ci => binderNames ci.type).getD []
    (ctors, fields)
  | _ => ([], [])

/-- Names reachable from `root` through constants of one module. -/
partial def reaches (find : Name → Option ConstantInfo) (inModule : Name → Bool) (root target : Name) : Bool :=
  go [root] {}
where
  go (todo : List Name) (seen : NameSet) : Bool :=
    match todo with
    | [] => false
    | n :: rest =>
      if n == target then true
      else if seen.contains n then go rest seen
      else
        let next := ((find n).map fun ci => (used ci).toList.filter inModule).getD []
        go (next ++ rest) (seen.insert n)

def components (pre n : Name) : Option (List String) :=
  let rec go (m : Name) (acc : List String) : Option (List String) :=
    if m == pre then some acc
    else match m with
      | .str p s => go p (s :: acc)
      | _ => none
  go n []

/-- Is this module constant declared, or generated for something declared? -/
def isExplained (env : Environment) (inModule : Name → Bool) (d : Declared) (n : Name) : Bool :=
  let u := userName n
  if d.all.contains u || isRealizedLemma env n then true
  else
    let from' (pre : Name) (ok : List String → Bool) : Bool :=
      match components pre u with
      | some rest => !rest.isEmpty && ok rest
      | none => false
    d.types.any (fun t => from' t fun rest =>
      let (ctors, fields) := members env t
      match rest with
      | [x] => typeSuffixes.contains x || ctors.contains x || fields.contains x || x == "mk"
      | ["brecOn", y] => y == "go" || y == "eq"
      | [m, y] => (ctors.contains m || m == "mk") && ctorSuffixes.contains y
      | _ => false)
    || d.derived.contains u
    -- a derived instance, helper or claim may have auxiliary definitions of its
    -- own (`let rec`, matchers, proofs), but only ones it actually uses
    || (d.derived ++ d.helpers ++ d.claims).any (fun p => from' p fun _ =>
          reaches env.find? inModule p n
          || (uncalledSuffixes.contains (lastStr n)
              && (n.getPrefix == p || reaches env.find? inModule p n.getPrefix)))

/-- Extensions an honest frozen module writes. Anything else is refused. -/
def frozenExtensions : List String := [
  "Lean.auxRecExt", "_private.Lean.AuxRecursor.0.Lean.sparseCasesOnExt", "Lean.noConfusionExt",
  "Lean.declRangeExt", "Lean.protectedExt", "_private.Lean.Namespace.0.Lean.namespacesExt",
  "_private.Lean.Compiler.MetaAttr.0.Lean.metaExt", "reducibilityCore", "recExt",
  "Lean.Compiler.inlineAttrs", "Lean.projectionFnInfoExt",
  "_private.Lean.Util.CollectAxioms.0.Lean.exportedAxiomsExt",
  "_private.Lean.Structure.0.Lean.structureExt",
  "_private.Lean.Compiler.ModPkgExt.0.Lean.modPkgExt", "Lean.Meta.Match.Extension.extension",
  "Lean.Meta.instanceExtension", "Lean.IR.declMapExt",
  "_private.Lean.Compiler.LCNF.MonoTypes.0.Lean.Compiler.LCNF.trivialStructureInfoExt",
  "Lean.Compiler.LCNF.monoTypeExt", "_private.Lean.ExtraModUses.0.Lean.extraModUses",
  "Lean.Compiler.LCNF.baseExt", "Lean.Compiler.LCNF.monoExt", "Lean.Compiler.LCNF.impureSigExt",
  "_private.Lean.Compiler.LCNF.ToImpureType.0.Lean.Compiler.LCNF.impureTypeExt",
  "_private.Lean.Compiler.LCNF.ToImpureType.0.Lean.Compiler.LCNF.impureTrivialStructureInfoExt",
  "_private.Lean.Compiler.LCNF.ToImpureType.0.Lean.Compiler.LCNF.ctorLayoutExt",
  "_private.Lean.Compiler.LCNF.Specialize.0.Lean.Compiler.LCNF.Specialize.specCacheExt",
  "Lean.Compiler.LCNF.UnreachableBranches.functionSummariesExt", "Lean.deprecatedModuleExt",
  "Lean.Meta.simpExtension", "Lean.Meta.completionBlackListExt",
  "_private.Lean.Meta.Constructions.SparseCasesOn.0.Lean.Meta.sparseCasesOnInfoExt",
  "Lean.Elab.Term.elabAsElim", "Lean.Elab.Structural.eqnInfoExt", "Lean.Elab.WF.eqnInfoExt",
  "Lean.Meta.Grind.grindExt",
  -- warnings, and the tags on equation lemmas Lean proves on demand
  "Lean.Linter.lintLogExt", "Lean.defeqAttr", "Lean.backwardDefeqAttr"]

def unscoped {β} [Inhabited β] (a : Array (ScopedEnvExtension.Entry β)) : Array β :=
  a.map fun e => match e with
    | .global b => b
    | .scoped _ b => b

def usesWellFounded (env : Environment) (n : Name) : Bool :=
  ((env.find? n).map fun ci => (used ci).any fun u =>
    u == ``WellFounded.fix || u.toString == "WellFounded.Nat.fix").getD false

/-- Every attribute entry must concern something Lean generated itself. -/
def frozenAttributes (env : Environment) (idx : ModuleIdx) (inModule : Name → Bool)
    (d : Declared) : J Unit := do
  -- an attribute on a lemma proved on demand was asked for by someone
  let generated (n : Name) : Bool :=
    inModule n && !(d.all.contains (userName n)) && !(isRealizedLemma env n)
      && isExplained env inModule d n
  let bad (what : String) (n : Name) : J Unit := refuse "FROZEN_ATTRIBUTE" s!"{what} on {n}"
  for (n, status) in reducibilityCoreExt.getModuleEntries env idx do
    let abbrevSig := d.sigs.contains n && (status matches .reducible)
    let wfHelper := d.helpers.contains n && (status matches .irreducible) && usesWellFounded env n
    unless generated n || abbrevSig || wfHelper do bad "reducibility" n
  for n in protectedExt.getModuleEntries env idx do
    unless generated n do bad "protected" n
  for (n, _) in Compiler.inlineAttrs.ext.getModuleEntries env idx do
    -- Lean itself marks a matcher splitter inline
    unless generated n || d.sigs.contains n || (inModule n && isRealizedLemma env n) do bad "inline" n
  for e in unscoped (instanceExtension.ext.getModuleEntries env idx) do
    let g := e.globalName?.getD .anonymous
    unless d.derived.contains g || d.types.any (fun t => g == Name.str t "_sizeOf_inst") do
      refuse "FROZEN_ATTRIBUTE" s!"instance {g} is not one deriving produces"
  for e in unscoped (simpExtension.ext.getModuleEntries env idx) do
    let n := match e with
      | .thm t => t.origin.key
      | .toUnfold n => n
      | .toUnfoldThms n _ => n
    unless generated n do bad "simp" n
  for n in Elab.Term.elabAsElim.ext.getModuleEntries env idx do
    unless generated n do bad "elab_as_elim" n
  for e in unscoped (Grind.grindExt.ext.getModuleEntries env idx) do
    let n := match e with
      | .ext n => n
      | .funCC n => n
      | .cases n _ => n
      | .ematch t => t.origin.key
      | .inj t => t.origin.key
    unless generated n do bad "grind" n

/-- The only names an honest frozen module refers to outside a declaration. -/
def topLevelNames : List String := ["DecidableEq", "Repr", "Inhabited",
  "Lean.Elab.autoImplicit", "Lean.Linter.linter.unusedVariables"]

/-- The compiler's reference index says what was written in the source, which
the module itself does not: it lists each declaration someone wrote (never the
ones Lean generates), and it records `seal`, `attribute` and `export`, which
leave little or nothing in the module. -/
def frozenIndex (env : Environment) (idx : ModuleIdx) (d : Declared) (ilean : String) : J Unit := do
  let own : NameSet := env.header.moduleData[idx]!.constNames.foldl (init := {}) fun s n => s.insert n
  let text ← IO.FS.readFile ilean
  let parsed : Except String (List String × Array String) := do
    let j ← Json.parse text
    unless (← j.getObjValAs? Nat "version") == 5 do throw "unknown reference index version"
    let .obj refs ← j.getObjVal? "references" | throw "no references"
    let mut out := #[]
    for (key, info) in refs.toList do
      let k ← Json.parse key
      let .ok c := k.getObjVal? "c" | continue
      let name ← c.getObjValAs? String "n"
      let usages ← (← info.getObjVal? "usages").getArr?
      let atTop ← usages.anyM fun u => do
        let parts ← u.getArr?
        pure (parts.size < 5 || parts[4]! == Json.str "")
      if atTop && !(topLevelNames.contains name) then out := out.push name
    let .obj decls ← j.getObjVal? "decls" | throw "no declarations"
    pure (decls.toList.map (·.1), out)
  match parsed with
  | .error e => refuse "FROZEN_BAD" s!"reference index: {e}"
  | .ok (written, names) =>
    for w in written do
      -- a `let rec` of a helper or claim is written too, and it uses it
      let n := w.toName
      unless d.all.contains n || (d.helpers ++ d.claims).any (fun p =>
          p.isPrefixOf n && reaches env.find? own.contains p n) do
        refuse "FROZEN_EXTRA_DECL" s!"{w} is written in the frozen module but not named"
    for n in names do refuse "FROZEN_TOPLEVEL_REF" s!"{n} is used outside a declaration"

def frozenModule (env : Environment) (idx : ModuleIdx) (d : Declared) : J Unit := do
  let md := env.header.moduleData[idx]!
  for imp in md.imports do
    unless imp.module == `Init do refuse "FROZEN_IMPORTS" s!"frozen imports {imp.module}"
  let own : NameSet := md.constNames.foldl (init := {}) fun s n => s.insert n
  let inModule (n : Name) : Bool := own.contains n
  for t in d.types do
    unless (env.find? t) matches some (.inductInfo _) do refuse "FROZEN_MISSING" s!"type {t}"
  for n in d.helpers ++ d.sigs ++ d.claims do
    unless inModule n && ((env.find? n) matches some (.defnInfo _)) do
      refuse "FROZEN_MISSING" s!"definition {n}"
  for ci in md.constants do
    let n := ci.name
    match ci with
    -- the reference index refuses a written axiom too; this names the cause
    | .axiomInfo _ => refuse "FROZEN_AXIOM" s!"{n}"
    | _ => pure ()
    unless isExplained env inModule d n do refuse "FROZEN_EXTRA_DECL" s!"{n}"
  for n in d.helpers ++ d.sigs ++ d.claims do
    for a in badAxioms env n do refuse "FROZEN_AXIOM" s!"{n} uses {a}"
  for (ext, entries) in md.entries do
    unless entries.isEmpty || frozenExtensions.contains ext.toString do
      refuse "FROZEN_ATTRIBUTE" s!"the module writes {ext}"
  frozenAttributes env idx inModule d

/-! ### Claims: shape (R10) -/

/-- Beta and zeta reduce everywhere, so an unused argument is not a "use". -/
partial def betaZeta : Expr → Expr
  | .app f a =>
    let f' := betaZeta f
    let a' := betaZeta a
    match f' with
    | .lam _ _ b _ => betaZeta (b.instantiate1 a')
    | _ => .app f' a'
  | .letE _ _ v b _ => betaZeta (b.instantiate1 v)
  | .lam n d b bi => .lam n (betaZeta d) (betaZeta b) bi
  | .forallE n d b bi => .forallE n (betaZeta d) (betaZeta b) bi
  | .mdata _ e => betaZeta e
  | .proj s i e => .proj s i (betaZeta e)
  | e => e

def lambdaBody : Nat → Expr → Option Expr
  | 0, e => some e
  | n + 1, .lam _ _ b _ => lambdaBody n b
  | n + 1, .mdata _ e => lambdaBody (n + 1) e
  | _, _ => none

/-- Is `side` an application of one of the functions to all its arguments?
Under the `n` function binders, a loose bound variable is a function. -/
def appliesFunction (arity : Array Nat) (side : Expr) : Bool :=
  match side.getAppFn with
  | .bvar i => i < arity.size && side.getAppNumArgs ≥ arity[arity.size - 1 - i]!
  | _ => false

def exampleShape (arity : Array Nat) (body : Expr) : Bool :=
  match body.getAppFnArgs with
  | (``Eq, #[_, l, r]) | (``Ne, #[_, l, r]) =>
    (appliesFunction arity l && !r.hasLooseBVars) || (appliesFunction arity r && !l.hasLooseBVars)
  | _ => false

/-- The body of a definition `frozenModule` has already found. -/
def bodyOf (env : Environment) (n : Name) : IO Expr :=
  match env.find? n with
  | some (.defnInfo v) => pure v.value
  | _ => throw <| IO.userError s!"{n} is not a definition"

def claimShapes (env : Environment) (data : Data) : J Unit := do
  let q (s : String) := Name.str data.ns s
  let n := data.functions.length
  -- with no function, no law can use one, so a law is enough to require both
  if data.laws.isEmpty then refuse "FROZEN_BAD" "no laws"
  let mut arity : Array Nat := #[]
  for f in data.functions do
    arity := arity.push (← peel env (← bodyOf env (q ("Sig_" ++ f)))).1.size
  let claims := (data.laws.map fun l => (true, "Law_" ++ l)) ++
    (data.examples.map fun e => (false, "Example_" ++ e))
  for (isLaw, short) in claims do
    let some c := env.find? (q short) | throw <| IO.userError s!"{short} is missing"
    let (binders, result) ← peel env c.type
    unless result == .sort .zero && binders.map (lastStr ·.1) == data.functions.toArray
        && (data.functions.toArray.zip binders).all (fun (f, b) =>
          defEqK env b.2 (mkConst (q ("Sig_" ++ f)))) do
      refuse "FROZEN_BAD" s!"{short} does not take the functions in order"; return
    -- a claim not written as a function of them uses none of them
    let value ← bodyOf env (q short)
    let body := betaZeta ((lambdaBody n value).getD value)
    if isLaw then
      unless body.hasLooseBVars do refuse "LAW_NO_FUNCTION" s!"{short} uses no function under test"
    else
      unless exampleShape arity body do
        refuse "EXAMPLE_SHAPE" s!"{short} is not = or ≠ between a function application and a value"

/-! ### The writer module -/

/-- Compiler-behaviour extensions. Refusal is policy: no writer code is run. -/
def bannedExtensions : List (Name × String) := [
  (`Lean.Compiler.implementedByAttr, "implemented_by"),
  (`Lean.externAttr, "extern"),
  (`Lean.Compiler.CSimp.ext, "csimp"),
  (`Lean.exportAttr, "export"),
  (`Lean.regularInitAttr, "initialize"),
  (`Lean.builtinInitAttr, "builtin_initialize")]

/-- Every string part, so a macro-scoped or numbered name is still seen. -/
def hasReservedPart (n : Name) : Bool :=
  (userName n).components.any fun
    | .str _ s => reservedPrefixes.any fun p => s.startsWith p
    | _ => false

/-- The base environment, told which frozen constants are matchers: Lean's
reserved-name test asks, and the import loaded no extension state. -/
def withMatchers (base : Environment) (idx : ModuleIdx) : Environment :=
  (Meta.Match.Extension.extension.getModuleEntries base idx).foldl (init := base) fun env e =>
    Meta.Match.Extension.addMatcherInfo env e.name e.info

/-- Lean proves equation lemmas and splitters for a frozen definition in
whichever module first needs them, and reserves those names. A splitter's own
private helpers sit under it, are used by it, and add no reserved prefix of
their own. -/
def isLeanMade (named : Environment) (writer : Std.HashMap Name ConstantInfo) (n : Name) : Bool :=
  isReservedName named n || under n.getPrefix
where
  under : Name → Bool
    | .anonymous => false
    | p@(.str q _) | p@(.num q _) =>
      (writer.contains p && isReservedName named p
        && reaches writer.get? writer.contains p n
        && ((components p n).map fun rest => !(rest.any fun s => reservedPrefixes.any fun pre => s.startsWith pre)).getD false) || under q

/-- Read and check the writer module; returns its constants, or none. -/
def readWriter (base : Environment) (idx : ModuleIdx) (path : System.FilePath) (frozen : Name) :
    J (Option (Std.HashMap Name ConstantInfo)) := do
  let (mod, _) ← readModuleData path
  if mod.isModule then refuse "WRITER_MODULE_SYSTEM" "writer uses the module system"; return none
  let imports := mod.imports.map (·.module)
  unless imports.contains frozen do
    refuse "FROZEN_NOT_IMPORTED" s!"writer imports {imports}"
    return none
  for m in imports do
    unless m == `Init || m == frozen do refuse "IMPORT_FORBIDDEN" s!"{m}"
  for (ext, entries) in mod.entries do
    if !entries.isEmpty then
      if let some (_, what) := bannedExtensions.find? (·.1 == ext) then
        refuse "ATTR_FORBIDDEN" s!"{what} ({entries.size} entries)"
  unless mod.constNames.size == mod.constants.size do
    refuse "OLEAN_MALFORMED" "name table does not match the constants"; return none
  let mut new : Std.HashMap Name ConstantInfo := {}
  let mut duplicate := false
  for ci in mod.constants do
    let n := ci.name
    if new.contains n then refuse "DUPLICATE_DECL" s!"{n} twice in the writer module"; duplicate := true
    -- replay refuses this too; the check names the cause
    if base.find? n |>.isSome then
      refuse "DUPLICATE_DECL" s!"{n} already exists in frozen or Init"; duplicate := true
    new := new.insert n ci
  let named := withMatchers base idx
  for ci in mod.constants do
    if hasReservedPart ci.name && !(isLeanMade named new ci.name) then
      refuse "RESERVED_NAME" s!"{ci.name}"
  if duplicate then return none
  return some new

def functionsAndTheorems (env : Environment) (data : Data) (new : Std.HashMap Name ConstantInfo) :
    J Bool := do
  let q (s : String) := Name.str data.ns s
  let mut ok := true
  for f in data.functions do
    let full := q f
    match env.find? full with
    | none =>
      -- replay skips unsafe and partial constants, so they are absent here
      if new.contains full then refuse "FN_NOT_DEFINITION" s!"{full} is unsafe or partial"
      else refuse "FN_MISSING" s!"{full}"
      ok := false
    | some ci =>
      unless ci matches .defnInfo _ do
        refuse "FN_NOT_DEFINITION" s!"{full} is not a definition (opaque, partial, axiom)"; ok := false
      unless ci.levelParams.isEmpty && defEqK env ci.type (mkConst (q ("Sig_" ++ f))) do
        refuse "FN_TYPE_MISMATCH" s!"{full} : {ci.type}"; ok := false
  unless ok do return false
  let args := data.functions.toArray.map fun f => mkConst (q f)
  let claims := (data.laws.map fun l => (l, "Law_" ++ l)) ++
    (data.examples.map fun e => (e, "Example_" ++ e))
  for (short, claim) in claims do
    let thm := q short
    match env.find? thm with
    | none => refuse "THEOREM_MISSING" s!"{thm} : {claim}"
    | some ci =>
      unless ci matches .thmInfo _ do refuse "NOT_A_THEOREM" s!"{thm}"
      unless defEqK env ci.type (mkAppN (mkConst (q claim)) args) do
        refuse "LAW_TYPE_MISMATCH" s!"{thm} : {ci.type}"
      -- the type names every function, so this walk covers them too
      for a in badAxioms env thm do refuse "AXIOM" s!"{thm} uses {a}"
  return true

/-! ### Corpus, by kernel reduction. No compiled writer code runs. -/

def unsupported {α} (what : String) : IO α := throw <| IO.userError s!"DOMAIN_UNSUPPORTED {what}"

def sumType (env : Environment) (data : Data) (n : Name) : IO InductiveVal := do
  if (data.records.map fun r => Name.str data.ns r).contains n then unsupported s!"record {n}"
  let some (.inductInfo i) := env.find? n | unsupported s!"{n}"
  if i.ctors.isEmpty then unsupported s!"empty type {n}"
  if i.isRec then unsupported s!"recursive type {n}"
  pure i

def fieldsOf (env : Environment) (ctor : Name) : IO (List (Name × Expr)) := do
  let some ci := env.find? ctor | unsupported s!"{ctor}"
  pure (← peel env ci.type).1.toList

def listElem? (ty : Expr) : Option Expr :=
  if ty.isAppOfArity ``List 1 then some ty.appArg! else none

/-- Size of a bounded domain, computed before anything is enumerated. -/
partial def domainSize (env : Environment) (data : Data) (ty : Expr) : IO Nat := do
  let ty ← whnfK env ty
  if ty.isConstOf ``Nat then return data.natMax + 1
  if ty.isConstOf ``Bool then return 2
  if let some a := listElem? ty then
    let k ← domainSize env data a
    return (List.range (data.listMax + 1)).foldl (fun acc i => acc + k ^ i) 0
  let some n := ty.constName? | unsupported s!"{ty}"
  let i ← sumType env data n
  let mut total := 0
  for c in i.ctors do
    let mut p := 1
    for (_, t) in ← fieldsOf env c do p := p * (← domainSize env data t)
    total := total + p
  return total

/-- All points of a product, first component outermost. -/
def points {α} : List (Array α) → Array (List α)
  | [] => #[[]]
  | d :: ds =>
    let rest := points ds
    d.flatMap fun x => rest.map (x :: ·)

/-- Every value of a type, as a kernel term and its encoding, in corpus order. -/
partial def domain (env : Environment) (data : Data) (ty : Expr) : IO (Array (Expr × Json)) := do
  let ty ← whnfK env ty
  if ty.isConstOf ``Nat then
    return (Array.range (data.natMax + 1)).map fun i => (mkRawNatLit i, toJson i)
  if ty.isConstOf ``Bool then
    return #[(mkConst ``Bool.false, Json.bool false), (mkConst ``Bool.true, Json.bool true)]
  if let some a := listElem? ty then
    let elems ← domain env data a
    let mut level : Array (Expr × Array Json) := #[(mkApp (mkConst ``List.nil [.zero]) a, #[])]
    let mut all := level
    for _ in List.range data.listMax do
      let prev := level
      level := elems.flatMap fun (e, j) =>
        prev.map fun (l, js) => (mkApp3 (mkConst ``List.cons [.zero]) a e l, #[j] ++ js)
      all := all ++ level
    return all.map fun (e, js) => (e, Json.arr js)
  let some n := ty.constName? | unsupported s!"{ty}"
  let i ← sumType env data n
  let mut out := #[]
  for c in i.ctors do
    let fields ← fieldsOf env c
    let doms ← fields.mapM fun (_, t) => domain env data t
    for p in points doms do
      let tag := lastStr c
      let json :=
        if fields.isEmpty then Json.str tag
        else Json.mkObj [(tag, Json.mkObj ((fields.zip p).map fun ((f, _), v) => (f.toString, v.2)))]
      out := out.push (mkAppN (mkConst c) (p.toArray.map (·.1)), json)
  return out

def stuck {α} (e : Expr) : IO α := throw <| IO.userError s!"CORPUS_STUCK {e}"

def evalK (env : Environment) (e : Expr) : IO Expr :=
  match Kernel.whnf env {} e with
  | .ok r => pure r
  | .error ex =>
    let kind := match ex with
      | .deepRecursion => "deep recursion"
      | .deterministicTimeout => "timeout"
      | .excessiveMemory => "memory"
      | .interrupted => "interrupted"
      | _ => "kernel error"
    throw <| IO.userError s!"CORPUS_EVAL_FAILED {kind}"

partial def natValue (env : Environment) (e : Expr) (acc : Nat := 0) : IO Nat := do
  let w ← evalK env e
  match w with
  | .lit (.natVal n) => return acc + n
  | .const ``Nat.zero _ => return acc
  | .app (.const ``Nat.succ _) a => natValue env a (acc + 1)
  | _ => stuck w

/-- Reduce a result to full normal form, guided by its type. -/
partial def decode (env : Environment) (data : Data) (ty e : Expr) : IO Json := do
  let ty ← whnfK env ty
  if ty.isConstOf ``Nat then return toJson (← natValue env e)
  let w ← evalK env e
  let some c := w.getAppFn.constName? | stuck w
  let args := w.getAppArgs
  if ty.isConstOf ``Bool then
    if c == ``Bool.true then return .bool true
    if c == ``Bool.false then return .bool false
    stuck w
  if let some a := listElem? ty then
    if c == ``List.nil then return .arr #[]
    if c == ``List.cons && args.size == 3 then
      let h ← decode env data a args[1]!
      let .arr t ← decode env data ty args[2]! | stuck w
      return .arr (#[h] ++ t)
    stuck w
  let some n := ty.constName? | unsupported s!"{ty}"
  let i ← sumType env data n
  unless i.ctors.contains c do stuck w
  let fields ← fieldsOf env c
  if fields.isEmpty then return .str (lastStr c)
  let vals ← (fields.zip args.toList).mapM fun ((f, t), a) =>
    return (f.toString, ← decode env data t a)
  return Json.mkObj [(lastStr c, Json.mkObj vals)]

/-- Outputs a covered result type must reach: Bool, or a sum type's constructors. -/
def coverSet (env : Environment) (data : Data) (ty : Expr) : IO (List String) := do
  let ty ← whnfK env ty
  if ty.isConstOf ``Bool then return ["false", "true"]
  if ty.isConstOf ``Nat || (listElem? ty).isSome then return []
  let some n := ty.constName? | unsupported s!"{ty}"
  return (← sumType env data n).ctors.map lastStr

def outTag : Json → String
  | .str s => s
  | .bool b => toString b
  | .obj m => (m.toList.head?.map (·.1)).getD ""
  | _ => ""

def isSum (env : Environment) (ty : Expr) : IO Bool := do
  let ty ← whnfK env ty
  return !(ty.isConstOf ``Bool || ty.isConstOf ``Nat || (listElem? ty).isSome)

def corpus (env : Environment) (data : Data) : J (Option String) := do
  let q (s : String) := Name.str data.ns s
  let mut sigs : List (String × List (Name × Expr) × Expr) := []
  let mut total := 0
  for f in data.functions do
    let (args, ret) ← peel env (mkConst (q ("Sig_" ++ f)))
    let mut p := 1
    for (_, t) in args do p := p * (← domainSize env data t)
    total := total + p
    sigs := sigs ++ [(f, args.toList, ret)]
  if total > data.cap then refuse "DOMAIN_TOO_LARGE" s!"{total} cases exceed cap {data.cap}"; return none
  -- the data file must name real things: an entry matching nothing is a hole
  let mut results : List String := []
  for (_, _, r) in sigs do
    if ← isSum env r then results := results ++ (← coverSet env data r)
  results := results.eraseDups
  unless data.expectMap.isEmpty do
    for (k, _) in data.expectMap do
      unless results.contains k do refuse "EXPECT_MAP_UNKNOWN" k
    for r in results do
      if (data.expectMap.lookup r).isNone then refuse "EXPECT_MAP_PARTIAL" r
    let values := data.expectMap.map (·.2)
    unless values.eraseDups.length == values.length do
      refuse "EXPECT_MAP_NOT_INJECTIVE" "two constructors map to one string"
  for (f, entries) in data.unreached do
    match sigs.find? (·.1 == f) with
    | none => refuse "UNREACHED_UNKNOWN" f
    | some (_, _, r) =>
      let tags ← coverSet env data r
      for (t, _) in entries do
        unless tags.contains t do refuse "UNREACHED_UNKNOWN" s!"{f}.{t}"
  let mut cases : Array Json := #[]
  for (f, args, ret) in sigs do
    let full := q f
    let started ← IO.monoMsNow
    let want ← coverSet env data ret
    let mapResult := !data.expectMap.isEmpty && (← isSum env ret)
    let doms ← args.mapM fun (_, t) => domain env data t
    let mut seen : Std.HashSet String := {}
    let mut count := 0
    for p in points doms do
      let call := mkAppN (mkConst full) (p.toArray.map (·.1))
      let result ← try decode env data ret call
        catch e =>
          let text := toString e
          let code := (text.splitOn " ").headD "CORPUS_STUCK"
          let at_ := Json.compress (Json.arr (p.toArray.map (·.2)))
          refuse code s!"{f} {at_}: {(text.drop (code.length + 1)).take 160}"
          return none
      let tag := outTag result
      seen := seen.insert tag
      let expect := match mapResult, result with
        | true, .str s => .str ((data.expectMap.lookup s).getD s)
        | true, .obj m =>
          match m.toList with
          | [(c, v)] => Json.mkObj [((data.expectMap.lookup c).getD c, v)]
          | _ => result
        | _, r => r
      let input := (args.zip p).map fun ((n, _), v) => (n.toString, v.2)
      cases := cases.push <| Json.mkObj [
        ("fn", Json.str f), ("input", Json.mkObj input), ("expect", expect)]
      count := count + 1
    IO.println s!"NOTE eval {f}: {count} cases in {(← IO.monoMsNow) - started} ms"
    let skip := ((data.unreached.lookup f).getD []).map (·.1)
    for t in want do
      if seen.contains t then
        if skip.contains t then refuse "UNREACHED_APPEARS" s!"{f} returns {t}"
      else
        unless skip.contains t do refuse "OUTPUT_UNREACHED" s!"{f} never returns {t}"
  let doc := Json.mkObj [
    ("spec", Json.str data.spec), ("lean_version", Json.str Lean.versionString),
    ("cases", Json.arr cases)]
  return some (doc.compress ++ "\n")

/-! ### Order of work -/

unsafe def judge (frozenDir writerOlean : System.FilePath) (frozen : Name)
    (dataPath corpusOut pinOut : String) : J Bool := do
  let data ← match ← readData dataPath with
    | .ok d => pure d
    | .error e => refuse "JUDGE_DATA" e; return false
  -- the rebuilt frozen module and the toolchain: nothing of the writer
  searchPathRef.set [frozenDir, (← findSysroot) / "lib" / "lean"]
  let base ← importModules #[{ module := frozen }] {} (loadExts := false)
  let some idx := base.header.moduleNames.idxOf? frozen | throw <| IO.userError "frozen not loaded"
  let d := declaredOf data
  frozenModule base idx d
  frozenIndex base idx d (frozenDir / s!"{frozen}.ilean").toString
  if (← get).any (·.startsWith "REFUSE FROZEN_") then return false
  claimShapes base data
  if (← get).any (·.startsWith "REFUSE FROZEN_") then return false
  let some new ← readWriter base idx writerOlean frozen | return false
  let kenv ← try base.toKernelEnv.replay new
    catch e => refuse "KERNEL_REPLAY" ((toString e).take 300).toString; return false
  -- everything below reads only what the kernel accepted
  let env := Environment.ofKernelEnv kenv
  unless ← functionsAndTheorems env data new do return false
  let some text ← corpus env data | return false
  IO.FS.writeFile corpusOut text
  IO.FS.writeFile pinOut (data.pin.getD "")
  return true

end LeanJudge

unsafe def main (args : List String) : IO UInt32 := do
  let [frozenDir, writerOlean, frozen, data, corpusOut, pinOut] := args
    | IO.eprintln "usage: Judge FROZEN_DIR WRITER_OLEAN FROZEN_MODULE DATA CORPUS_OUT PIN_OUT"; return 2
  try
    let (finished, reasons) ←
      (LeanJudge.judge frozenDir writerOlean frozen.toName data corpusOut pinOut).run #[]
    for r in reasons do IO.println r
    if finished && reasons.isEmpty then IO.println "SEMANTIC_OK"; return 0
    return 1
  catch e =>
    let text := (toString e).replace "\n" " "
    -- a domain or reduction error raised while sizing carries its own code
    let code := (text.splitOn " ").headD ""
    if ["DOMAIN_UNSUPPORTED", "CORPUS_STUCK", "CORPUS_EVAL_FAILED"].contains code then
      IO.println s!"REFUSE {code}: {text.drop (code.length + 1)}"
      return 1
    IO.println s!"REFUSE JUDGE_ERROR: {text}"
    return 2
