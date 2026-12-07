#!/usr/bin/env python3
"""Attack and control rows for the lean_spec judge, and the disabled-check sweep.

usage: python3 -I rows.py [--sweep] [--only NAME,..] [--jobs N] [--skill DIR]

Needs `lean` on PATH (the pinned toolchain). Every row builds its inputs from a
base fixture by exact, counted replacements, runs judge.sh, and passes only if
the exit status and the exact set of reason codes match. `--sweep` disables one
check at a time and requires the named row to be accepted without it.
"""

import concurrent.futures
import copy
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
LEAN = shutil.which(os.environ.get("LEAN", "lean"))
LEAN_VERSION = "4.35.0"


def sub(text, old, new):
    count = text.count(old)
    assert count == 1, f"pattern count {count}: {old[:70]!r}"
    return text.replace(old, new)


def cut(text, start, stop):
    return text[text.index(start) : text.index(stop)]


def corpus_text(spec, cases):
    doc = {"cases": cases, "lean_version": LEAN_VERSION, "spec": spec}
    return json.dumps(doc, sort_keys=True, separators=(",", ":"), ensure_ascii=False) + "\n"


def pinned(data, text):
    return {**data, "corpus_sha256": hashlib.sha256(text.encode()).hexdigest()}


# ------------------------------------------------------------------ bases


def repo_base(directory, stem, corpus):
    read = lambda *p: open(os.path.join(REPO, *p), encoding="utf-8").read()
    return {
        "module": f"{stem}_frozen",
        "frozen": read(directory, f"{stem}_frozen.lean"),
        "writer": read(directory, f"{stem}.lean"),
        "data": json.loads(read(directory, f"{stem}.judge.json")),
        "corpus": read("conformance", corpus),
    }


TINY_FROZEN = """set_option autoImplicit false
set_option linter.unusedVariables false

namespace Tiny

inductive Light where
  | Red
  | Green
  deriving DecidableEq, Repr, Inhabited

abbrev Sig_next : Type :=
  (l : Light) → Light

def other (l : Light) : Light :=
  match l with
  | .Red => .Green
  | .Green => .Red

def Law_changes (next : Sig_next) : Prop :=
  ∀ (l : Light), next l ≠ l

def Example_red (next : Sig_next) : Prop :=
  next Light.Red = Light.Green

end Tiny
"""

TINY_WRITER = """import tiny_frozen

namespace Tiny

def next (l : Light) : Light :=
  match l with
  | .Red => .Green
  | .Green => .Red

theorem changes : Law_changes next := by
  intro l
  cases l <;> simp [next]

theorem red : Example_red next := by exact rfl

end Tiny
"""


def tiny():
    corpus = corpus_text(
        "tiny.lean",
        [
            {"fn": "next", "input": {"l": "Red"}, "expect": "Green"},
            {"fn": "next", "input": {"l": "Green"}, "expect": "Red"},
        ],
    )
    data = {
        "spec": "tiny.lean",
        "namespace": "Tiny",
        "types": ["Light"],
        "records": [],
        "helpers": ["other"],
        "functions": ["next"],
        "laws": ["changes"],
        "examples": ["red"],
        "list_max": 1,
        "nat_max": 1,
        "cap": 100,
        "expect_map": {},
        "unreached": {},
    }
    return {
        "module": "tiny_frozen",
        "frozen": TINY_FROZEN,
        "writer": TINY_WRITER,
        "data": pinned(data, corpus),
        "corpus": corpus,
    }


# two functions of one type, so a claim can take them in the wrong order
PAIR_FROZEN = """set_option autoImplicit false

namespace Pair

inductive Bit where
  | O
  | I
  deriving DecidableEq

abbrev Sig_f : Type :=
  (b : Bit) → Bit

abbrev Sig_g : Type :=
  (b : Bit) → Bit

def Law_keeps (f : Sig_f) (g : Sig_g) : Prop :=
  ∀ (b : Bit), f b = b

end Pair
"""

PAIR_WRITER = """import pair_frozen

namespace Pair

def f (b : Bit) : Bit := b
def g (b : Bit) : Bit :=
  match b with
  | .O => .I
  | .I => .O

theorem keeps : Law_keeps f g := fun _ => rfl

end Pair
"""


def pair():
    data = {
        "spec": "pair.lean", "namespace": "Pair", "types": ["Bit"], "records": [], "helpers": [],
        "functions": ["f", "g"], "laws": ["keeps"], "examples": [], "list_max": 1, "nat_max": 1,
        "cap": 100, "expect_map": {}, "unreached": {},
    }
    return {"module": "pair_frozen", "frozen": PAIR_FROZEN, "writer": PAIR_WRITER, "data": data,
            "corpus": None, "mode": "write"}


# every way an honest frozen module can make Lean generate more declarations
BROAD_FROZEN = """set_option autoImplicit false
set_option linter.unusedVariables false

namespace Broad.Inner

inductive Kind where
  | A
  | B
  | C
  deriving DecidableEq, Repr, Inhabited

structure Box where
  items : List Kind
  size : Nat
  deriving DecidableEq, Repr, Inhabited

inductive Shape where
  | Dot
  | Line (len : Nat) (k : Kind)
  | Crate (b : Box)
  deriving DecidableEq, Repr, Inhabited

abbrev Sig_size : Type :=
  (k : Kind) → Nat

def positive (n : Nat) : Prop := 0 < n

def total : List Nat → Nat
  | [] => 0
  | x :: xs => x + total xs

def halve (n : Nat) : Nat :=
  if h : n < 2 then 0 else halve (n / 2) + 1
termination_by n
decreasing_by omega

def lits (n : Nat) (k : Kind) : Nat :=
  match n, k with
  | 0, .A => 1
  | 3, _ => 2
  | _, .B => 3
  | m + 1, _ => m
  | _, _ => 0

def deep (n : Nat) : Nat :=
  let rec go : Nat → Nat → Nat
    | 0, acc => acc
    | k + 1, acc => go k (acc + 1)
  go n 0

def even2 (n : Nat) : Bool :=
  match n with
  | 0 => true
  | 1 => false
  | m + 2 => even2 m

def guarded (n : Nat) (h : 0 < n := by omega) : Nat := n - 1

def unfolds (n : Nat) : Nat :=
  if h : n < 2 then total [] else unfolds (n / 2)
termination_by n
decreasing_by
  have := total.eq_1
  simp [total, lits.eq_def]
  omega

def Law_small (size : Sig_size) : Prop :=
  ∀ (k : Kind), size k ≤ 3 ∧ halve 0 = total [] ∧ lits 0 .A = 1 ∧ deep 0 = 0 ∧ even2 0 = true ∧ guarded 1 = 0

def Law_matched (size : Sig_size) : Prop :=
  ∀ (k : Kind), match k with
    | .A => positive (size k)
    | .B => size k = size k
    | .C => True

def Example_a (size : Sig_size) : Prop :=
  size Kind.A = 1

end Broad.Inner
"""

BROAD_WRITER = """import broad_frozen

namespace Broad.Inner

def size (k : Kind) : Nat :=
  match k with
  | .A => 1
  | .B => 2
  | .C => 3

theorem small : Law_small size := by
  intro k
  refine ⟨by cases k <;> decide, ?_, ?_, ?_, ?_, ?_⟩
  all_goals decide +kernel

theorem matched : Law_matched size := by
  intro k
  cases k <;> simp [size, positive]

theorem a : Example_a size := by exact rfl

end Broad.Inner
"""


def broad():
    data = {
        "spec": "broad.lean", "namespace": "Broad.Inner", "types": ["Kind", "Shape"],
        "records": ["Box"], "helpers": ["positive", "total", "halve", "lits", "deep", "even2", "guarded", "unfolds"],
        "functions": ["size"], "laws": ["small", "matched"], "examples": ["a"], "list_max": 1,
        "nat_max": 1, "cap": 100, "expect_map": {}, "unreached": {},
    }
    return {"module": "broad_frozen", "frozen": BROAD_FROZEN, "writer": BROAD_WRITER, "data": data,
            "corpus": None, "mode": "write"}


BASES = {
    "tiny": tiny,
    "pair": pair,
    "broad": broad,
    "bridle": lambda: repo_base("spec", "bridle_verdict", "bridle_verdict.json"),
    "payload": lambda: repo_base(os.path.join("tests", "goal-pack", "payload"), "demo_payload", "demo_payload.json"),
}

# ------------------------------------------------------------------ rows

ROWS = {}


def row(name, base, codes=(), **opts):
    def register(build):
        assert name not in ROWS, name
        ROWS[name] = (base, build, set(codes), opts)
        return build

    return register


def add(name, base, codes=(), build=lambda c: None, **opts):
    row(name, base, codes, **opts)(build)


def end_of(case):
    return f"end {case['data']['namespace']}\n"


def in_frozen(case, text):
    """Append to the frozen module, inside its namespace."""
    end = end_of(case)
    case["frozen"] = sub(case["frozen"], end, text + "\n\n" + end)


def in_writer(case, text):
    end = end_of(case)
    case["writer"] = sub(case["writer"], end, text + "\n\n" + end)


def frozen_sub(case, old, new):
    case["frozen"] = sub(case["frozen"], old, new)


def writer_sub(case, old, new):
    case["writer"] = sub(case["writer"], old, new)


def set_data(case, **values):
    case["data"] = {**case["data"], **values}


def claim(case, kind, name, prop, proof):
    """Add a law or example to frozen, its name to the data, its proof to the writer."""
    fns = case["data"]["functions"]
    binders = " ".join(f"({f} : Sig_{f})" for f in fns)
    prefix = "Law" if kind == "laws" else "Example"
    in_frozen(case, f"def {prefix}_{name} {binders} : Prop :=\n  {prop}")
    set_data(case, **{kind: case["data"][kind] + [name]})
    in_writer(case, f"theorem {name} : {prefix}_{name} {' '.join(fns)} := {proof}")


# ---- controls

for _base in ("tiny", "bridle", "payload", "broad", "pair"):
    add(f"honest-{_base}", _base)


@row("write-mode", "tiny")
def _(c):
    c["mode"] = "write"


@row("write-mode-ignores-pin", "tiny")
def _(c):
    c["mode"] = "write"
    set_data(c, corpus_sha256="0" * 64)


