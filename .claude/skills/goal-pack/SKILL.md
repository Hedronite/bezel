---
name: goal-pack
description: >
  Materialize a multi-role goal pack (hub, REVIEW, SPEC, CHECKLIST, RUBRIC,
  GOAL, schemas, briefs) from one compact Nickel intent file. Contracts in
  law.ncl hold the fence cap, standing rows, forbidden phrases, ownership,
  and step IDs before a single byte is written. Use when a PM needs the same
  pack skeleton every time and the law should judge it, not the author.
---
# goal-pack — Nickel-authored goal packs

A goal pack is one Nickel document: `law.ncl & org overlay & pack intent`,
exported as a record of files. The skill ships the law; you write the intent.

```
<skill>/law.ncl          contracts + renderer (edit only to change the law)
<skill>/materialize.nu   runs nickel export, checks paths, writes files
<skill>/judge.sh         checks a writer's Lean module against a lean_spec
<skill>/Judge.lean       the judge program judge.sh runs
<pack>/intent.ncl        plain data: product, slug, roles, steps, prose
<pack>/org-overlay.ncl   optional: org-level rules (build, merge, forbidden)
<pack>/pack.ncl          ((import "<skill>/law.ncl") & (import "./org-overlay.ncl") & (import "./intent.ncl")).out
```

`materialize.nu` renders nothing. Nickel renders every file; the script only
validates (identity, seat roles, path safety) and writes bytes atomically.

## Commands

```bash
nu materialize.nu pack.ncl --vault <dir> [--facts facts.json] [--force] [--dry-run] [--nickel <path>]
```

- `--vault` is required unless `--dry-run`.
- Nickel resolves in this order: `--nickel`, `$NICKEL_BIN`, `nickel` on `PATH`.
  No store path is hardcoded; pin the binary with `$NICKEL_BIN` in CI.
- `--facts facts.json` verifies every declared role against `seats[].role`
  and refuses with `G_OWNER_UNKNOWN` before any write.
- `--force` rewrites pack files but never touches `create_only` files
  (`STATUS.md`), and it replaces `schema/<slug>/` only after asserting the
  target is exactly `<vault>/foundry/<product>/schema/<slug>`.
- `--force` refuses with `PACK_LOCKED` when the existing hub (flat
  `<slug>.md` or upper-case `<SLUG>.md`) has any status other than
  `awaiting-approval`, including a missing or unparseable status. Nothing is
  written and `schema/<slug>/` is untouched.
- `--force` refuses with `PATH_UNSAFE` when the input `pack.ncl` resolves
  inside `<vault>/foundry/<product>/schema/<slug>`, or when that directory
  holds anything beyond the four generated schema files; keep intent files at
  `foundry/<product>/intent/<slug>.ncl`, never under `schema/<slug>/`.
- `--facts facts.json` verifies roles and renders live seats. The GOAL fence
  `SEATS` line and `schema/<slug>/goal.instance.json` `squad` carry real
  `pane_id`/`tab_id`, harness, model, writes, and `idle_is_fail`; `recon`
  comes from `occupancy`. Without facts, the fallback is bare roles and
  `recon: "unverified"`. Intent may set `layout = 'nested` (default `'flat`)
  to place REVIEW/SPEC/CHECKLIST/RUBRIC/GOAL under `reviews/`, `specs/`,
  `checklists/`, `rubrics/`, and `goals/`; the hub, schema, briefs, and
  wikilinks follow the same nested paths.

Each run prints one JSON line and nothing else:

```
{ ok, command, exit, data, error }
```

`ok` says the command executed. `exit` is the verdict: `0` success, `2`
refused (contract, identity, seat, collision, unsafe path), `127` could not
invoke `nickel`. Refusals still exit the process `0` so callers read the
envelope, never `$?`.

If `nickel` cannot be invoked at all (bad `--nickel`, unset `$NICKEL_BIN`,
and no `nickel` on `PATH`), the run prints
`{ ok: false, command: "materialize", exit: 127, data: null, error: "..." }`,
writes nothing, and still exits the process `0` with empty stderr.

