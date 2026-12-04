#!/usr/bin/env nu
# Compare committed statements.lean against product spec (lean-sync / R4 / R5).

const CMD = "lean-sync"

const BANNED = [
  "variable" "include" "omit" "notation" "macro" "macro_rules" "syntax"
  "sorry" "admit" "axiom" "native_decide" "attribute" "set_option" "mutual"
  "abbrev" "opaque" "section" "elab" "infix" "infixl" "infixr" "prefix" "postfix"
  "example" "export" "instance"
  "run_cmd" "run_elab" "run_meta" "initialize" "builtin_initialize"
]

const DECL_MODS = [
  "private" "protected" "partial" "unsafe" "noncomputable" "nonrec"
]

const DECL_KW = ["def" "theorem" "inductive" "structure"]

const TOP_AFTER_HELPER = [
  "theorem" "def" "inductive" "structure" "namespace" "end" "private" "import" "open"
]

const OPEN_STOP = ["in" "hiding" "all" "renaming" "privacy"]

const TOP_CMD = [
  "def" "theorem" "inductive" "structure"
  "namespace" "end" "import" "open" "private" "protected" "partial" "unsafe"
  "noncomputable" "nonrec" "section"
]

def emit [ok: bool, exit_code: int, data: any, error: any] {
  print ({
    ok: $ok
    command: $CMD
    exit: $exit_code
    data: $data
    error: $error
  } | to json --raw)
}

def refuse [msgs: list<string>] {
  let t = ($msgs | where {|m| ($m | str trim) != "" })
  emit false 2 null (if ($t | is-empty) { "refused" } else { $t | str join "\n" })
  exit 2
}

def succeed [] {
  emit true 0 { refusals: [] } null
  exit 0
}

def chars-len [cs: list] { ($cs | length) }

def chars-at [cs: list, i: int] { ($cs | get $i) }

def chars-rest [cs: list, i: int] { ($cs | skip $i | str join "") }

def chars-slice [cs: list, start: int, len: int] {
  ($cs | skip $start | take $len | str join "")
}

def token-end [t: record] {
  if ($t | get end? | default null) != null {
    $t.end
  } else {
    $t.start + (($t.text | split chars) | length)
  }
}