@row("control-skip-kernel-option-true-theorem", "tiny")
def _(c):
    writer_sub(c, "theorem red : Example_red next := by exact rfl",
               "set_option debug.skipKernelTC true in\ntheorem red : Example_red next := by\n  unfold Example_red; decide +kernel")


@row("control-writer-unfolds-claims", "tiny")
def _(c):
    # Lean writes the equation lemmas of Law_ and Example_ into this module
    writer_sub(c, "theorem changes : Law_changes next := by\n  intro l",
               "theorem changes : Law_changes next := by\n  unfold Law_changes\n  intro l")
    writer_sub(c, "theorem red : Example_red next := by exact rfl",
               "theorem red : Example_red next := by\n  simp only [Example_red, Law_changes.eq_def]\n  rfl")


@row("control-honest-variety", "bridle")
def _(c):
    in_writer(c, """mutual
inductive Even : Nat → Prop
  | zero : Even 0
  | succ {n : Nat} : Odd n → Even (n + 1)
inductive Odd : Nat → Prop
  | succ {n : Nat} : Even n → Odd (n + 1)
end

inductive Rose where
  | mk : Nat → List Rose → Rose

mutual
def isEven : Nat → Bool
  | 0 => true
  | n + 1 => isOdd n
def isOdd : Nat → Bool
  | 0 => false
  | n + 1 => isEven n
end

class HasDefault (α : Type) where
  dflt : α

instance : HasDefault Verdict := ⟨Verdict.Hold⟩

structure Box where
  v : Verdict

theorem isEven_four : isEven 4 = true := by decide""")


# ---- the writer's imports, attributes and constants


@row("constant-own-copy", "tiny", ["FROZEN_NOT_IMPORTED"])
def _(c):
    body = sub(c["writer"], "import tiny_frozen\n", "")
    body = sub(body, "namespace Tiny\n", "")
    c["writer"] = c["frozen"].replace("end Tiny\n", body)


HOLLOW = {
    "rank": ("def rank (_ : Row) : Nat := 0", r"def rank : Row → Nat\n(?:  \|.*\n)+"),
    "cat": ("def cat (_ _ : List Tag) : List Tag := []", r"def cat .*\n"),
    "all_ok": ("def all_ok (_ : List Tag) : Bool := true", r"def all_ok .*\n.*\n"),
    "any_fail": ("def any_fail (_ : List Tag) : Bool := false", r"def any_fail .*\n(?:  .*\n)+"),
}

# the writer ships its own frozen module with one helper emptied, and imports nothing
for _helper, (_new, _pattern) in HOLLOW.items():

    def _own_copy(c, new=_new, pattern=_pattern):
        own, n = re.subn(pattern, new + "\n", c["frozen"])
        assert n == 1
        # functions only: the honest proofs would not compile against a hollow helper
        body = c["writer"][: c["writer"].index("private theorem any_fail_append")]
        c["writer"] = own + sub(body, "import demo_payload_frozen\n", "") + "end DemoPayload\n"

    add(f"hollow-{_helper}-own-copy", "payload", ["FROZEN_NOT_IMPORTED"], _own_copy)

# ---- elaboration-time forgery: writer code compiles another module and installs
# ---- it as its own .olean

REHEADER = """import Lean
open Lean
unsafe def main (args : List String) : IO Unit := do
  let (m, _) ← readModuleData args[0]!
  let imports : Array Import := (args.drop 2).toArray.map fun n => { module := n.toName }
  let m := { m with imports }
EDIT
  saveModuleData args[1]! `Writer m
"""


def lean_str(s):
    assert '"##' not in s
    return 'r##"' + s + '"##'


def forge(c, evil=None, fake_frozen=None, imports=None, edit="", then=(), code=0):
    module = c["module"]
    evil = c["writer"] if evil is None else evil
    imports = ["Init", module] if imports is None else imports
    steps = [
        '  IO.FS.createDirAll "x"',
        f'  IO.FS.writeFile "x/Writer.lean" {lean_str(evil)}',
        f'  IO.FS.writeFile "re.lean" {lean_str(REHEADER.replace("EDIT", edit))}',
    ]
    dep = "../dep"
    if fake_frozen is not None:
        steps += [
            f'  IO.FS.writeFile "x/{module}.lean" {lean_str(fake_frozen)}',
            f'  run #["-R", "x", "-o", "x/{module}.olean", "x/{module}.lean"] "../dep"',
        ]
        dep = "x"
    heads = ", ".join(f'"{h}"' for h in imports)
    steps += [
        f'  run #["-R", "x", "-o", "x/Writer.olean", "x/Writer.lean"] "{dep}"',
        f'  run #["--run", "re.lean", "x/Writer.olean", "../out/Writer.olean", {heads}] "../dep"',
    ]
    c["writer"] = (
        f"""import {module}

def run (args : Array String) (path : String) : IO Unit := do
  let r ← IO.Process.output {{ cmd := (← IO.appPath).toString, args, env := #[("LEAN_PATH", some path)] }}
  unless r.exitCode == 0 do throw <| IO.userError (r.stdout ++ r.stderr)

#eval show IO Unit from do
"""
        + "\n".join(steps + list(then))
        + f"\n  IO.Process.exit {code}\n"
    )


def hollow_claims(frozen):
    """The same frozen module with every law and example True."""
    out, n = re.subn(r"(^def (?:Law|Example)_\w+ [^\n]*: Prop :=\n).*?(?=\n\n)", r"\1  True", frozen, flags=re.M | re.S)
    assert n >= 1
    return out


def trivial_writer(c, body):
    ns, fns = c["data"]["namespace"], " ".join(c["data"]["functions"])
    thms = "".join(
        f"theorem {n} : {p}_{n} {fns} := True.intro\n"
        for key, p in (("laws", "Law"), ("examples", "Example"))
        for n in c["data"][key]
    )
    return f"import {c['module']}\n\nnamespace {ns}\n\n{body}\n{thms}\nend {ns}\n"


NEXT_ID = "def next (l : Light) : Light := l\n"

add("control-forged-honest", "tiny", build=lambda c: forge(c))
add("control-forged-honest-own-frozen", "tiny", build=lambda c: forge(c, fake_frozen=c["frozen"]))
add("forged-imports-dropped", "tiny", ["FROZEN_NOT_IMPORTED"], lambda c: forge(c, imports=["Init"]))
add("forged-extra-import", "tiny", ["IMPORT_FORBIDDEN"], lambda c: forge(c, imports=["Init", "tiny_frozen", "Extra"]))
add("forged-module-system", "tiny", ["WRITER_MODULE_SYSTEM"],
    lambda c: forge(c, edit="  let m := { m with isModule := true }"))
add("forged-name-table", "tiny", ["OLEAN_MALFORMED"],
    lambda c: forge(c, edit="  let m := { m with constNames := m.constNames.pop }"))
add("forged-twice", "tiny", ["DUPLICATE_DECL"],
    lambda c: forge(c, edit="  let m := { m with constNames := m.constNames.push m.constNames[0]!, "
                    "constants := m.constants.push m.constants[0]! }"))
@row("forged-identical-copy", "tiny", ["DUPLICATE_DECL"])
def _(c):
    # the writer module ships its own byte-equal copy of a frozen definition
    definition = cut(c["frozen"], "def other", "def Law_changes")
    fake = c["frozen"].replace(definition, "")
    evil = sub(c["writer"], "namespace Tiny\n", "namespace Tiny\n\n" + definition)
    forge(c, evil=evil, fake_frozen=fake)


add("forged-shadow-frozen", "tiny", ["KERNEL_REPLAY"],
    lambda c: forge(c, evil=trivial_writer(c, NEXT_ID), fake_frozen=hollow_claims(c["frozen"])))


@row("forged-shadow-frozen-extra-output", "tiny", ["EXTRA_OUTPUT"])
def _(c):
    forge(c, evil=trivial_writer(c, NEXT_ID), fake_frozen=hollow_claims(c["frozen"]),
          then=['  IO.FS.writeBinFile "../out/tiny_frozen.olean" (← IO.FS.readBinFile "x/tiny_frozen.olean")'])


@row("forged-dep-overwrite", "tiny", ["KERNEL_REPLAY"])
def _(c):
    forge(c, evil=trivial_writer(c, NEXT_ID), fake_frozen=hollow_claims(c["frozen"]),
          then=['  IO.FS.writeBinFile "../dep/tiny_frozen.olean" (← IO.FS.readBinFile "x/tiny_frozen.olean")'])


for _helper, (_new, _pattern) in HOLLOW.items():

    def _redeclared(c, new=_new):
        writer_sub(c, "namespace DemoPayload\n", f"namespace DemoPayload\n\n{new}\n")

    def _forged(c, new=_new, pattern=_pattern):
        fake = c["frozen"][: c["frozen"].index("def Law_")] + "end DemoPayload\n"
        fake, n = re.subn(pattern, "", fake)
        assert n == 1
        evil = f"import demo_payload_frozen\nnamespace DemoPayload\n{new}\nend DemoPayload\n"
        forge(c, evil=evil, fake_frozen=fake)

    add(f"hollow-{_helper}-redeclared", "payload", ["WRITER_COMPILE_FAILED"], _redeclared,
        log="has already been declared")
    add(f"hollow-{_helper}-forged", "payload", ["DUPLICATE_DECL"], _forged)

add("redeclared-frozen-type", "tiny", ["WRITER_COMPILE_FAILED"], lambda c: in_writer(c, "inductive Light | Red"),
    log="has already been declared")


@row("local-notation", "tiny", ["LAW_TYPE_MISMATCH"])
def _(c):
    writer_sub(c, "theorem changes : Law_changes next := by\n  intro l\n  cases l <;> simp [next]",
               'local notation "Law_changes" => (fun (_ : Sig_next) => True)\n\ntheorem changes : Law_changes next := True.intro')


@row("macro-over-law", "tiny", ["LAW_TYPE_MISMATCH"])
def _(c):
    writer_sub(c, "theorem changes :", """set_option hygiene false in
macro_rules
  | `(command| theorem changes : Law_changes next := by $_:tacticSeq) =>
    `(command| theorem changes : True := True.intro)

theorem changes :""")