## Intent

```nickel
{
  product = "demo",
  slug = "m1",
  title = "export pipeline",
  date = "2026-11-22",
  roles = ["pm", "backend", "qa"],
  review_body = "## Findings\n\n- F1: ...",
  spec_body = "## Target\n\n...",
  pack_forbidden = ["placeholder text in shipped copy"],
  steps = [
    { id = "G0", title = "endpoint", role = "backend", paths = ["src/api", "tests/api"],
      pass = "api tests green", fail = "any api test red or skipped" },
    { id = "G1", title = "e2e matrix", role = "qa", paths = ["tests/e2e"],
      pass = "matrix green and evidence filed", fail = "any case red or skipped",
      depends_on = ["G0"] },
  ],
}
```

`paths` are relative to the product repo and become the owner map; two writers
may not claim the same path or a path prefix of another's. `roles` must
include every step role and every role must be a lower-case identifier
(`[a-z0-9][a-z0-9-]{0,63}`).

## Optional `bridle` and `bridle_lock/v1`

When `bridle` is null or omitted, every rendered file — including `goal.schema.json`
and `goal.instance.json` — stays byte-identical to a pack without bridle. Set
`bridle` only when you want a compiled `bridle_lock/v1` block on
`goal.instance.json` and an optional `"bridle": { "type": "object" }` property on
`goal.schema.json`.

```nickel
  bridle = {
    seat = "writer",               # required; must be in roles
    mode = "shadow",               # P4: only "shadow" is allowed
    # harness, writable_paths, reversibility, step_gates, judge_profile, plugin_budgets
  },
  pack_secret_paths = ["secrets/*.token"],
  pack_forbidden_typed = ["merge_red_ci"],
```

`writable_paths` defaults to the union of `steps[].paths` owned by `seat`. When
set explicitly, every path must be relative ASCII, non-empty, free of `..`, and
covered by that seat's step paths. `reversibility` may not weaken
`require_git_worktree` or `exclude_git_dir` from their floor defaults.

Monotone floor lists mirror `forbidden`:

| Field | Owner | Law behavior |
|---|---|---|
| `secret_paths` | law floor | guarded by `list_floor` against `LAW_SECRET_PATHS` |
| `org_secret_paths` | org overlay | plain array; concatenated |
| `pack_secret_paths` | pack intent | plain array; concatenated |
| `forbidden_typed` | law floor | guarded by `list_floor` against `LAW_FORBIDDEN_TYPED` |
| `org_forbidden_typed` | org overlay | plain array; concatenated |
| `pack_forbidden_typed` | pack intent | plain array; concatenated |

`secret_paths_all` and `forbidden_typed_all` are the deduplicated concatenations.
Dropping a floor entry — even with `| force` — is `LAYER_WEAKENED`. Every
`forbidden_typed_all` id must be in the closed allowlist or the pack is
`BRIDLE_INVALID`.

The compiled JSON uses `schema_version = "bridle_lock/v1"`, carries
`writable_paths`, `secret_paths`, `forbidden_typed`, the fixed `effect_table`,
`reversibility`, `step_gates`, `judge_profile`, and `plugin_budgets`. Unknown
`bridle` keys, bad types, control characters, or non-ASCII in bridle or list
strings raise `BRIDLE_INVALID`.

## Optional `lean_spec`

When `lean_spec` is null or omitted, the renderer is unchanged from packs
without Lean. A spec has two parts and neither replaces the other: a sentence
(`says`) carries meaning for a reader, and the Lean text beside it is what is
checked. A sentence claims no more than its Lean text. A claim you want but
cannot formalize goes under `prose_only` with a reason.