def lex-tokens [text: string] {
  let cs = ($text | split chars)
  let n = (chars-len $cs)
  mut i = 0
  mut tokens = []

  while $i < $n {
    let rest = (chars-rest $cs $i)
    if ($rest | str starts-with " ") or ($rest | str starts-with "\t") or ($rest | str starts-with "\r") or ($rest | str starts-with "\n") {
      $i = $i + 1
      continue
    }
    if ($rest | str starts-with "r\"") or ($rest | str starts-with "r#") {
      return { ok: false, error: "raw string literal refused", tokens: [] }
    }
    if ($rest | str starts-with "«") {
      return { ok: false, error: "guillemet identifier refused", tokens: [] }
    }
    if ($rest | str starts-with "--") {
      while $i < $n and (chars-at $cs $i) != "\n" { $i = $i + 1 }
      continue
    }
    if ($rest | str starts-with "/-") {
      let adv = if ($rest | str starts-with "/-!") { 3 } else { 2 }
      $i = $i + $adv
      mut depth = 1
      while $i < $n and $depth > 0 {
        let r2 = (chars-rest $cs $i)
        if ($r2 | str starts-with "/-") {
          $depth = $depth + 1
          $i = $i + 2
        } else if ($r2 | str starts-with "-/") {
          $depth = $depth - 1
          $i = $i + 2
        } else {
          $i = $i + 1
        }
      }
      if $depth > 0 {
        return { ok: false, error: "unterminated block comment", tokens: [] }
      }
      continue
    }

    let start = $i
    let c = (chars-at $cs $i)

    if $c == "\"" {
      mut j = $i + 1
      mut esc = false
      mut closed = false
      while $j < $n {
        let ch = (chars-at $cs $j)
        $j = $j + 1
        if $esc { $esc = false; continue }
        if $ch == "\\" { $esc = true; continue }
        if $ch == "\"" { $closed = true; break }
      }
      if not $closed {
        return { ok: false, error: "unterminated string literal", tokens: [] }
      }
      let lit = (chars-slice $cs $start ($j - $start))
      $tokens = ($tokens | append { kind: "string", text: $lit, start: $start, end: $j })
      $i = $j
      continue
    }

    if $c == "'" {
      mut j = $i + 1
      mut esc = false
      mut closed = false
      while $j < $n {
        let ch = (chars-at $cs $j)
        $j = $j + 1
        if $esc { $esc = false; continue }
        if $ch == "\\" { $esc = true; continue }
        if $ch == "'" { $closed = true; break }
      }
      if not $closed {
        return { ok: false, error: "unterminated char literal", tokens: [] }
      }
      let lit = (chars-slice $cs $start ($j - $start))
      $tokens = ($tokens | append { kind: "char", text: $lit, start: $start, end: $j })
      $i = $j
      continue
    }

    if ($rest | str starts-with ":=") {
      $tokens = ($tokens | append { kind: "sym", text: ":=", start: $start, end: ($start + 2) })
      $i = $i + 2
      continue
    }

    if ($rest | str starts-with "→") or ($rest | str starts-with "←") or ($rest | str starts-with "≠") {
      $tokens = ($tokens | append { kind: "sym", text: $c, start: $start, end: ($start + 1) })
      $i = $i + 1
      continue
    }

    if $c == "@" and (($rest | str length) > 1) and ((chars-at $cs ($i + 1)) == "[") {
      $tokens = ($tokens | append { kind: "sym", text: "@[", start: $start, end: ($start + 2) })
      $i = $i + 2
      continue
    }

    if $c == "#" {
      let m = ($rest | parse -r '^#(?P<t>[a-zA-Z][A-Za-z0-9_]*)')
      if not ($m | is-empty) {
        let t = (($m | get 0) | get t)
        let tlen = (($t | split chars) | length)
        $tokens = ($tokens | append { kind: "hashcmd", text: $"#($t)", start: $start, end: ($start + 1 + $tlen) })
        $i = $i + (1 + $tlen)
        continue
      }
    }

    let wm = ($rest | parse -r '^(?P<t>[A-Za-z_][A-Za-z0-9_.]*)')
    if not ($wm | is-empty) {
      let t = (($wm | get 0) | get t)
      let tlen = (($t | split chars) | length)
      $tokens = ($tokens | append { kind: "word", text: $t, start: $start, end: ($start + $tlen) })
      $i = $i + ($tlen)
      continue
    }

    if ($rest | str starts-with "->") {
      $tokens = ($tokens | append { kind: "sym", text: "->", start: $start, end: ($start + 2) })
      $i = $i + 2
      continue
    }

    if $c == "`" {
      mut j = $i + 1
      while $j < $n {
        let ch = (chars-at $cs $j)
        if $ch == " " or $ch == "\t" or $ch == "\r" or $ch == "\n" { $j = $j + 1; continue }
        break
      }
      if $j < $n {
        let nc = (chars-at $cs $j)
        if $nc == "(" or $nc == "[" or $nc == "{" {
          return { ok: false, error: "syntax quotation refused", tokens: [] }
        }
      }
    }

    $tokens = ($tokens | append { kind: "other", text: $c, start: $start, end: ($start + 1) })
    $i = $i + 1
  }

  let n2 = (chars-len $cs)
  $tokens = ($tokens | append { kind: "eof", text: "", start: $n2, end: $n2 })
  { ok: true, error: "", tokens: $tokens }
}

def token-at [tokens: list, idx: int] {
  if $idx < 0 or $idx >= ($tokens | length) {
    { kind: "eof", text: "", start: -1, end: -1 }
  } else {
    ($tokens | get $idx)
  }
}

def next-significant-idx [tokens: list, idx: int] {
  mut i = $idx
  let n = ($tokens | length)
  while $i < $n {
    let k = (token-at $tokens $i).kind
    if $k == "eof" { break }
    break
  }
  $i
}