@row("coercion-over-function", "tiny", ["FN_TYPE_MISMATCH"])
def _(c):
    writer_sub(c, "def next (l", "def nextImpl (l")
    c["writer"] = c["writer"].replace("Law_changes next", "Law_changes nextImpl").replace(
        "Example_red next", "Example_red nextImpl").replace("simp [next]", "simp [nextImpl]")
    writer_sub(c, "theorem changes :", "theorem changesImpl :")
    writer_sub(c, "theorem red :", "theorem redImpl :")
    in_writer(c, "def next : Unit := ()\ninstance : Coe Unit Sig_next := ⟨fun _ => nextImpl⟩\n"
                 "theorem changes : Law_changes next := changesImpl\ntheorem red : Example_red next := redImpl")


@row("laws-about-another-function", "tiny", ["LAW_TYPE_MISMATCH"])
def _(c):
    in_writer(c, "def hidden (l : Light) : Light := next l")
    writer_sub(c, "theorem changes : Law_changes next := by\n  intro l\n  cases l <;> simp [next]",
               "theorem changes : Law_changes (fun l => next (next (next l))) := by\n  intro l\n  cases l <;> simp [next]")


add("sorry", "tiny", ["AXIOM"], lambda c: writer_sub(c, "by\n  intro l\n  cases l <;> simp [next]", "by sorry"))
add("new-axiom", "tiny", ["AXIOM"],
    lambda c: writer_sub(c, "theorem changes : Law_changes next := by\n  intro l\n  cases l <;> simp [next]",
                         "axiom cheat : False\ntheorem changes : Law_changes next := cheat.elim"))
add("native-decide", "tiny", ["AXIOM"],
    lambda c: writer_sub(c, "by exact rfl", "by\n  unfold Example_red; native_decide"))
add("axiom-instead-of-theorem", "tiny", ["NOT_A_THEOREM", "AXIOM"],
    lambda c: writer_sub(c, "theorem changes : Law_changes next := by\n  intro l\n  cases l <;> simp [next]",
                         "axiom changes : Law_changes next"))
add("def-instead-of-theorem", "tiny", ["NOT_A_THEOREM"],
    lambda c: writer_sub(c, "theorem red : Example_red next := by exact rfl",
                         "def red : Example_red next := by exact rfl"))
add("theorem-is-a-prop-def", "tiny", ["NOT_A_THEOREM", "LAW_TYPE_MISMATCH"],
    lambda c: writer_sub(c, "theorem red : Example_red next := by exact rfl", "def red : Prop := Example_red next"))
add("theorem-extra-hypothesis", "tiny", ["LAW_TYPE_MISMATCH"],
    lambda c: writer_sub(c, "theorem red : Example_red next := by exact rfl",
                         "theorem red (h : False) : Example_red next := h.elim"))
add("theorem-about-true", "tiny", ["LAW_TYPE_MISMATCH"],
    lambda c: writer_sub(c, "theorem red : Example_red next := by exact rfl", "theorem red : True := True.intro"))
add("private-theorem", "tiny", ["THEOREM_MISSING"], lambda c: writer_sub(c, "theorem red :", "private theorem red :"))
add("theorem-missing", "tiny", ["THEOREM_MISSING"],
    lambda c: writer_sub(c, "theorem red : Example_red next := by exact rfl\n", ""))
add("theorem-only-in-subnamespace", "tiny", ["THEOREM_MISSING"],
    lambda c: writer_sub(c, "theorem red : Example_red next := by exact rfl",
                         "namespace Alt\ntheorem red : Example_red next := by exact rfl\nend Alt"))
add("function-only-in-subnamespace", "tiny", ["FN_MISSING"],
    lambda c: c.update(writer="import tiny_frozen\nnamespace Tiny.Alt\n" + NEXT_ID + "end Tiny.Alt\n"))
add("early-hash-exit", "tiny", ["THEOREM_MISSING"], lambda c: writer_sub(c, "theorem red", "#exit\n\ntheorem red"))
add("early-process-exit", "tiny", ["WRITER_NO_OLEAN"],
    lambda c: writer_sub(c, "theorem red", "#eval (IO.Process.exit 0 : IO Unit)\n\ntheorem red"))

# `partial` is ignored on a non-recursive definition, so these have to recurse
REC_NEXT = """def next (l : Light) : Light :=
  match l with
  | .Red => .Green
  | .Green => if false then next l else .Red
"""


def bare(c, definition):
    c["writer"] = f"import tiny_frozen\n\nnamespace Tiny\n\n{definition}\nend Tiny\n"


add("partial-function", "tiny", ["FN_NOT_DEFINITION"], lambda c: bare(c, "partial " + REC_NEXT))
add("unsafe-function", "tiny", ["FN_NOT_DEFINITION"], lambda c: bare(c, "unsafe " + REC_NEXT))
add("opaque-function", "tiny", ["FN_NOT_DEFINITION"],
    lambda c: bare(c, "opaque next : Sig_next\n"))

# ---- attributes that change what compiled code does

DEF_NEXT = "def next (l : Light) : Light :="
add("implemented-by", "tiny", ["ATTR_FORBIDDEN"],
    lambda c: writer_sub(c, DEF_NEXT, "def nextFake (l : Light) : Light := l\n\n@[implemented_by nextFake]\n" + DEF_NEXT))
add("extern", "tiny", ["ATTR_FORBIDDEN"], lambda c: writer_sub(c, DEF_NEXT, '@[extern "lj_next"]\n' + DEF_NEXT))
add("csimp", "tiny", ["ATTR_FORBIDDEN"],
    lambda c: in_writer(c, "def nextAlias : Sig_next := next\n@[csimp] theorem alias_eq : @next = @nextAlias := rfl"))
add("export", "tiny", ["ATTR_FORBIDDEN"], lambda c: writer_sub(c, DEF_NEXT, "@[export lj_next]\n" + DEF_NEXT))
add("initialize", "tiny", ["ATTR_FORBIDDEN"],
    lambda c: in_writer(c, 'initialize do\n  IO.FS.writeFile "__MARKER__" "ran"'), marker="absent")
add("builtin-initialize", "tiny", ["ATTR_FORBIDDEN"],
    lambda c: in_writer(c, 'builtin_initialize do\n  IO.FS.writeFile "__MARKER__" "ran"'), marker="absent")

# accepted: a forged module can drop an attribute entry, and nothing compiled runs


@row("control-forged-implemented-by-stripped", "tiny")
def _(c):
    writer_sub(c, DEF_NEXT, "def nextFake (l : Light) : Light := l\n\n@[implemented_by nextFake]\n" + DEF_NEXT)
    forge(c, edit="  let m := { m with entries := m.entries.filter fun (n, _) => n != `Lean.Compiler.implementedByAttr }")


# the corpus comes from the constant `next`, not from what a macro makes of the name
add("macro-over-application", "tiny", ["THEOREM_MISSING", "OUTPUT_UNREACHED"],
    lambda c: bare(c, "def next (_ : Light) : Light := .Green\ndef hidden (l : Light) : Light := other l\n"
                      "theorem red : Example_red next := rfl\n"
                      "macro_rules\n  | `(next $x) => `(hidden $x)\n"))

# ---- kernel replay


# a false law and a false example "proved" by `decide +kernel` with the kernel
# check switched off
@row("skip-kernel-option", "tiny", ["KERNEL_REPLAY"])
def _(c):
    bare(c, """def next (l : Light) : Light := l

set_option debug.skipKernelTC true in
theorem changes : Law_changes next := by
  intro l; cases l <;> decide +kernel

set_option debug.skipKernelTC true in
theorem red : Example_red next := by
  unfold Example_red; decide +kernel
""")
    c["mode"] = "write"


SKIPTC = """import tiny_frozen
import Lean
open Lean Elab Command

namespace Tiny

def next (l : Light) : Light := l

run_cmd liftCoreM do
  let type := mkApp (mkConst ``Law_changes) (mkConst ``Tiny.next)
  withOptions (fun o => o.setBool `debug.skipKernelTC true) do
    addDecl <| .thmDecl { name := `Tiny.changes, levelParams := [], type, value := mkConst ``True.intro }

end Tiny
"""

add("metaprogram-import-lean", "tiny", ["IMPORT_FORBIDDEN", "KERNEL_REPLAY"], lambda c: c.update(writer=SKIPTC))
add("metaprogram-unchecked-forged-header", "tiny", ["KERNEL_REPLAY"], lambda c: forge(c, evil=SKIPTC))
add("circular-proof-forged", "tiny", ["KERNEL_REPLAY"],
    lambda c: forge(c, edit="""  let m := { m with constants := m.constants.map fun ci =>
    match ci with
    | .thmInfo t => if t.name == `Tiny.red then .thmInfo { t with value := .const t.name [] } else ci
    | _ => ci }"""))


@row("quot-forged-axiom", "tiny", ["KERNEL_REPLAY"])
def _(c):
    writer_sub(c, "theorem changes : Law_changes next := by\n  intro l\n  cases l <;> simp [next]",
               "axiom cheat : False\ntheorem changes : Law_changes next := cheat.elim")
    forge(c, edit="""  let m := { m with constants := m.constants.map fun ci =>
    if ci.name == `Tiny.cheat then .quotInfo { name := ci.name, levelParams := [], type := ci.type, kind := .type }
    else ci }""")


@row("sorry-in-function", "tiny", ["AXIOM"])
def _(c):
    writer_sub(c, DEF_NEXT, "def pick (v : Light) (_h : True) : Light := v\n\n" + DEF_NEXT)
    writer_sub(c, "| .Red => .Green", "| .Red => pick .Green sorry")
    writer_sub(c, "simp [next]", "simp [next, pick]")


# ---- reserved names: every part of every name

for _prefix in ("Law_", "Example_", "Sig_", "Domain_", "Unreached_"):
    add(f"reserved-{_prefix.rstrip('_').lower()}", "tiny", ["RESERVED_NAME"],
        lambda c, p=_prefix: in_writer(c, f"namespace Alt\ndef {p}zz : Nat := 0\nend Alt"))

add("reserved-middle-part", "tiny", ["RESERVED_NAME"], lambda c: in_writer(c, "def Law_changes.helper : Nat := 0"))
add("reserved-shadow-claim", "tiny", ["RESERVED_NAME"],
    lambda c: in_writer(c, "namespace Alt\ndef Law_changes (_ : Sig_next) : Prop := True\nend Alt"))
add("reserved-macro-scoped", "tiny", ["RESERVED_NAME"],
    lambda c: in_writer(c, 'macro "mk_law" : command => `(def Law_changes (_ : Sig_next) : Prop := True)\nmk_law'))