```nickel
  lean_spec = {
    repo_path = "spec/demo.lean",
    namespace = "Demo",
    types = { Tag = ["A", "D"], Row = ["Pass", "Fail", "Skip"] },
    records = {},
    fns = [
      { name = "score", args = [{ name = "xs", type = "List(Tag)" }], returns = "Row" },
    ],
    helpers = [
      { name = "has_d",
        lean = "def has_d (xs : List Tag) : Bool := xs.any (· == Tag.D)" },
    ],
    laws = [
      { id = "L1", name = "d_fails", says = "A list holding D scores Fail.",
        lean = "∀ (xs : List Tag), has_d xs = true → score xs = Row.Fail" },
    ],
    examples = [
      { id = "X1", name = "empty_passes", says = "The empty list scores Pass.",
        lean = "score [] = Row.Pass" },
    ],
    prose_only = [
      { id = "N1", says = "A failure is reported to a person.", why = "About the caller." },
    ],
    corpus = {
      list_max = 4,
      cap = 100000,
      out = "conformance/demo.json",
      expect_map = { Pass = "pass", Fail = "fail", Skip = "skip" },
      unreached = { score = { Skip = "No path produces Skip." } },
    },
    ties = [
      { impl = "demo-kit", repo = "org/demo", fns = ["score"], test = "tests/demo.rs" },
    ],
  },
```

Records are closed: an unknown field is `TYPE_SHAPE`.

| Field | Rule |
|---|---|
| `types` | enum: constructor list. Payload type: record of constructor to field types. Payload constructors and fields are ordered by name |
| `helpers` | `name` and `lean` only: every name a law or example uses that is not a function, type or Lean `Init` name. `lean` is exactly one `def` of that name, and is the only source of its signature |
| `laws` | `id`, `name`, `says`, `lean`. `lean` is one proposition that begins with `∀` (or `forall`, which Nickel allows inside strings) and mentions at least one function under test |
| `examples` | required. `id`, `name`, `says`, `lean`, a closed proposition that does not begin with a quantifier. Every function appears in at least one |
| `prose_only` | optional. `id`, `says`, `why` |
| sentences | at least two words with letters: every `says`, every `prose_only` `why` and every `unreached` reason |
| `corpus.nat_max` | required, and at least 1, when a function argument reaches `Nat` |
| `corpus.list_max` | required. `0` when no argument reaches a `List`, at least 1 when one does |
| `corpus.expect_map` | optional. Result constructor to corpus string: every result constructor, each to a different string |
| `corpus.unreached` | optional. Per function, each constructor (or `"true"` / `"false"`) that never appears, with a reason |
| `corpus.sha256` | optional pin of the reviewed corpus. Without it the judge refuses, except when writing a first corpus for review |

Lean text (laws, examples, helpers) is an allowlist: printable ASCII except
the double quote, newline, and these symbols:

```text
∀ ∃ → ← ↔ ↦ λ ∧ ∨ ¬ ≠ ≤ ≥ ∈ ∉ ⊆ ⟨ ⟩ · × ∘
```

Everything else is refused, including tabs, carriage returns, other Unicode
letters and subscript digits. Add a symbol to the law when one is needed. Lean
text may also not hold block comments, code fences, `#` commands, `where`,
`sorry`, `Float` or a decimal or exponent literal such as `0.5` or `1e5`.

Sentences and other one-line texts may not hold line breaks, code fences,
Unicode format characters, other invisible (default-ignorable) code points, or
the comment markers `<!--` and `%%`. Paths hold only ASCII letters, digits and
`_ . / # @ + = , : ~ -`. The checks that a law mentions a function and that an
example is closed are early refusals from the text; the judge decides both from
the compiled module. The name check on laws and examples is an early gate, not
Lean's scoping: it knows a short list of `Init` names (write others qualified,
such as `Nat.sqrt`), and the frozen module compiling is the exact check.

Function, helper, type, law and example names are unique. `Law_`, `Example_`,
`Sig_`, `Domain_` and `Unreached_` are reserved prefixes. Every lean path must
appear in some step's `paths`.

With `lean_spec` the law appends rubric rows L1 to L4, a `## Lean spec` section
on the SPEC (each sentence with its Lean text under it, then a
`Not machine-checked` list), a `LEAN:` line on the GOAL fence, and two files
under `foundry/<product>/lean/<slug>/`. For `repo_path` `spec/demo.lean`:

| Rendered file | Copied to | Content |
|---|---|---|
| `demo_frozen.lean` | `spec/demo_frozen.lean` | types, `Sig_<fn>`, helpers, `Law_<name>` and `Example_<name>`, each taking all functions in declared order |
| `demo.judge.json` | `spec/demo.judge.json` | spec name, bounds, cap, `expect_map`, `unreached`, `corpus_sha256` when pinned, and the names of the namespace, types, records, helpers, functions, laws and examples |

The writer never edits either. The writer's `spec/demo.lean` imports only the
frozen module, defines the functions in the namespace, and proves
`theorem <name> : Law_<name> <fns>` (or `Example_<name>`). QA compares both
rendered files with the pack render, and records agree or disagree for every
sentence and Lean pair.

Row L4, also on the `LEAN:` line, reads: the committed frozen module is
byte-identical to its render; the committed data file is byte-identical to its
render, except that where the render has no `corpus_sha256` the committed file
may add that one entry, equal to the hash approved in the recorded first-corpus
review. A pin that differs from a rendered pin, any other difference, or no
recorded approval fails. The judge trusts both files: a writer who edits them
together with the corpus passes it.

### Writer rules

The corpus is computed by the Lean kernel, which reduces ordinary definitions,
including well-founded recursion. In the writer's module:

- no `partial_fixpoint`, `while`, `noncomputable` or `String.contains`: the
  kernel cannot reduce them;
- no step-by-step recursion over large numbers.

`Example_<name>` is a `def`, so `decide` does not see through its name. Unfold
it first. This form proves `=` and `≠` examples, over well-founded functions
too:

```lean
theorem <name> : Example_<name> <fns> := by
  unfold Example_<name>
  decide +kernel
```

`simp [<fn>]` in place of `decide +kernel` works as well. Over structurally
recursive functions, plain `decide` after the `unfold` also works, and
`by exact rfl` alone proves an `=` example. Neither of those two works over a
well-founded function, and `exact rfl` does not prove `≠`.

No writer module may declare a name with a part that starts with a reserved
prefix, import anything but the frozen module (and the implicit `Init`), or use
`implemented_by`, `extern`, `csimp`, `export` or `initialize`. The equation
lemmas and splitters Lean reserves for a frozen definition, and writes into the
writer module when a proof unfolds or splits it, are allowed.

## The judge

```bash
bash judge.sh <stem>_frozen.lean <stem>.lean <stem>.judge.json <corpus.json>
bash judge.sh --write <out.json> <stem>_frozen.lean <stem>.lean <stem>.judge.json
```

It needs `lean` (the pinned toolchain) and `perl` on `PATH`. A pass is exit 0
and a last line of `JUDGE_OK` (`JUDGE_WROTE` with `--write`). Refusals are
`REFUSE CODE: detail` lines and exit 1; a usage error is exit 2. Lean errors
from the writer build name `Writer.lean`: it is a copy of the writer's file, so
lines and columns match.

What it does:

1. Copies itself to a private directory, snapshots every input, builds the
   frozen module, then builds the writer module. Writer code runs only here.
2. Rebuilds the frozen module from the snapshot and reads the writer's `.olean`
   as data. The writer module is never imported.
3. Checks the compiled frozen module: it declares only what `judge.json` names
   and what Lean generates for those, with no axiom, instance or attribute of
   its own, and no command that refers to a name outside a declaration (`seal`,
   `attribute`, `export`). Every law uses a function under test, and every
   example is `=` or `≠` between an application of one and a term that applies
   none.
4. Replays the writer's constants through the kernel on top of the frozen
   module, then decides everything from that checked environment: each function
   has its signature, each law and example has a theorem of exactly that name
   and statement, and no theorem rests on an axiom beyond `propext`,
   `Classical.choice` and `Quot.sound`.