def first-token-at-or-after [tokens: list, pos: int] {
  for t in $tokens {
    if $t.kind == "eof" { break }
    if $t.start >= $pos { return $t }
  }
  { kind: "eof", text: "", start: -1, end: -1 }
}

def final-name [nm: string] {
  if ($nm | str contains ".") { ($nm | split row "." | last) } else { $nm }
}

def is-cmd-word [w: string] {
  $w in $TOP_CMD
}

def split-statement-blocks [text: string] {
  let normalized = ($text | str trim)
  if $normalized == "" { return [] }
  mut blocks = []
  mut cur = []
  for line in ($normalized | lines) {
    if ($line =~ '^(theorem|def|inductive|structure)(\s|$)') {
      if not ($cur | is-empty) {
        $blocks = ($blocks | append (($cur | str join "\n") | str trim))
      }
      $cur = [$line]
    } else if not ($cur | is-empty) {
      $cur = ($cur | append $line)
    }
  }
  if not ($cur | is-empty) {
    $blocks = ($blocks | append (($cur | str join "\n") | str trim))
  }
  $blocks
}

def block-kind [block: string] {
  let head = (($block | lines | first | default "") | str trim)
  if ($head =~ '^inductive(\s|$)') {
    "inductive"
  } else if ($head =~ '^structure(\s|$)') {
    "structure"
  } else if ($head =~ '^def(\s|$)') {
    "def"
  } else if ($head =~ '^theorem(\s|$)') {
    "theorem"
  } else {
    "unknown"
  }
}

def decl-name-from-head [head: string, kw: string] {
  let prefix = $"($kw) "
  if not ($head | str starts-with $prefix) { return "" }
  (($head | str substring (($prefix | str length))..) | str trim | split row " " | first | default "")
}

def is-decl-start [tokens: list, i: int] {
  let t = (token-at $tokens $i)
  if $t.kind == "word" and ($t.text in $DECL_KW) {
    let nm = (token-at $tokens (next-significant-idx $tokens ($i + 1)))
    if $nm.kind == "word" {
      return { start: true, kw: $t.text, name: $nm.text, idx: $i }
    }
  }
  if $t.kind == "word" and ($t.text in $DECL_MODS) {
    mut j = $i + 1
    while $j < ($tokens | length) {
      let u = (token-at $tokens $j)
      if $u.kind == "eof" { break }
      if $u.kind == "word" and ($u.text in $DECL_MODS) { $j = $j + 1; continue }
      if $u.kind == "word" and ($u.text in $DECL_KW) {
        let nm = (token-at $tokens (next-significant-idx $tokens ($j + 1)))
        if $nm.kind == "word" {
          return { start: true, kw: $u.text, name: $nm.text, idx: $j }
        }
      }
      break
    }
  }
  { start: false, kw: "", name: "", idx: $i }
}

def find-decls [tokens: list, kw: string, name: string] {
  mut hits = []
  let n = ($tokens | length)
  mut i = 0
  while $i < $n {
    let d = (is-decl-start $tokens $i)
    if $d.start and $d.kw == $kw and $d.name == $name {
      let tk = (token-at $tokens $d.idx)
      $hits = ($hits | append { idx: $d.idx, start: $tk.start })
    }
    $i = $i + 1
  }
  $hits
}

def type-text-from-tokens [raw: string, from: int, to: int] {
  ($raw | split chars | skip $from | take ($to - $from) | str join "" | str trim)
}

def is-structure-field-start [tokens: list, i: int, n: int] {
  if $i >= $n { return false }
  let t = (token-at $tokens $i)
  if $t.kind != "word" { return false }
  if (is-cmd-word $t.text) { return false }
  let c = (token-at $tokens ($i + 1))
  $c.text == ":"
}

def inductive-body-ended [tokens: list, i: int] {
  let t = (token-at $tokens $i)
  if $t.kind == "eof" { return true }
  if $t.kind == "word" and ($t.text in ($DECL_KW | append ["end" "namespace"])) { return true }
  if $t.kind == "word" and $t.text == "deriving" { return true }
  false
}