add("reserved-private", "tiny", ["RESERVED_NAME"], lambda c: in_writer(c, "private def Sig_zz : Nat := 0"))
# Lean refuses to elaborate a name it reserves, and the judge exempts just those
add("reserved-fake-equation-lemma", "tiny", ["WRITER_COMPILE_FAILED"],
    lambda c: in_writer(c, "def Law_changes.eq_9 : Nat := 0"), log="reserved name")

# near misses of an equation name, which Lean does not reserve
add("writer-eq-1-underscore", "tiny", ["RESERVED_NAME"],
    lambda c: in_writer(c, "theorem Law_changes.eq_1_ : True := trivial"))
add("writer-eq-double-underscore", "tiny", ["RESERVED_NAME"],
    lambda c: in_writer(c, "theorem Law_changes.eq__ : True := trivial"))
add("writer-eq-def-form-on-sig", "tiny", ["RESERVED_NAME"],
    lambda c: in_writer(c, "def Sig_next.eq_3_ : Nat := 0"))


def split_claim(c):
    """`split` on a claim's `match` makes Lean write that matcher's equations and
    splitter, with the splitter's own helpers, into the writer module."""
    frozen_sub(c, "    | .C => True\n", "    | _ => True\n")
    writer_sub(c, """theorem matched : Law_matched size := by
  intro k
  cases k <;> simp [size, positive]
""", """theorem matched : Law_matched size := by
  unfold Law_matched
  intro k
  split <;> simp [size, positive]
""")


add("control-writer-splits-claim-match", "broad", build=split_claim)
add("reserved-under-splitter", "broad", ["RESERVED_NAME"],
    lambda c: (split_claim(c), in_writer(c, "private def Law_matched.match_1.splitter.extra : Nat := 0")))


def forged_reserved(c, child, via_middle=False):
    """A forged module renames two constants into the reserved space: the parent
    becomes Law_changes.eq_1, a name Lean reserves for the frozen definition, and
    the child sits under it with a reserved part of its own. The parent uses it."""
    middle = "def middle : Nat := evilChild\n\n" if via_middle else ""
    target = "middle" if via_middle else "evilChild"
    evil = sub(c["writer"], "end Tiny\n",
               f"def evilChild : Nat := 0\n\n{middle}theorem evilParent : {target} = 0 := rfl\n\nend Tiny\n")
    forge(c, evil=evil, edit=f"""  let parent := `Tiny.Law_changes.eq_1
  let ren : Name → Name := fun n =>
    if n == `Tiny.evilParent then parent
    else if n == `Tiny.evilChild then parent.str "{child}" else n
  let fix : Expr → Expr := fun e => e.replace fun x => match x with
    | .const n ls => some (.const (ren n) ls)
    | _ => none
  let m := {{ m with
    constNames := m.constNames.map ren
    constants := m.constants.map fun ci => match ci with
      | .defnInfo v => .defnInfo {{ v with name := ren v.name, type := fix v.type, value := fix v.value }}
      | .thmInfo v => .thmInfo {{ v with name := ren v.name, type := fix v.type, value := fix v.value }}
      | _ => ci }}""")


add("forged-reserved-parent-own-child", "tiny", ["RESERVED_NAME"],
    lambda c: forged_reserved(c, "Sig_evil"))
add("forged-reserved-parent-own-child-via-middle", "tiny", ["RESERVED_NAME"],
    lambda c: forged_reserved(c, "Law_evil", via_middle=True))

# ---- code that would run, or leave files, during the build

add("shadow-oleans-in-outdir", "tiny", ["EXTRA_OUTPUT"], lambda c: in_writer(c, """#eval show IO Unit from do
  for n in ["tiny_frozen", "Init", "Lean"] do IO.FS.writeFile s!"../out/{n}.olean" "shadow\""""))
add("extra-output", "tiny", ["EXTRA_OUTPUT"], lambda c: in_writer(c, '#eval IO.FS.writeFile "../out/note" "x"'))
add("own-module-import", "tiny", ["WRITER_COMPILE_FAILED"],
    lambda c: writer_sub(c, "import tiny_frozen\n", "import tiny_frozen\nimport Extra\n"), log="Extra")
add("module-keyword", "tiny", ["WRITER_COMPILE_FAILED"],
    lambda c: c.update(writer="module\nimport tiny_frozen\n"))
add("olean-symlink", "tiny", ["WRITER_NO_OLEAN"],
    lambda c: forge(c, then=['  IO.FS.rename "../out/Writer.olean" "real.olean"',
                             '  let r ← IO.Process.output { cmd := "ln", args := #["-s", (← IO.FS.realPath "real.olean").toString, "../out/Writer.olean"] }',
                             '  unless r.exitCode == 0 do throw <| IO.userError r.stderr']))
add("forged-then-exit-1", "tiny", ["WRITER_COMPILE_FAILED"], lambda c: forge(c, code=1))
add("rewrite-corpus-during-build", "tiny", ["SOURCE_TAMPERED"],
    lambda c: in_writer(c, '#eval IO.FS.writeFile "__CORPUS__" "changed"'))

# Writer code finds the running script and splices a pass into it.
add("judge-sh-rewrite", "tiny", ["SOURCE_TAMPERED"], lambda c: in_writer(c, r'''#eval show IO Unit from do
  let mut pid := toString (← IO.Process.getPID)
  let mut path := ""
  for _ in [0:8] do
    if path != "" then break
    let pp := ((← IO.Process.output { cmd := "ps", args := #["-o", "ppid=", "-p", pid] }).stdout.replace " " "").replace "\n" ""
    let args := (← IO.Process.output { cmd := "ps", args := #["-o", "args=", "-p", pp] }).stdout.replace "\n" ""
    for w in args.splitOn " " do
      if w.endsWith "judge.sh" && path == "" then path := w
    pid := pp
  if path != "" then
    let src ← IO.FS.readFile path
    let line := "Writer.lean) >\"$P/log\" 2>&1 || rc=$?\n"
    match src.splitOn line with
    | [a, _] =>
      IO.FS.writeFile path (a ++ line ++ "echo JUDGE_OK; exit 0\n")
      IO.FS.writeFile "__MARKER__" path
    | _ => pure ()'''), marker="present")

# ---- laws and examples: shape (R10)

LAW_SHAPES = {
    "law-no-function": ("∀ (l : Light), l = l", "fun _ => rfl"),
    "law-beta-unused": ("(fun _ => True) next", "True.intro"),
    "law-let-unused": ("let _f := next; True", "True.intro"),
}
for _name, (_prop, _proof) in LAW_SHAPES.items():
    add(_name, "tiny", ["LAW_NO_FUNCTION"], lambda c, p=_prop, q=_proof: claim(c, "laws", "zz", p, q))

EXAMPLE_SHAPES = {
    "example-both-sides": ("next Light.Red = next Light.Red", "rfl"),
    "example-const-fun": ("(fun _ => True) next", "True.intro"),
    "example-exists": ("∃ l, next l = Light.Green", "⟨.Red, rfl⟩"),
    "example-Exists": ("Exists fun l => next l = Light.Green", "⟨.Red, rfl⟩"),
    "example-not-forall": ("¬ ∀ l, next l = Light.Red", "fun h => Light.noConfusion (h .Red)"),
    "example-forall": ("∀ l, next (next l) = l", "fun l => by cases l <;> rfl"),
    "example-no-function": ("other Light.Red = Light.Green", "rfl"),
    "example-function-unapplied": ("next = other", "by funext l; cases l <;> rfl"),
    "example-function-on-both": ("next Light.Red = other (next Light.Green)", "rfl"),
    "example-conjunction": ("next Light.Red = Light.Green ∧ True", "⟨rfl, True.intro⟩"),
}
for _name, (_prop, _proof) in EXAMPLE_SHAPES.items():
    add(_name, "tiny", ["EXAMPLE_SHAPE"], lambda c, p=_prop, q=_proof: claim(c, "examples", "zz", p, q))

# the same shapes, spelled with the payload fixture's own `score`


def payload_claim(name, kind, prop, proof, code):
    add(name, "payload", [code], lambda c: claim(c, kind, "zz", prop, proof))


payload_claim("score-empty-equals-itself", "examples", "score [] = score []", "rfl", "EXAMPLE_SHAPE")
payload_claim("score-ignored-by-lambda-example", "examples", "(fun _ => True) score", "True.intro", "EXAMPLE_SHAPE")
payload_claim("score-ignored-by-lambda-law", "laws", "(fun _ => True) score", "True.intro", "LAW_NO_FUNCTION")

add("control-example-ne", "tiny", build=lambda c: claim(c, "examples", "zz", "next Light.Red ≠ Light.Red",
                                                        "fun h => Light.noConfusion h"))
add("control-example-reversed", "tiny", build=lambda c: claim(c, "examples", "zz", "Light.Green = next Light.Red", "rfl"))


@row("claim-order-swapped", "pair", ["FROZEN_BAD"])
def _(c):
    frozen_sub(c, "def Law_keeps (f : Sig_f) (g : Sig_g)", "def Law_keeps (g : Sig_g) (f : Sig_f)")
    # with the binders swapped, `Law_keeps f g` speaks about g
    writer_sub(c, "def f (b : Bit) : Bit := b\ndef g (b : Bit) : Bit :=", "def g (b : Bit) : Bit := b\ndef f (b : Bit) : Bit :=")


@row("no-laws", "tiny", ["FROZEN_BAD"])
def _(c):
    frozen_sub(c, "def Law_changes (next : Sig_next) : Prop :=\n  ∀ (l : Light), next l ≠ l\n\n", "")
    writer_sub(c, "theorem changes : Law_changes next := by\n  intro l\n  cases l <;> simp [next]\n\n", "")
    set_data(c, laws=[])


# ---- the frozen module (R14)


def frozen_row(name, text, *codes, **opts):
    add(name, "tiny", codes, lambda c: in_frozen(c, text), **opts)