5. Computes the corpus by kernel reduction over the bounded domain, checks
   output coverage, and compares the result with the pin and the committed file.

`corpus.sha256` is the pack's. Without it the judge refuses `CORPUS_UNPINNED`.
A new Lean version changes the corpus bytes and needs a new pin.

A first corpus exists only once writers have produced code, when the pack can no
longer be rendered again without losing its ticks. A locked pack is not
reopened for a pin. To pin a first corpus:

1. Generate it with `--write`.
2. Have QA review it, and record the review as a note in the pack's evidence
   folder, `foundry/<product>/evidence/<slug>/`. A first-corpus review states how many cases the sentences, laws and examples leave open.
3. A pin freezes only stated behaviour: no hash is approved while a case is open.
4. Record the approved sha256 (the judge prints it) in that note.
5. Add it as `corpus_sha256` to the committed `<stem>.judge.json`, changing
   nothing else in that file, and commit it with the corpus. Row L4 allows this
   one entry, against that note.

A pack rendered with `corpus.sha256` in its intent already carries the pin; the
committed data file then matches the render byte for byte.

`JUDGE_TIMEOUT` (seconds, default 600) bounds the writer build and the judge step.

| Codes | Meaning |
|---|---|
| `FROZEN_BAD` `FROZEN_IMPORTS` `FROZEN_MISSING` `FROZEN_EXTRA_DECL` `FROZEN_AXIOM` `FROZEN_ATTRIBUTE` `FROZEN_TOPLEVEL_REF` | the frozen module is not what the data file describes |
| `LAW_NO_FUNCTION` `EXAMPLE_SHAPE` | a law or example says nothing about the functions |
| `JUDGE_DATA` | `judge.json` has an unknown key, a blank reason or a malformed pin |
| `SOURCE_TAMPERED` `WRITER_COMPILE_FAILED` `WRITER_NO_OLEAN` `EXTRA_OUTPUT` | the writer build changed an input, failed, or left something else |
| `WRITER_MODULE_SYSTEM` `FROZEN_NOT_IMPORTED` `IMPORT_FORBIDDEN` `ATTR_FORBIDDEN` `OLEAN_MALFORMED` `DUPLICATE_DECL` `RESERVED_NAME` `KERNEL_REPLAY` | the writer module is not acceptable, or the kernel rejects it |
| `FN_MISSING` `FN_NOT_DEFINITION` `FN_TYPE_MISMATCH` `THEOREM_MISSING` `NOT_A_THEOREM` `LAW_TYPE_MISMATCH` `AXIOM` | a function or proof is missing, different, or rests on an axiom |
| `DOMAIN_UNSUPPORTED` `DOMAIN_TOO_LARGE` | records, recursive and empty types are not enumerated; the domain exceeds `cap` |
| `CORPUS_STUCK` `CORPUS_EVAL_FAILED` | the kernel cannot reduce a result |
| `OUTPUT_UNREACHED` `UNREACHED_APPEARS` `UNREACHED_UNKNOWN` `EXPECT_MAP_UNKNOWN` `EXPECT_MAP_PARTIAL` `EXPECT_MAP_NOT_INJECTIVE` | coverage or the result mapping is wrong |
| `CORPUS_UNPINNED` `CORPUS_PIN_MISMATCH` `CORPUS_MISSING` `CORPUS_DRIFT` | the corpus is not the pinned, committed one |
| `JUDGE_TIMEOUT` `JUDGE_CRASHED` `JUDGE_NO_VERDICT` `JUDGE_ERROR` | the judge did not reach a verdict |

Limits, accepted by design:

- The frozen module is trusted as rendered; compare it with the pack render.
- The checks on the compiled frozen module cannot see what leaves no trace in
  it: a `@[local instance]` on a named helper, or `open ... in` inside a claim,
  can change what later text means. The law refuses both, so neither comes from
  a pack.