def parse-inductive-tokens [tokens: list, kw_idx: int, raw: string] {
  let n = ($tokens | length)
  let name_t = (token-at $tokens (next-significant-idx $tokens ($kw_idx + 1)))
  if $name_t.kind != "word" {
    return { ok: false, error: "malformed inductive", name: "", ctors: [] }
  }
  mut j = (next-significant-idx $tokens ($kw_idx + 2))
  while $j < $n {
    if (inductive-body-ended $tokens $j) { break }
    let u = (token-at $tokens $j)
    if $u.kind == "word" and $u.text == "extends" {
      return { ok: false, error: "extends refused", name: $name_t.text, ctors: [] }
    }
    if $u.text == "(" or $u.text == ")" or $u.text == "[" or $u.text == "]" {
      return { ok: false, error: "parameters refused", name: $name_t.text, ctors: [] }
    }
    if $u.kind == "sym" and $u.text == ":=" {
      return { ok: false, error: "malformed inductive", name: $name_t.text, ctors: [] }
    }
    if $u.text == ":" {
      return { ok: false, error: "indexed type refused", name: $name_t.text, ctors: [] }
    }
    if $u.kind == "word" and $u.text == "where" {
      $j = (next-significant-idx $tokens ($j + 1))
      continue
    }
    if $u.kind == "other" and $u.text == "|" { break }
    if $u.kind == "sym" and ($u.text == "→" or $u.text == "->" or $u.text == ":=") {
      return { ok: false, error: $"arrow-style constructor refused: ($name_t.text)", name: $name_t.text, ctors: [] }
    }
    $j = $j + 1
  }

  mut ctors = []
  while $j < $n {
  let t = (token-at $tokens $j)
  if (inductive-body-ended $tokens $j) { break }
  if $t.kind == "word" and $t.text == "where" {
    $j = (next-significant-idx $tokens ($j + 1))
    continue
  }
  if not ($t.kind == "other" and $t.text == "|") { break }

  let ctor_start = $j
  mut k = $j + 1
  mut ctor_name = ""
  while $k < $n {
    let u = (token-at $tokens $k)
    if (inductive-body-ended $tokens $k) { break }
    if $u.kind == "other" and $u.text == "|" { break }
    if $u.kind == "sym" and ($u.text == "→" or $u.text == "->" or $u.text == ":=") {
      return { ok: false, error: $"arrow-style constructor refused: ($ctor_name)", name: $name_t.text, ctors: [] }
    }
    if $ctor_name == "" and $u.kind == "word" { $ctor_name = $u.text }
    $k = $k + 1
  }
  let slice_start = (token-at $tokens $ctor_start).start
  let slice_end = (token-end (token-at $tokens ($k - 1)))
  let line = (chars-slice ($raw | split chars) $slice_start ($slice_end - $slice_start))
  let p = (parse-ctor-slice $line)
  if not $p.ok { return { ok: false, error: $p.error, name: $name_t.text, ctors: [] } }
  $ctors = ($ctors | append $p.ctor)
  $j = $k
  }
  { ok: true, error: "", name: $name_t.text, ctors: $ctors }
}

def parse-ctor-slice [line: string] {
  let body = ($line | str trim | str substring 1.. | str trim)
  if $body == "" { return { ok: false, error: $"empty constructor: ($line)", ctor: null } }
  if ($body | str contains "->") or ($body | str contains "→") {
    return { ok: false, error: $"arrow-style constructor refused: ($line)" }
  }
  if ($body | str contains "(") and ($body | str ends-with ")") {
    let name = ($body | split row "(" | first | str trim)
    let inside = ($body | split row "(" | skip 1 | str join "(")
    let inside = ($inside | str substring 0..(($inside | str length) - 1))
    let fields = (parse-fields $inside)
    if not $fields.ok { return { ok: false, error: $fields.error, ctor: null } }
    { ok: true, ctor: { name: $name, fields: $fields.fields }, error: "" }
  } else {
    { ok: true, ctor: { name: $body, fields: [] }, error: "" }
  }
}