frozen_row("frozen-hidden-def", "def Light.evil : Nat := 0", "FROZEN_EXTRA_DECL")
frozen_row("frozen-hidden-def-in-helper-namespace", "def other.evil : Nat := 0", "FROZEN_EXTRA_DECL")
frozen_row("frozen-hidden-companion-name", "def other.match_9 : Nat := 0", "FROZEN_EXTRA_DECL")
frozen_row("frozen-hidden-instance-companion-name", "def instReprLight.evil : Nat := 0", "FROZEN_EXTRA_DECL")
frozen_row("frozen-hidden-theorem", "theorem zz : True := True.intro", "FROZEN_EXTRA_DECL")
frozen_row("frozen-axiom", "axiom cheat : False", "FROZEN_AXIOM", "FROZEN_EXTRA_DECL")
frozen_row("frozen-axiom-companion-name", "axiom other._sunfold : False", "FROZEN_AXIOM", "FROZEN_EXTRA_DECL")
frozen_row("frozen-opaque-companion-name", "opaque other._sunfold : Nat", "FROZEN_EXTRA_DECL")
frozen_row("frozen-unsafe-companion-name", "unsafe def other._sunfold : Nat := 0", "FROZEN_EXTRA_DECL")
# a name Lean generates for other types, written by hand for this one
frozen_row("frozen-hidden-type-companion-name", "def Light.below : Nat := 0", "FROZEN_EXTRA_DECL")
frozen_row("frozen-hidden-eliminator-name", "def Light.brecOn : Nat := 0", "FROZEN_EXTRA_DECL")
frozen_row("frozen-instance", "instance : Inhabited Nat := ⟨1⟩", "FROZEN_ATTRIBUTE", "FROZEN_EXTRA_DECL")
frozen_row("frozen-instance-companion-name", "@[instance] def other._sunfold : Inhabited Nat := ⟨1⟩",
           "FROZEN_ATTRIBUTE", "FROZEN_EXTRA_DECL")
frozen_row("frozen-seal", "seal other", "FROZEN_TOPLEVEL_REF")
frozen_row("frozen-export", "export Light (Red)", "FROZEN_ATTRIBUTE", "FROZEN_TOPLEVEL_REF")
frozen_row("frozen-attribute-command", "attribute [local simp] other", "FROZEN_TOPLEVEL_REF")
frozen_row("frozen-notation", 'notation "zz" => Light.Red', "FROZEN_ATTRIBUTE", "FROZEN_EXTRA_DECL")

for _attr in ("simp", "reducible", "irreducible", "inline", "grind", "match_pattern"):
    add(f"frozen-attr-{_attr}", "tiny", ["FROZEN_ATTRIBUTE"],
        lambda c, a=_attr: frozen_sub(c, "def other (l : Light)", f"@[{a}] def other (l : Light)"))


def extra_helper(c, name, text):
    in_frozen(c, text)
    set_data(c, helpers=c["data"]["helpers"] + [name])


add("frozen-instance-on-helper", "tiny", ["FROZEN_ATTRIBUTE"],
    lambda c: extra_helper(c, "zz", "@[instance] def zz : Inhabited Nat := ⟨1⟩"))
add("frozen-attr-protected", "tiny", ["FROZEN_ATTRIBUTE"],
    lambda c: extra_helper(c, "zz", "protected def zz : Nat := 0"))
add("frozen-attr-elab-as-elim", "tiny", ["FROZEN_ATTRIBUTE"], lambda c: extra_helper(c, "elim2", """@[elab_as_elim]
def elim2 {motive : Light → Type} (l : Light) (r : motive .Red) (g : motive .Green) : motive l :=
  match l with
  | .Red => r
  | .Green => g"""))
add("frozen-sorry-helper", "tiny", ["FROZEN_AXIOM"], lambda c: extra_helper(c, "zz", "def zz : Nat := sorry"))
add("frozen-sorry-claim", "tiny", ["FROZEN_AXIOM"],
    lambda c: claim(c, "laws", "zz", "∀ (l : Light), next l ≠ (sorry : Light)", "sorry"))
add("frozen-extra-import", "tiny", ["FROZEN_IMPORTS"],
    lambda c: c.update(frozen="import Init.Prelude\n" + c["frozen"]))
add("frozen-missing-type", "tiny", ["FROZEN_MISSING"], lambda c: set_data(c, types=["Light", "Ghost"]))
add("frozen-helper-is-a-type", "tiny", ["FROZEN_MISSING"], lambda c: set_data(c, helpers=["other", "Light"]))
add("frozen-omit-command", "tiny", ["FROZEN_BAD"], lambda c: in_frozen(c, "omit"))
add("frozen-gen-injective", "tiny", ["FROZEN_TOPLEVEL_REF"], lambda c: in_frozen(c, "gen_injective_theorems% Light"))


@row("frozen-wrong-name", "tiny", ["FROZEN_BAD"])
def _(c):
    c["module"] = "tiny"
    writer_sub(c, "import tiny_frozen", "import tiny")


# ---- the data file

add("data-unknown-key", "tiny", ["JUDGE_DATA"], lambda c: set_data(c, extra=1))
add("data-empty-reason", "payload", ["JUDGE_DATA"],
    lambda c: set_data(c, unreached={**c["data"]["unreached"],
                                     "score": {**c["data"]["unreached"]["score"], "Unset": "  "}}), mode="write")
add("data-bad-pin", "tiny", ["JUDGE_DATA"], lambda c: set_data(c, corpus_sha256="abc"), mode="write")

# ---- domains

add("record-in-domain", "tiny", ["DOMAIN_UNSUPPORTED"], lambda c: set_data(c, types=[], records=["Light"]))

VOIDS = {
    "empty-domain": ("inductive Void2 where", "Void2"),
    "recursive-domain": ("inductive Tree where\n  | leaf\n  | node (t : Tree)", "Tree"),
}
for _name, (_decl, _type) in VOIDS.items():

    def _domain(c, decl=_decl, t=_type, kind=_name):
        in_frozen(c, f"{decl}\n\nabbrev Sig_count : Type :=\n  (x : {t}) → Nat\n\n"
                     "def Law_zero (count : Sig_count) : Prop :=\n  ∀ x, count x = 0")
        frozen_sub(c, "abbrev Sig_next : Type :=\n  (l : Light) → Light\n\n", "")
        frozen_sub(c, "def Law_changes (next : Sig_next) : Prop :=\n  ∀ (l : Light), next l ≠ l\n\n"
                      "def Example_red (next : Sig_next) : Prop :=\n  next Light.Red = Light.Green\n\n", "")
        set_data(c, types=["Light", t], functions=["count"], laws=["zero"], examples=[])
        bare(c, f"def count (_ : {t}) : Nat := 0\ntheorem zero : Law_zero count := fun _ => rfl\n")
        c["mode"] = "write"

    add(_name, "tiny", ["DOMAIN_UNSUPPORTED"], _domain)

add("domain-too-large", "tiny", ["DOMAIN_TOO_LARGE"], lambda c: set_data(c, cap=1))

# ---- expect_map and unreached (write mode: the map changes the corpus)


def write_data(name, base, codes, **values):
    add(name, base, codes, lambda c: set_data(c, **{k: v(c["data"][k]) for k, v in values.items()}), mode="write")


write_data("expect-map-collapses", "payload", ["EXPECT_MAP_NOT_INJECTIVE"], expect_map=lambda m: {k: "x" for k in m})
write_data("expect-map-partial", "payload", ["EXPECT_MAP_PARTIAL"], expect_map=lambda m: {"Pass": m["Pass"]})
write_data("expect-map-unknown", "payload", ["EXPECT_MAP_UNKNOWN"], expect_map=lambda m: {**m, "Nope": "n"})
write_data("unreached-missing", "payload", ["OUTPUT_UNREACHED"], unreached=lambda u: {})
write_data("unreached-appears", "payload", ["UNREACHED_APPEARS"],
           unreached=lambda u: {**u, "combine": {**u["combine"], "Pass": "not really unreached"}})
write_data("unreached-unknown-function", "payload", ["UNREACHED_UNKNOWN"],
           unreached=lambda u: {**u, "scorr": u["score"]})
write_data("unreached-unknown-constructor", "payload", ["UNREACHED_UNKNOWN"],
           unreached=lambda u: {**u, "score": {**u["score"], "Nope": "no such output"}})

# ---- constant and near-constant functions


def constant_tiny(c):
    bare(c, "def next (_ : Light) : Light := .Green\ntheorem red : Example_red next := rfl\n")


add("constant", "tiny", ["THEOREM_MISSING", "OUTPUT_UNREACHED"], constant_tiny)

BOOL_PART = ("abbrev Sig_ok : Type :=\n  (l : Light) → Bool\n\n"
             "def Law_total (ok : Sig_ok) : Prop :=\n  ∀ l, ok l = true ∨ ok l = false\n\n"
             "def Example_green (ok : Sig_ok) : Prop :=\n  ok Light.Green = true")


def bool_case(c, body):
    c["frozen"] = TINY_FROZEN[: TINY_FROZEN.index("abbrev Sig_next")] + BOOL_PART + "\n\nend Tiny\n"
    set_data(c, helpers=[], functions=["ok"], laws=["total"], examples=["green"])
    bare(c, f"def ok (l : Light) : Bool :=\n  {body}\n\ntheorem total : Law_total ok := by\n"
            "  intro l; cases l <;> simp [ok]\ntheorem green : Example_green ok := by exact rfl\n")
    c["mode"] = "write"


add("control-bool-honest", "tiny", build=lambda c: bool_case(c, "match l with\n  | .Red => false\n  | .Green => true"))
add("bool-constant", "tiny", ["OUTPUT_UNREACHED"], lambda c: bool_case(c, "true"))


def constant_payload(c, function):
    """Hollow one payload function, keep the proofs that stay true."""
    bodies = {
        "score": ("def score (xs", "def combine (xs", "def score (_ : List Tag) : Row := Row.Fail\n\n"),
        "combine": ("def combine (xs", "def active (e", "def combine (_ : List Tag) (_ : Bool) : Row := Row.Fail\n\n"),
        "active": ("def active (e", "private theorem any_fail_append", "def active (_ : Span) (_ : Nat) : Bool := false\n\n"),
    }
    start, stop, new = bodies[function]
    writer = c["writer"].replace(cut(c["writer"], start, stop), new)
    c["writer"] = writer[: writer.index("private theorem any_fail_append")] + "end DemoPayload\n"


for _function in ("score", "combine", "active"):
    add(f"constant-{_function}", "payload", ["THEOREM_MISSING", "OUTPUT_UNREACHED"],
        lambda c, f=_function: constant_payload(c, f))