- Writer code runs while its module is compiled, with no sandbox. Read a writer
  spec for elaboration-time commands before building it on a host that matters.
  Such code can rewrite the skill's own `judge.sh` and `Judge.lean`: that run is
  refused (`SOURCE_TAMPERED`), but the next run from the same copy would use the
  rewritten files. On a host you rely on, run the judge from a fresh copy of the
  skill directory taken from the repository that ships it, never from an
  installed tree.
- On a new spec, a function that matches only the example inputs can pass; the
  reviewed corpus pin is the control.
- Coverage says nothing about `Nat` or `List` results.
- A hand-forged `.olean` can drop an attribute entry; the corpus comes from
  kernel terms, so attribute refusal is hygiene.

Fixture packs under `tests/goal-pack/` exercise the contracts in CI, and
`tests/goal-pack/judge/rows.py` holds the judge's attack rows and the sweep that
disables each check in turn.

## Overlay model (Tier 2)

An org overlay is plain data plus, where it sets a rule, a floor contract:

```nickel
let law = import "<skill>/law.ncl" in
let rules = ["no force-push", "no private names in commit text"] in
{
  org_forbidden | law.list_floor rules = rules,
  build_rule = "build on the host the build board names; never on the cockpit host",
  merge_rule = "writers never merge; merge after green CI and a clear at the head",
}
```

Additive lists are layered, never shared:

| Field | Owner | Law behavior |
|---|---|---|
| `forbidden` | law floor | guarded by `list_floor` against the law's own rules |
| `org_forbidden` | org overlay | overlay binds `list_floor`; law concatenates |
| `pack_forbidden` | pack intent | intent adds rules for this pack |

`forbidden_all = forbidden @ org_forbidden @ pack_forbidden` feeds the GOAL
fence and `goal.instance.json`. A downstream layer may add items and may never
silently drop an upper layer's items: field contracts survive every merge,
including `| priority 10` and `| force`. Dropping one is `LAYER_WEAKENED`.

The protection is opt-in per field: an overlay list set **without**
`law.list_floor` is unprotected, and a later layer can replace it. Bind the
floor to every additive list an upper layer owns.

The same monotone rule holds for the other knobs: `fence_max` may tighten
(`FENCE_CAP_WEAKENED` above 3,800), `standing` rows S1–S4 may not disappear
(`STANDING_WEAKENED`), and `forbidden_phrases` may only grow
(`PHRASES_WEAKENED`).

## Contracts and codes