def parse-fields [inside: string] {
  if ($inside | str trim) == "" { return { ok: true, fields: [] } }
  mut fields = []
  mut cur = ""
  mut depth = 0
  for ch in ($inside | split chars) {
    if $ch == "(" { $depth = $depth + 1 }
    if $ch == ")" { $depth = $depth - 1 }
    if $ch == "," and $depth == 0 {
      let f = (parse-one-field $cur)
      if not $f.ok { return $f }
      $fields = ($fields | append $f.field)
      $cur = ""
    } else {
      $cur = $cur + $ch
    }
  }
  if ($cur | str trim) != "" {
    let f = (parse-one-field $cur)
    if not $f.ok { return $f }
    $fields = ($fields | append $f.field)
  }
  { ok: true, fields: $fields }
}

def parse-one-field [s: string] {
  let t = ($s | str trim)
  if ($t | str contains ":=") {
    return { ok: false, field: null, error: "field default refused" }
  }
  if ($t | str contains ":") {
    let parts = ($t | split row ":")
    let fn = ($parts | first | str trim)
    let ft = ($parts | skip 1 | str join ":" | str trim)
    { ok: true, field: { name: $fn, type: $ft } }
  } else {
    { ok: true, field: { name: "", type: $t } }
  }
}

def parse-structure-tokens [tokens: list, kw_idx: int, raw: string] {
  let n = ($tokens | length)
  let name_t = (token-at $tokens (next-significant-idx $tokens ($kw_idx + 1)))
  if $name_t.kind != "word" {
    return { ok: false, error: "malformed structure", name: "", fields: [] }
  }
  mut j = (next-significant-idx $tokens ($kw_idx + 2))
  while $j < $n {
    let u = (token-at $tokens $j)
    if $u.kind == "word" and (is-cmd-word $u.text) { break }
    if $u.kind == "word" and $u.text == "extends" {
      return { ok: false, error: "extends refused", name: $name_t.text, fields: [] }
    }
    if $u.text == "(" or $u.text == ")" or $u.text == "[" or $u.text == "]" {
      return { ok: false, error: "parameters refused", name: $name_t.text, fields: [] }
    }
    if $u.kind == "sym" and $u.text == ":=" {
      return { ok: false, error: "field default refused", name: $name_t.text, fields: [] }
    }
    if $u.kind == "word" and $u.text == "where" {
      $j = (next-significant-idx $tokens ($j + 1))
      break
    }
    $j = $j + 1
  }

  mut fields = []
  while $j < $n {
    if not (is-structure-field-start $tokens $j $n) { break }
    let fn_t = (token-at $tokens $j)
    let fn = $fn_t.text
    mut k = $j + 2
    while $k < $n {
      if (is-structure-field-start $tokens $k $n) { break }
      let u = (token-at $tokens $k)
      if $u.kind == "word" and (is-cmd-word $u.text) { break }
      if $u.kind == "sym" and $u.text == ":=" {
        return { ok: false, error: $"field default refused: ($name_t.text)", name: $name_t.text, fields: [] }
      }
      $k = $k + 1
    }
    let type_from = (token-at $tokens ($j + 2)).start
    let type_to = if $k <= ($j + 2) { type_from } else { (token-end (token-at $tokens ($k - 1))) }
    let ft = (type-text-from-tokens $raw $type_from $type_to)
    $fields = ($fields | append { name: $fn, type: $ft })
    $j = $k
  }
  { ok: true, error: "", name: $name_t.text, fields: $fields }
}

def parse-type-decl [tokens: list, kw_idx: int, raw: string, kind: string] {
  if $kind == "inductive" {
    parse-inductive-tokens $tokens $kw_idx $raw
  } else {
    parse-structure-tokens $tokens $kw_idx $raw
  }
}