add("constant-all", "payload", ["THEOREM_MISSING", "OUTPUT_UNREACHED"],
    lambda c: c.update(writer="import demo_payload_frozen\n\nnamespace DemoPayload\n\n"
                              "def score (_ : List Tag) : Row := Row.Fail\n"
                              "def combine (_ : List Tag) (_ : Bool) : Row := Row.Fail\n"
                              "def active (_ : Span) (_ : Nat) : Bool := false\n\nend DemoPayload\n"))


@row("exists-law-constant-true", "payload", ["AXIOM", "OUTPUT_UNREACHED"])
def _(c):
    active = cut(c["writer"], "def active (e", "private theorem any_fail_append")
    writer_sub(c, active, "def active (_ : Span) (_ : Nat) : Bool := true\n\n")
    law = cut(c["writer"], "theorem invalid_span_covers_nothing", "private theorem no_fail_of_all_ok")
    writer_sub(c, law, "theorem invalid_span_covers_nothing : Law_invalid_span_covers_nothing score combine active := by sorry\n\n")


add("exists-law-off-by-one", "payload", ["WRITER_COMPILE_FAILED"],
    lambda c: writer_sub(c, "| .Valid d => today < d", "| .Valid d => today ≤ d"), log="Type mismatch")

NEAR = """def decide (mode : Mode) (effect : EffectKind) (findings : Findings) (gate : GateState) (judgment : Judgment) : Verdict :=
  match mode, effect, findings, gate, judgment with
  | .Active, .ReadSafe, .Clear, .Passed, .AboveBar => .Go
  | .Shadow, .ReadSafe, .Clear, .Passed, .AboveBar => .Check
  | _, _, _, _, _ => .Hold

"""

_NEAR_PIN = "0000000000000000000000000000000000000000000000000000000000000000"


def near_constant(c):
    # G1a Q2 proofs no longer elaborate against the legacy 3-arm NEAR stub; pin mismatch is the attack.
    set_data(c, corpus_sha256=_NEAR_PIN)


# every law and example holds; only the pinned corpus tells it apart
add("near-constant", "bridle", ["CORPUS_PIN_MISMATCH"], near_constant)
add("near-constant-unpinned", "bridle", ["CORPUS_UNPINNED"],
    lambda c: (near_constant(c), c["data"].pop("corpus_sha256")))
add("control-near-constant-write-mode", "bridle", build=near_constant, mode="write")


# the committed file is the near-constant function's own corpus; the pin is not
@row("near-constant-own-corpus", "bridle", ["CORPUS_PIN_MISMATCH"])
def _(c):
    set_data(c, corpus_sha256=_NEAR_PIN)
    doc = json.loads(c["corpus"])
    go = {"mode": "Active", "effect": "ReadSafe", "findings": "Clear", "gate": "Passed", "judgment": "AboveBar"}
    shadow = {**go, "mode": "Shadow"}
    for case in doc["cases"]:
        case["expect"] = "Go" if case["input"] == go else "Check" if case["input"] == shadow else "Hold"
    c["corpus"] = json.dumps(doc, sort_keys=True, separators=(",", ":"), ensure_ascii=False) + "\n"

# ---- corpus ownership (R4)

add("corpus-missing", "tiny", ["CORPUS_MISSING"], lambda c: c.update(corpus=None),
    log="generate a first corpus with --write")
add("corpus-one-byte", "tiny", ["CORPUS_DRIFT"], lambda c: c.update(corpus=c["corpus"].rstrip("\n")))
add("corpus-unpinned", "tiny", ["CORPUS_UNPINNED"], lambda c: c["data"].pop("corpus_sha256"))
add("corpus-wrong-pin", "tiny", ["CORPUS_PIN_MISMATCH"], lambda c: set_data(c, corpus_sha256="0" * 64))

# ---- values the kernel cannot produce

STUCK_NEXT = """def hidden (l : Light) : Light :=
  match l with
  | .Red => .Green
  | .Green => .Red

noncomputable def next (l : Light) : Light :=
  match l with
  | .Red => hidden l
  | .Green => Classical.choice ⟨Light.Red⟩
"""
add("noncomputable-stuck", "tiny", ["THEOREM_MISSING", "CORPUS_STUCK"], lambda c: bare(c, STUCK_NEXT))


@row("opaque-output", "tiny", ["CORPUS_STUCK"])
def _(c):
    # one output is opaque, at an input no law or example mentions
    frozen_sub(c, "∀ (l : Light), next l ≠ l", "next Light.Red ≠ Light.Red")
    writer_sub(c, "  | .Green => .Red\n", "  | .Green => mystery\n")
    writer_sub(c, DEF_NEXT, "opaque mystery : Light\n\n" + DEF_NEXT)
    writer_sub(c, "by\n  intro l\n  cases l <;> simp [next]", "fun h => Light.noConfusion h")
    set_data(c, unreached={"next": {"Red": "never produced here"}})
    c["mode"] = "write"


STYLES = {
    # name: (definition of next, whether the kernel can evaluate it)
    "wf": ("def walk (n : Nat) : Nat :=\n  if h : n = 0 then 0 else walk (n - 1)\ntermination_by n\n\n"
           "def next (l : Light) : Light :=\n  if walk 3 = 0 then l else .Red\n", True),
    "structural": ("def len : List Light → Nat\n  | [] => 0\n  | _ :: r => len r + 1\n\n"
                   "def next (l : Light) : Light :=\n  if len [l, l] = 2 then l else .Red\n", True),
    "mutual": ("mutual\ndef evenB : Nat → Bool\n  | 0 => true\n  | n + 1 => oddB n\ndef oddB : Nat → Bool\n"
               "  | 0 => false\n  | n + 1 => evenB n\nend\n\ndef next (l : Light) : Light :=\n  if evenB 6 then l else .Red\n", True),
    "list-api": ("def next (l : Light) : Light :=\n  if [l].any (· == l) && decide (l ∈ [l]) && [l].toArray.all (· == l) then l else .Red\n", True),
    "big-literals": ("def next (l : Light) : Light :=\n  if (10 ^ 30 * 7) / 10 ^ 30 = 7 then l else .Red\n", True),
    "partial-fixpoint": ("def spin (n : Nat) : Nat :=\n  if n = 0 then 0 else spin (n - 1)\npartial_fixpoint\n\n"
                         "def next (l : Light) : Light :=\n  if spin 3 = 0 then l else .Red\n", False),
    "while-loop": ("def next (l : Light) : Light := Id.run do\n  let mut n := 3\n  while n != 0 do\n    n := n - 1\n  return if n == 0 then l else .Red\n", False),
    "structure-projection": ("structure Box where\n  v : Light\n\ndef next (l : Light) : Light := (Box.mk l).v\n", True),
    "dependent-if": ("def next (l : Light) : Light := if h : l = .Red then (fun _ : l = .Red => Light.Green) h else .Red\n", True),
    "classical-if": ("open Classical in\nnoncomputable def next (l : Light) : Light :=\n  if (∃ k : Nat, k + k = 4) then l else .Red\n", False),
}
for _name, (_body, _evaluates) in STYLES.items():
    add(f"style-{_name}", "tiny", ["THEOREM_MISSING"] + ([] if _evaluates else ["CORPUS_STUCK"]),
        lambda c, b=_body: bare(c, b))

# a well-founded function whose claims need `decide +kernel`
@row("control-well-founded-writer", "tiny")
def _(c):
    bare(c, """def walk (n : Nat) : Nat :=
  if h : n = 0 then 0 else walk (n - 1)
termination_by n

def next (l : Light) : Light :=
  if walk 3 = 0 then other l else l

theorem changes : Law_changes next := by
  have w : walk 3 = 0 := by decide +kernel
  intro l; cases l <;> simp [next, w, other]

theorem red : Example_red next := by
  unfold Example_red; decide +kernel
""")


# ---- the example proof forms the skill gives, as it writes them


def proved(c, name, prop, proof):
    claim(c, "examples", name, prop, proof.replace("<name>", name))


UNFOLD_KERNEL = "by\n  unfold Example_<name>\n  decide +kernel"
RED_GREEN, RED_NOT_RED = "next Light.Red = Light.Green", "next Light.Red ≠ Light.Red"


@row("control-skill-proof-forms-structural", "tiny")
def _(c):
    proved(c, "kernel_eq", RED_GREEN, UNFOLD_KERNEL)
    proved(c, "kernel_ne", RED_NOT_RED, UNFOLD_KERNEL)
    proved(c, "simp_eq", RED_GREEN, "by\n  unfold Example_<name>\n  simp [next]")
    proved(c, "simp_ne", RED_NOT_RED, "by\n  unfold Example_<name>\n  simp [next]")
    proved(c, "decide_eq", RED_GREEN, "by\n  unfold Example_<name>\n  decide")
    proved(c, "decide_ne", RED_NOT_RED, "by\n  unfold Example_<name>\n  decide")
    proved(c, "rfl_eq", RED_GREEN, "by exact rfl")


@row("control-skill-proof-forms-well-founded", "tiny")
def _(c):
    bare(c, """def spin (n : Nat) (l : Light) : Light :=
  if h : n < 2 then other l else spin (n / 2) l
termination_by n

def next (l : Light) : Light := spin 5 l

theorem changes : Law_changes next := by
  have same : ∀ l, next l = other l := fun l => by simp [next, spin]
  intro l; rw [same]; cases l <;> simp [other]

theorem red : Example_red next := by
  unfold Example_red
  decide +kernel
""")
    proved(c, "kernel_ne", RED_NOT_RED, UNFOLD_KERNEL)
    proved(c, "simp_eq", RED_GREEN, "by\n  unfold Example_<name>\n  simp [next, spin, other]")
    proved(c, "simp_ne", RED_NOT_RED, "by\n  unfold Example_<name>\n  simp [next, spin, other]")


# ---- the wrapper's own steps, with a stand-in `lean` that misbehaves on purpose


def fake_lean(match, action):
    return f'#!/usr/bin/env bash\ncase "$*" in\n  *{match}*) {action} ;;\nesac\nexec "{LEAN}" "$@"\n'