| Code | Raised when |
|---|---|
| `FENCE_OVER_CAP` | rendered GOAL fence exceeds `fence_max` (default 3,800) |
| `FENCE_NON_ASCII` | fence holds a non-ASCII character |
| `FENCE_CONTROL` | fence holds an ASCII control character other than newline |
| `FENCE_FORBIDDEN` | fence repeats a forbidden phrase (`do not run /goal`, `says GO`) |
| `FENCE_CAP_WEAKENED` | an overlay raises `fence_max` above the law cap |
| `STANDING_WEAKENED` | standing rows S1–S4 were dropped |
| `PHRASES_WEAKENED` | `forbidden_phrases` dropped a law phrase |
| `LAYER_WEAKENED` | an additive list dropped an upper layer's entry |
| `BRIDLE_INVALID` | `bridle`, `secret_paths`, or `forbidden_typed` broke the closed contract |
| `OWNER_OVERLAP` | two writers claim the same path or a path prefix |
| `OWNER_ROLE_UNDECLARED` | a step role is absent from `roles` |
| `STEP_ID_DUP` | two steps share an id |
| `STEP_ID_INVALID` | a step id does not match `^G[0-9]+[a-z]?$` |
| `IDENT_INVALID` | product, slug, or role is not a lower-case identifier |
| `G_OWNER_UNKNOWN` | a role is not present in `--facts` seats |
| `STAGE_COLLISION` | a target file exists and is not `create_only` |
| `PATH_UNSAFE` | a `files[]` path leaves the product, has an empty segment or `..`, the destructive `schema/<slug>/` target did not assert, or the input pack resolves inside `schema/<slug>/` |
| `PACK_LOCKED` | `--force` targets a hub whose status is not `awaiting-approval` |
| `NICKEL_ERROR` | Nickel rejected the pack and no coded diagnostic line exists |
| `LAW_UNQUANTIFIED` | a `lean_spec` law does not begin with a universal quantifier |
| `LAW_ID_DUP` | two laws, examples or prose items share an id, or two laws or two examples share a name |
| `SAYS_MISSING` | a `says`, a `prose_only` `why` or an `unreached` reason has fewer than two words with letters |
| `LAW_NO_FUNCTION` | a law mentions no function under test; a comment, a bound variable or a field label of that name does not count |
| `EXAMPLE_SHAPE` | an example begins with a quantifier |
| `HELPER_UNFROZEN` | a helper has no `lean` or is not exactly one `def` of its name, or a law or example uses a name that nothing frozen declares |
| `EXAMPLE_MISSING` | a function appears in no example |
| `EXPECT_MAP_PARTIAL` | `expect_map` leaves a result constructor out |
| `EXPECT_MAP_NOT_INJECTIVE` | `expect_map` sends two constructors to one string |
| `EXPECT_MAP_UNKNOWN` | `expect_map` names something that is not a result constructor |
| `UNREACHED_UNKNOWN` | `unreached` names no function, or an output that function cannot return |
| `NAME_COLLISION` | a function, helper, type, law, example, argument or constructor name is declared twice |
| `NAME_RESERVED` | a name is a Lean keyword, a built-in type, or has a reserved prefix |
| `TYPE_UNKNOWN` | a `lean_spec` function, helper or field names an unknown type |
| `SPEC_FLOAT` | a `lean_spec` type or any Lean text uses float, including a decimal or exponent literal |
| `DOMAIN_TOO_LARGE` | the `lean_spec` corpus size Nickel computes exceeds `cap` |
| `TIE_MISSING` | `lean_spec.ties` is empty, or a tie names no function |
| `SPEC_UNOWNED` | no step `paths` entry covers `repo_path`, `corpus.out`, or a tie's `test` file path (a `#test` suffix is stripped for ownership) |
| `TYPE_SHAPE` | `lean_spec` is not the closed record above: a missing, unknown, removed, empty or wrongly typed field, or lean text that is not allowed |
| `TYPE_RECURSIVE` | a user type depends on itself or a mutual cycle |

Coded violations arrive as `CODE: detail` lines. A whole-pack contract reports
every violation at once (`PACK_INVALID: N violation(s)` with one entry per
violation in `notes[]`). An uncoded Nickel error keeps every message line and
note in `NICKEL_ERROR.detail`.

## Traps

- `doc` is a reserved word. Do not name a field or function `doc`.
- Record literals are recursive: `{ x = x }` and `fun x => { x = x }` refer to
  themselves and loop forever. Bind with `let` or rename the parameter.
- Arrays do not merge. Two layers setting the same array field at the same
  priority fail with `cannot merge unequal arrays`; raise the priority to pick
  a whole value, and use per-layer list fields when the values should add up.
- A field contract judges the final merged value, not the layer that wrote it.
  That is why upper-layer floors survive `| priority 10` and `| force`.

## Safety

- Written paths must stay under `foundry/<product>/`, with no empty segment,
  no `..`, no trailing slash.
- `schema/<slug>/` is replaced only after the exact target is asserted.
- A locked hub is never overwritten: `--force` checks the existing hub status
  before touching any bytes.
- Intent files live at `foundry/<product>/intent/<slug>.ncl`; an input pack
  under `schema/<slug>/` is refused with `PATH_UNSAFE`.
- Staging happens in a sibling temp directory outside the vault root. Existing
  pack files and `schema/<slug>/` move into a backup there before swapping, and
  any mid-move failure restores them byte-for-byte; success or failure removes
  the staging directory.
- Identity is checked twice: contracts in `law.ncl`, and an independent check
  in `materialize.nu` (`IDENT_INVALID`) that does not trust the law.