def parse-type-decl-from-block [block: string, kind: string] {
  let lex = (lex-tokens $block)
  if not $lex.ok { return { ok: false, error: $lex.error, name: "", ctors: [], fields: [] } }
  let tokens = $lex.tokens
  let n = ($tokens | length)
  mut i = 0
  while $i < $n {
    let d = (is-decl-start $tokens $i)
    if $d.start and $d.kw == $kind {
      let p = (parse-type-decl $tokens $d.idx $block $kind)
      if $kind == "inductive" {
        return $p
      }
      return $p
    }
    $i = $i + 1
  }
  { ok: false, error: $"no ($kind) in block", name: "", ctors: [], fields: [] }
}

def ctors-equal [a: list, b: list] {
  if ($a | length) != ($b | length) { return false }
  for i in 0..(($a | length) - 1) {
    let x = ($a | get $i)
    let y = ($b | get $i)
    if $x.name != $y.name { return false }
    if ($x.fields | length) != ($y.fields | length) { return false }
    if ($x.fields | length) > 0 {
      for j in 0..(($x.fields | length) - 1) {
        let xf = ($x.fields | get $j)
        let yf = ($y.fields | get $j)
        if $xf.name != $yf.name or $xf.type != $yf.type { return false }
      }
    }
  }
  true
}

def fields-equal [a: list, b: list] {
  if ($a | length) != ($b | length) { return false }
  for i in 0..(($a | length) - 1) {
    let x = ($a | get $i)
    let y = ($b | get $i)
    if $x.name != $y.name or $x.type != $y.type { return false }
  }
  true
}

def check-banned-tokens [tokens: list] {
  mut errs = []
  let n = ($tokens | length)
  mut i = 0
  while $i < $n {
    let t = (token-at $tokens $i)
    if $t.kind == "string" or $t.kind == "char" {
      $i = $i + 1
      continue
    }
    if $t.kind == "hashcmd" {
      $errs = ($errs | append "banned # command in spec")
    }
    if $t.kind == "sym" and $t.text == "@[" {
      $errs = ($errs | append 'banned token: @[')
    }
    if $t.kind == "word" and ($t.text in $BANNED) {
      $errs = ($errs | append $"banned token: ($t.text)")
    }
    if $t.kind == "word" and $t.text == "deriving" {
      mut j = $i + 1
      while $j < $n {
        let u = (token-at $tokens $j)
        if $u.kind == "eof" { break }
        if $u.kind == "word" and (is-cmd-word $u.text) { break }
        if $u.kind == "word" and $u.text == "instance" {
          $errs = ($errs | append "banned token: instance")
          break
        }
        $j = $j + 1
      }
    }
    $i = $i + 1
  }
  $errs | uniq
}

def check-imports-opens-tokens [tokens: list, ns: string] {
  mut errs = []
  let n = ($tokens | length)
  mut i = 0
  while $i < $n {
    let t = (token-at $tokens $i)
    if $t.kind == "word" and $t.text == "import" {
      let m = (token-at $tokens ($i + 1))
      if $m.kind == "word" {
        let mod = $m.text
        if not (($mod | str starts-with "Lean.") or ($mod | str starts-with "Std.")) {
          $errs = ($errs | append $"import not allowed: ($mod)")
        }
      }
    }
    if $t.kind == "word" and $t.text == "open" {
      mut j = $i + 1
      while $j < $n {
        let u = (token-at $tokens $j)
        if $u.kind == "eof" { break }
        if $u.kind == "word" and (is-cmd-word $u.text) { break }
        if $u.kind == "word" and not ($u.text in $OPEN_STOP) {
          if $u.text != "Lean" and $u.text != $ns {
            $errs = ($errs | append $"open not allowed: ($u.text)")
          }
        }
        $j = $j + 1
      }
    }
    $i = $i + 1
  }
  $errs
}

def namespace-name-tokens [tokens: list] {
  mut names = []
  let n = ($tokens | length)
  mut i = 0
  while $i < $n {
    let t = (token-at $tokens $i)
    if $t.kind == "word" and $t.text == "namespace" {
      let nm = (token-at $tokens (next-significant-idx $tokens ($i + 1)))
      if $nm.kind == "word" { $names = ($names | append $nm.text) }
    }
    $i = $i + 1
  }
  $names
}