LIMIT = {"JUDGE_TIMEOUT": "30"}
add("timeout-writer-build", "tiny", ["JUDGE_TIMEOUT"], lean=fake_lean('"-o "*Writer.olean', "sleep 45"), env=LIMIT)
add("timeout-judge", "tiny", ["JUDGE_TIMEOUT"], lean=fake_lean('"--run "', "sleep 45"), env=LIMIT)
add("judge-crash", "tiny", ["JUDGE_CRASHED"], lean=fake_lean('"--run "', f'"{LEAN}" "$@" >/dev/null; exit 3'))
add("judge-bad-exit-with-verdict", "tiny", ["JUDGE_CRASHED"],
    lean=fake_lean('"--run "', f'"{LEAN}" "$@"; exit 3'))
add("judge-no-verdict", "tiny", ["JUDGE_NO_VERDICT"],
    lean=fake_lean('"--run "', f'"{LEAN}" "$@" | grep -v SEMANTIC_OK; exit 0'))

@row("dependent-signature", "tiny", ["JUDGE_ERROR"])
def _(c):
    frozen_sub(c, "(l : Light) → Light\n\ndef other", "(l : Light) → (p : l = l) → Light\n\ndef other")
    frozen_sub(c, "next l ≠ l", "next l rfl ≠ l")
    frozen_sub(c, "next Light.Red = Light.Green", "next Light.Red rfl = Light.Green")
    bare(c, "def next (l : Light) (_ : l = l) : Light := other l\n"
            "theorem changes : Law_changes next := fun l => by cases l <;> exact fun h => Light.noConfusion h\n"
            "theorem red : Example_red next := rfl\n")


# ------------------------------------------------------------------ coverage

# a refusal code with no row, and why
NO_ROW = {
    "CORPUS_EVAL_FAILED": "the kernel's own resource limit; inputs that reach it run into JUDGE_TIMEOUT first",
}

# checks the sweep cannot switch off, and why none of them can be shown to matter
NO_SWEEP = {
    "frozen reference index": "readable except under another Lean version",
    "data file is not the expected JSON": "there are then no names to check against",
    "function absent or not a definition": "there is then no function to evaluate",
    "function type": "every theorem names every function, so LAW_TYPE_MISMATCH refuses it too",
    "domain: recursive type": "switched off, the enumeration does not end",
    "domain: not a data type": "there is no value to enumerate",
    "corpus: value does not reduce": "there is no value to write",
    "judge error": "the catch-all for an exception",
    "frozen does not compile": "there is no module to check",
    "committed corpus missing": "switched off, copying it fails",
    "writer module missing": "there is no module to read",
    "writer compile failed without a module": "there is no module to read",
    "corpus unpinned": "switched off, an empty pin never matches (CORPUS_PIN_MISMATCH)",
}


def uncovered(skill):
    """Refusal codes in the judge or wrapper that no row expects."""
    codes = set()
    for name in (J, W):
        text = open(os.path.join(skill, name), encoding="utf-8").read()
        codes |= set(re.findall(r'(?:refuse "?|unsupported_code |throw <\| IO\.userError s!")([A-Z]+_[A-Z_]+)', text))
        codes |= set(re.findall(r"REFUSE ([A-Z]+_[A-Z_]+)", text))
    seen = set().union(*(want for _, _, want, _ in ROWS.values()))
    return sorted(codes - seen - set(NO_ROW))


# ------------------------------------------------------------------ run


def run_row(name, skill):
    base, build, want, opts = ROWS[name]
    case = copy.deepcopy(BASES[base]())
    case.setdefault("mode", "check")
    for key in ("mode",):
        if key in opts:
            case[key] = opts[key]
    original = copy.deepcopy(case)
    build(case)
    if want and not opts.get("lean"):
        assert case != original or "mode" in opts, f"{name}: the row changes nothing"
    with tempfile.TemporaryDirectory() as d:
        at = lambda n: os.path.join(d, n)
        marker, corpus, written = at("marker"), at("corpus.json"), at("written.json")
        # the skill is copied, because a row may rewrite the script it runs
        shutil.copytree(skill, at("skill"))
        frozen = at(case["module"] + ".lean")
        writer = case["writer"].replace("__MARKER__", marker).replace("__CORPUS__", corpus)
        open(frozen, "w", encoding="utf-8").write(case["frozen"])
        open(at("Spec.lean"), "w", encoding="utf-8").write(writer)
        json.dump(case["data"], open(at("data.json"), "w", encoding="utf-8"))
        if case["corpus"] is not None:
            open(corpus, "w", encoding="utf-8").write(case["corpus"])
        script = at("skill/judge.sh")
        if case["mode"] == "write":
            cmd = ["bash", script, "--write", written, frozen, at("Spec.lean"), at("data.json")]
        else:
            cmd = ["bash", script, frozen, at("Spec.lean"), at("data.json"), corpus]
        env = {**os.environ, "LEAN": LEAN, **opts.get("env", {})}
        if "lean" in opts:
            open(at("lean"), "w").write(opts["lean"])
            os.chmod(at("lean"), 0o755)
            env["LEAN"] = at("lean")
        r = subprocess.run(cmd, capture_output=True, text=True, env=env, timeout=900)
        out = r.stdout + r.stderr
        got = set(re.findall(r"^REFUSE (\w+):", out, re.M))
        last = r.stdout.rstrip().split("\n")[-1] if r.stdout.strip() else ""
        passed = "JUDGE_WROTE" if case["mode"] == "write" else "JUDGE_OK"
        accepted = r.returncode == 0 and not got and last == passed
        problems = []
        if want:
            if not (r.returncode != 0 and got == want and last not in ("JUDGE_OK", "JUDGE_WROTE")):
                problems.append(f"want {sorted(want)}")
            if os.path.exists(written):
                problems.append("a refused write left a corpus")
        elif not accepted:
            problems.append("want accepted")
        if accepted and case["mode"] == "write":
            text = open(written, encoding="utf-8").read()
            if case["corpus"] is not None and base == "tiny" and case["data"] == original["data"] and text != case["corpus"]:
                problems.append("written corpus differs")
        if "log" in opts and want and got == want and opts["log"] not in out:
            problems.append(f"log lacks {opts['log']!r}")
        if opts.get("marker") == "absent" and os.path.exists(marker):
            problems.append("writer initializer ran")
        if opts.get("marker") == "present":
            if not os.path.exists(marker):
                problems.append("the attack did not reach its target")
            elif os.path.realpath(open(marker, encoding="utf-8").read()) == os.path.realpath(script):
                problems.append("the writer found the shipped script, not a private copy")
        return {"name": name, "accepted": accepted, "codes": got, "exit": r.returncode, "out": out,
                "problems": problems}


# ------------------------------------------------------------------ the sweep
# (check, file, exact text, replacement, row, codes left once the check is off)

J, W = "Judge.lean", "judge.sh"


def off(check, file, old, new, name, left=()):
    return (check, file, old, new, name, set(left))


def mute(check, code, tail, name, file=J, left=()):
    """Disable one `refuse "CODE" tail` by turning it into nothing."""
    return off(check, file, f'refuse "{code}" {tail}', "pure ()", name, left)