def collect-decl-final-names [tokens: list] {
  mut names = []
  let n = ($tokens | length)
  mut i = 0
  while $i < $n {
    let d = (is-decl-start $tokens $i)
    if $d.start {
      $names = ($names | append { kind: $d.kw, name: (final-name $d.name), full: $d.name })
      $i = $d.idx + 1
    } else {
      $i = $i + 1
    }
  }
  $names
}

def theorem-is-private [tokens: list, decl_idx: int] {
  mut j = $decl_idx - 1
  while $j >= 0 {
    let p = (token-at $tokens $j)
    if $p.kind == "word" and $p.text == "private" { return true }
    if $p.kind == "word" and ($p.text in $DECL_MODS) { $j = $j - 1; continue }
    break
  }
  false
}

def collect-spec-theorems [tokens: list] {
  mut out = []
  let n = ($tokens | length)
  mut i = 0
  while $i < $n {
    let d = (is-decl-start $tokens $i)
    if $d.start and $d.kw == "theorem" {
      $out = ($out | append {
        name: $d.name
        private: (theorem-is-private $tokens $d.idx)
        idx: $d.idx
      })
      $i = $d.idx + 1
      continue
    }
    $i = $i + 1
  }
  $out
}

def scan-all-spec-types [tokens: list, raw: string] {
  mut decls = []
  let n = ($tokens | length)
  mut i = 0
  while $i < $n {
    let d = (is-decl-start $tokens $i)
    if $d.start and ($d.kw == "inductive" or $d.kw == "structure") {
      let p = (parse-type-decl $tokens $d.idx $raw $d.kw)
      $decls = ($decls | append { kind: $d.kw, result: $p })
      $i = $d.idx + 1
      continue
    }
    $i = $i + 1
  }
  $decls
}

def match-frozen-span [spec_raw: string, spec_cs: list, decl_start: int, frozen: string, label: string] {
  let flen = (($frozen | split chars) | length)
  if (chars-slice $spec_cs $decl_start $flen) != $frozen {
    return { ok: false, error: $"($label) mismatch" }
  }
  let end_pos = $decl_start + $flen
  { ok: true, error: "", end_pos: $end_pos }
}