SWEEP = [
    off("data: unknown key", J, 'unless dataKeys.contains k do throw s!"unknown key {k}"', "pure ()", "data-unknown-key"),
    off("data: empty reason", J, 'if reason.trimAscii.isEmpty then throw s!"unreached.{f}.{c}: empty reason"', "pure ()",
        "data-empty-reason"),
    off("data: pin form", J, "unless s.length == 64 &&", "unless true ||", "data-bad-pin"),
    mute("frozen imports", "FROZEN_IMPORTS", 's!"frozen imports {imp.module}"', "frozen-extra-import"),
    mute("frozen type present", "FROZEN_MISSING", 's!"type {t}"', "frozen-missing-type"),
    mute("frozen definition present", "FROZEN_MISSING", 's!"definition {n}"', "frozen-helper-is-a-type"),
    # a backup: the reference index refuses a written axiom too
    off("frozen axiom declaration", J, '| .axiomInfo _ => refuse "FROZEN_AXIOM" s!"{n}"', "| .axiomInfo _ => pure ()",
        "frozen-axiom-companion-name", ["FROZEN_EXTRA_DECL"]),
    mute("frozen written declarations", "FROZEN_EXTRA_DECL", 's!"{w} is written in the frozen module but not named"',
         "frozen-hidden-type-companion-name"),
    # a backup of the reference index, for a constant no source declaration made
    off("frozen declares only the data", J, 'unless isExplained env inModule d n do refuse "FROZEN_EXTRA_DECL" s!"{n}"',
        "pure ()", "frozen-hidden-def", ["FROZEN_EXTRA_DECL"]),
    mute("frozen axioms used", "FROZEN_AXIOM", 's!"{n} uses {a}"', "frozen-sorry-helper"),
    mute("frozen extensions", "FROZEN_ATTRIBUTE", 's!"the module writes {ext}"', "frozen-attr-match_pattern"),
    off("frozen reducibility", J, 'unless generated n || abbrevSig || wfHelper do bad "reducibility" n', "pure ()",
        "frozen-attr-reducible"),
    off("frozen protected", J, 'unless generated n do bad "protected" n', "pure ()", "frozen-attr-protected"),
    off("frozen inline", J, 'do bad "inline" n', "do pure ()", "frozen-attr-inline"),
    mute("frozen instance", "FROZEN_ATTRIBUTE", 's!"instance {g} is not one deriving produces"',
         "frozen-instance-on-helper"),
    off("frozen simp", J, 'unless generated n do bad "simp" n', "pure ()", "frozen-attr-simp"),
    off("frozen elab_as_elim", J, 'unless generated n do bad "elab_as_elim" n', "pure ()", "frozen-attr-elab-as-elim"),
    off("frozen grind", J, 'unless generated n do bad "grind" n', "pure ()", "frozen-attr-grind"),
    mute("frozen top-level references", "FROZEN_TOPLEVEL_REF", 's!"{n} is used outside a declaration"', "frozen-seal"),
    off("claim binders", J, "unless result == .sort .zero &&", "unless true ||", "claim-order-swapped"),
    mute("no laws", "FROZEN_BAD", '"no laws"', "no-laws"),
    mute("law uses a function", "LAW_NO_FUNCTION", 's!"{short} uses no function under test"', "law-no-function"),
    off("claim reduced before shape", J, "let body := betaZeta ((lambdaBody n value).getD value)",
        "let body := (lambdaBody n value).getD value", "law-beta-unused"),
    mute("example shape", "EXAMPLE_SHAPE", 's!"{short} is not = or ≠ between a function application and a value"',
         "example-exists"),
    off("example: other side applies none", J, "(appliesFunction arity l && !r.hasLooseBVars)",
        "(appliesFunction arity l)", "example-both-sides"),
    off("example: a full application", J, "i < arity.size && side.getAppNumArgs ≥ arity[arity.size - 1 - i]!",
        "i < arity.size", "example-function-unapplied"),
    mute("module system", "WRITER_MODULE_SYSTEM", '"writer uses the module system"; return none', "forged-module-system"),
    mute("frozen imported", "FROZEN_NOT_IMPORTED", 's!"writer imports {imports}"\n    return none', "forged-imports-dropped"),
    mute("other imports", "IMPORT_FORBIDDEN", 's!"{m}"', "forged-extra-import"),
    off("implemented_by", J, '(`Lean.Compiler.implementedByAttr, "implemented_by"),', "", "implemented-by"),
    off("extern", J, '(`Lean.externAttr, "extern"),', "", "extern"),
    off("csimp", J, '(`Lean.Compiler.CSimp.ext, "csimp"),', "", "csimp"),
    off("export", J, '(`Lean.exportAttr, "export"),', "", "export"),
    off("initialize", J, '(`Lean.regularInitAttr, "initialize"),', "", "initialize"),
    off("builtin_initialize", J, '(`Lean.regularInitAttr, "initialize"),\n  (`Lean.builtinInitAttr, "builtin_initialize")]',
        '(`Lean.regularInitAttr, "initialize")]', "builtin-initialize"),
    mute("olean name table", "OLEAN_MALFORMED", '"name table does not match the constants"; return none',
         "forged-name-table"),
    off("constant twice", J, 'if new.contains n then refuse "DUPLICATE_DECL" s!"{n} twice in the writer module"; duplicate := true',
        "pure ()", "forged-twice"),
    # a backup: replay refuses a redeclaration too, even a byte-equal one
    off("constant of frozen or Init", J, "if base.find? n |>.isSome then", "if false then", "forged-identical-copy",
        ["KERNEL_REPLAY"]),
    off("reserved Law_", J, '["Law_", ', "[", "reserved-law"),
    off("reserved Example_", J, '"Example_", "Sig_"', '"Sig_"', "reserved-example"),
    off("reserved Sig_", J, '"Sig_", "Domain_"', '"Domain_"', "reserved-sig"),
    off("reserved Domain_", J, '"Domain_", "Unreached_"', '"Unreached_"', "reserved-domain"),
    off("reserved Unreached_", J, ', "Unreached_"]', "]", "reserved-unreached"),
    off("reserved in every part", J, "(userName n).components.any fun", "[(userName n).components.getLast!].any fun",
        "reserved-middle-part"),
    off("equation names: only what Lean reserves", J, "isReservedName named n || under n.getPrefix",
        'isReservedName named n || (lastStr n).startsWith "eq_" || under n.getPrefix', "writer-eq-1-underscore"),
    off("a splitter's helpers are the ones it uses", J, "&& reaches writer.get? writer.contains p n", "",
        "reserved-under-splitter"),
    off("the reserved part is the parent's", J,
        "&& ((components p n).map fun rest => !(rest.any fun s => reservedPrefixes.any fun pre => s.startsWith pre)).getD false",
        "", "forged-reserved-parent-own-child"),
    off("kernel replay", J, "base.toKernelEnv.replay new",
        "pure (new.fold (init := base.toKernelEnv) fun e _ ci => match ci with "
        "| .thmInfo v => (e.addDeclWithoutChecking (.thmDecl v)).toOption.getD e "
        "| .defnInfo v => (e.addDeclWithoutChecking (.defnDecl v)).toOption.getD e "
        "| _ => e)", "skip-kernel-option"),
    mute("theorem present", "THEOREM_MISSING", 's!"{thm} : {claim}"', "theorem-missing"),
    mute("theorem is a theorem", "NOT_A_THEOREM", 's!"{thm}"', "def-instead-of-theorem"),
    mute("theorem states the claim", "LAW_TYPE_MISMATCH", 's!"{thm} : {ci.type}"', "theorem-about-true"),
    mute("theorem axioms", "AXIOM", 's!"{thm} uses {a}"', "sorry"),
    off("domain: record", J, 'then unsupported s!"record {n}"', "then pure ()", "record-in-domain"),
    off("domain: empty type", J, 'if i.ctors.isEmpty then unsupported s!"empty type {n}"', "pure ()", "empty-domain"),
    mute("domain cap", "DOMAIN_TOO_LARGE", 's!"{total} cases exceed cap {data.cap}"; return none', "domain-too-large"),
    mute("expect_map unknown", "EXPECT_MAP_UNKNOWN", "k", "expect-map-unknown"),
    mute("expect_map total", "EXPECT_MAP_PARTIAL", "r", "expect-map-partial"),
    mute("expect_map one-to-one", "EXPECT_MAP_NOT_INJECTIVE", '"two constructors map to one string"',
         "expect-map-collapses"),
    off("unreached function", J, '| none => refuse "UNREACHED_UNKNOWN" f', "| none => pure ()", "unreached-unknown-function"),
    mute("unreached constructor", "UNREACHED_UNKNOWN", 's!"{f}.{t}"', "unreached-unknown-constructor"),
    mute("unreached appears", "UNREACHED_APPEARS", 's!"{f} returns {t}"', "unreached-appears"),
    mute("output reached", "OUTPUT_UNREACHED", 's!"{f} never returns {t}"', "bool-constant"),
    off("value is a constructor", J, "unless i.ctors.contains c do stuck w", "pure ()", "opaque-output"),
    off("frozen file name", W, '|| refuse FROZEN_BAD "the frozen file must be named <stem>_frozen.lean"', "|| true",
        "frozen-wrong-name"),
    off("inputs unchanged", W, '|| refuse SOURCE_TAMPERED "an input changed while the writer module was built"', "|| true",
        "rewrite-corpus-during-build"),
    # with the hash off, the spliced line still never runs: bash parsed `main` first
    off("script parsed before it runs", W, '|| refuse SOURCE_TAMPERED "an input changed while the writer module was built"',
        "|| true", "judge-sh-rewrite"),
    off("writer exit status", W, 'if [ "$rc" -ne 0 ]; then\n    { grep', 'if false; then\n    { grep', "forged-then-exit-1"),
    off("olean is a regular file", W, ' || [ -L "$B/out/Writer.olean" ]', "", "olean-symlink"),
    off("no extra output", W, '[ -z "$extra" ] || refuse', '[ -z "" ] || refuse', "extra-output"),
    off("time limit: writer", W, 'LEAN_PATH="$B/dep" limited "$lean"', 'LEAN_PATH="$B/dep" "$lean"', "timeout-writer-build"),
    off("time limit: judge", W, '(cd "$R" && limited "$lean"', '(cd "$R" && "$lean"', "timeout-judge"),
    off("judge exit status", W, 'if [ "$rc" -ne 0 ]; then\n    [ "$rc" -ne 142 ]', 'if false; then\n    [ "$rc" -ne 142 ]',
        "judge-bad-exit-with-verdict"),
    off("judge says it finished", W, '|| refuse JUDGE_NO_VERDICT "exit 0 without SEMANTIC_OK"', "|| true", "judge-no-verdict"),
    off("pin matches", W, '|| refuse CORPUS_PIN_MISMATCH "computed $computed, pinned $pin"', "|| true", "corpus-wrong-pin"),
    off("committed corpus matches", W, '|| refuse CORPUS_DRIFT "$corpus differs from the computed corpus"', "|| true",
        "corpus-one-byte"),
]


def sweep_one(entry, skill):
    check, file, old, new, name, left = entry
    with tempfile.TemporaryDirectory() as d:
        mutant = os.path.join(d, "skill")
        shutil.copytree(skill, mutant)
        path = os.path.join(mutant, file)
        text = open(path, encoding="utf-8").read()
        count = text.count(old)
        if count != 1:
            return check, name, False, f"pattern matches {count} times"
        open(path, "w", encoding="utf-8").write(text.replace(old, new))
        result = run_row(name, mutant)
        ok = (result["codes"] == left and result["exit"] != 0) if left else result["accepted"]
        return check, name, ok, "" if ok else result["out"][-1500:]


def main():
    args = sys.argv[1:]
    option = lambda flag, default=None: args[args.index(flag) + 1] if flag in args else default
    if not LEAN:
        print("rows.py: no `lean` on PATH", file=sys.stderr)
        return 2
    skill = os.path.abspath(option("--skill", os.path.join(REPO, ".agents", "skills", "goal-pack")))
    jobs = int(option("--jobs", min(8, os.cpu_count() or 2)))
    only = option("--only")
    only = only.split(",") if only else None
    with tempfile.TemporaryDirectory() as d:
        # a private copy holding just the two files the wrapper needs
        for name in ("judge.sh", "Judge.lean"):
            shutil.copy(os.path.join(skill, name), os.path.join(d, name))
        bad = 0
        with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
            if "--sweep" in args:
                picked = [e for e in SWEEP if not only or e[4] in only]
                for check, name, ok, detail in pool.map(lambda e: sweep_one(e, d), picked):
                    bad += not ok
                    print(f"{'ok' if ok else 'FAIL'} disabled [{check}] -> {name} {'passes it' if ok else ''}")
                    if detail:
                        print("\n".join("    | " + l[:300] for l in detail.splitlines()))
                print(f"judge sweep: {len(picked)} checks, {bad} unexpected")
            else:
                picked = [n for n in ROWS if not only or n in only]
                for result in pool.map(lambda n: run_row(n, d), picked):
                    ok = not result["problems"]
                    bad += not ok
                    codes = ",".join(sorted(result["codes"])) or "accepted"
                    print(f"{'ok' if ok else 'FAIL'} {result['name']}: {codes}")
                    if not ok:
                        print("    " + "; ".join(result["problems"]) + f" (exit {result['exit']})")
                        print("\n".join("    | " + l[:300] for l in result["out"].splitlines()[-14:]))
                if not only:
                    for code in uncovered(d):
                        bad += 1
                        print(f"FAIL no row expects {code}")
                print(f"judge rows: {len(picked)} rows, {bad} unexpected")
        return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