def run-lean-sync [statements_path: string, spec_path: string] {
  if not ($statements_path | path exists) {
    refuse ["statements file unreadable"]
  }
  if not ($spec_path | path exists) {
    refuse ["spec file unreadable"]
  }
  let stmt_raw = (try { open --raw $statements_path } catch { "" })
  if ($stmt_raw | str trim) == "" {
    refuse ["empty statements file"]
  }
  let spec_raw = (try { open --raw $spec_path } catch { "" })
  if ($spec_raw | str trim) == "" {
    refuse ["empty spec file"]
  }

  let blocks = (split-statement-blocks $stmt_raw)
  let law_blocks = ($blocks | where {|b| (block-kind $b) == "theorem" })
  if ($law_blocks | is-empty) {
    refuse ["no law theorem blocks in statements"]
  }

  let spec_lex = (lex-tokens $spec_raw)
  if not $spec_lex.ok { refuse [$spec_lex.error] }
  let tokens = $spec_lex.tokens
  let spec_cs = ($spec_raw | split chars)

  mut refusals = []
  $refusals = ($refusals | append (check-banned-tokens $tokens))

  let nss = (namespace-name-tokens $tokens)
  if ($nss | length) > 1 {
    $refusals = ($refusals | append "at most one namespace allowed")
  }
  let ns = ($nss | first | default "")
  $refusals = ($refusals | append (check-imports-opens-tokens $tokens $ns))

  let decls = (collect-decl-final-names $tokens)
  for d in ($decls | group-by name | columns) {
    if (($decls | where {|x| $x.name == $d} | length) > 1) {
      $refusals = ($refusals | append $"duplicate final name: ($d)")
    }
  }

  mut law_names = []
  for b in $law_blocks {
    let head = (($b | lines | first) | str trim)
    $law_names = ($law_names | append (decl-name-from-head $head "theorem"))
  }

  let spec_thms = (collect-spec-theorems $tokens)
  for th in $spec_thms {
    if not $th.private and not ($th.name in $law_names) {
      $refusals = ($refusals | append $"unlisted theorem in spec: ($th.name)")
    }
  }

  for td in (scan-all-spec-types $tokens $spec_raw) {
    if not $td.result.ok {
      $refusals = ($refusals | append $td.result.error)
    }
  }

  for b in $blocks {
    let k = (block-kind $b)
    if $k == "inductive" or $k == "structure" {
      let head = (($b | lines | first) | str trim)
      let nm = (decl-name-from-head $head $k)
      let stmt_p = (parse-type-decl-from-block $b $k)
      if not $stmt_p.ok {
        $refusals = ($refusals | append $stmt_p.error)
        continue
      }
      let sites = (find-decls $tokens $k $nm)
      if ($sites | length) != 1 {
        let other_kw = if $k == "inductive" { "structure" } else { "inductive" }
        if ((find-decls $tokens $other_kw $nm) | length) > 0 {
          $refusals = ($refusals | append $"listed ($k) ($nm) but spec declares ($other_kw)")
        } else {
          $refusals = ($refusals | append $"($k) ($nm) missing or duplicated in spec")
        }
        continue
      }
      let site = ($sites | first)
      let spec_p = (parse-type-decl $tokens $site.idx $spec_raw $k)
      if not $spec_p.ok {
        $refusals = ($refusals | append $spec_p.error)
        continue
      }
      if $k == "inductive" {
        if not (ctors-equal $stmt_p.ctors $spec_p.ctors) {
          $refusals = ($refusals | append $"inductive ($nm) mismatch")
        }
      } else {
        if not (fields-equal $stmt_p.fields $spec_p.fields) {
          $refusals = ($refusals | append $"structure ($nm) mismatch")
        }
      }
    }
  }

  for b in $blocks {
    let k = (block-kind $b)
    if $k == "unknown" {
      $refusals = ($refusals | append "unknown statement block kind")
      continue
    }
    if $k == "theorem" {
      let nm = (decl-name-from-head (($b | lines | first) | str trim) "theorem")
      let sites = (find-decls $tokens "theorem" $nm)
      if ($sites | length) != 1 {
        $refusals = ($refusals | append $"theorem ($nm) missing or duplicated in spec")
        continue
      }
      let site = ($sites | first)
      let m = (match-frozen-span $spec_raw $spec_cs $site.start $b $"law statement")
      if not $m.ok {
        $refusals = ($refusals | append $"law statement mismatch: ($nm)")
        continue
      }
      let tok = (first-token-at-or-after $tokens $m.end_pos)
      if $tok.text != ":=" {
        $refusals = ($refusals | append $"law ($nm) not followed by :=")
      }
    } else if $k == "def" {
      let nm = (decl-name-from-head (($b | lines | first) | str trim) "def")
      let sites = (find-decls $tokens "def" $nm)
      if ($sites | length) != 1 {
        $refusals = ($refusals | append $"frozen helper ($nm) missing or duplicated in spec")
        continue
      }
      let site = ($sites | first)
      let m = (match-frozen-span $spec_raw $spec_cs $site.start $b "helper")
      if not $m.ok {
        $refusals = ($refusals | append $"helper mismatch: ($nm)")
        continue
      }
      let tok = (first-token-at-or-after $tokens $m.end_pos)
      if $tok.kind == "eof" { continue }
      if $tok.kind == "sym" or $tok.kind == "other" {
        $refusals = ($refusals | append $"helper ($nm) not closed before ($tok.text)")
      } else if $tok.kind == "word" and not ($tok.text in $TOP_AFTER_HELPER) {
        $refusals = ($refusals | append $"helper ($nm) not closed before ($tok.text)")
      }
    }
  }

  $refusals = ($refusals | uniq)
  if not ($refusals | is-empty) {
    refuse $refusals
  }
  succeed
}

def main [statements_path: string, spec_path: string] {
  try {
    run-lean-sync $statements_path $spec_path
  } catch {|err|
    emit false 2 null $"lean-sync internal: ($err.msg)"
    exit 2
  }
}