#!/usr/bin/env nu
# Compare committed statements.lean against product spec (lean-sync / R4).

const CMD = "lean-sync"

const BANNED = [
  "variable" "include" "omit" "notation" "macro" "macro_rules" "syntax"
  "sorry" "admit" "axiom" "native_decide" "attribute" "set_option" "mutual"
  "abbrev" "opaque" "section" "elab" "infix" "infixl" "infixr" "prefix" "postfix"
  "example" "export"
]

const DECL_MODS = [
  "private" "protected" "partial" "unsafe" "noncomputable" "nonrec"
]

const DECL_KW = ["def" "theorem" "inductive" "structure"]

const TOP_AFTER_HELPER = [
  "theorem" "def" "inductive" "structure" "namespace" "end" "private" "import" "open"
]

const OPEN_STOP = ["in" "hiding" "all" "renaming" "privacy"]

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

# --- linear lexer: {kind, text, start}; comments omitted; string/char opaque ---
def lex-tokens [text: string] {
  let cs = ($text | split chars)
  let n = (chars-len $cs)
  mut i = 0
  mut tokens = []

  while $i < $n {
    let rest = (chars-rest $cs $i)
    if ($rest | str starts-with " ") or ($rest | str starts-with "\t") or ($rest | str starts-with "\r") {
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
      continue
    }

    let start = $i
    let c = (chars-at $cs $i)

    if $c == "\n" {
      $tokens = ($tokens | append { kind: "newline", text: "\n", start: $start })
      $i = $i + 1
      continue
    }

    if $c == "\"" {
      mut j = $i + 1
      mut esc = false
      while $j < $n {
        let ch = (chars-at $cs $j)
        $j = $j + 1
        if $esc { $esc = false; continue }
        if $ch == "\\" { $esc = true; continue }
        if $ch == "\"" { break }
      }
      let lit = (chars-slice $cs $start ($j - $start))
      $tokens = ($tokens | append { kind: "string", text: $lit, start: $start })
      $i = $j
      continue
    }

    if $c == "'" {
      mut j = $i + 1
      mut esc = false
      while $j < $n {
        let ch = (chars-at $cs $j)
        $j = $j + 1
        if $esc { $esc = false; continue }
        if $ch == "\\" { $esc = true; continue }
        if $ch == "'" { break }
      }
      let lit = (chars-slice $cs $start ($j - $start))
      $tokens = ($tokens | append { kind: "char", text: $lit, start: $start })
      $i = $j
      continue
    }

    if ($rest | str starts-with ":=") {
      $tokens = ($tokens | append { kind: "sym", text: ":=", start: $start })
      $i = $i + 2
      continue
    }

    if ($rest | str starts-with "→") or ($rest | str starts-with "←") or ($rest | str starts-with "≠") {
      $tokens = ($tokens | append { kind: "sym", text: $c, start: $start })
      $i = $i + 1
      continue
    }

    if $c == "@" and (($rest | str length) > 1) and ((chars-at $cs ($i + 1)) == "[") {
      $tokens = ($tokens | append { kind: "sym", text: "@[", start: $start })
      $i = $i + 2
      continue
    }

    if $c == "#" {
      let m = ($rest | parse -r '^#(?P<t>[a-zA-Z][A-Za-z0-9_]*)')
      if not ($m | is-empty) {
        let t = (($m | get 0) | get t)
        $tokens = ($tokens | append { kind: "hashcmd", text: $"#($t)", start: $start })
        $i = $i + (1 + (($t | split chars) | length))
        continue
      }
    }

    let wm = ($rest | parse -r '^(?P<t>[A-Za-z_][A-Za-z0-9_.]*)')
    if not ($wm | is-empty) {
      let t = (($wm | get 0) | get t)
      $tokens = ($tokens | append { kind: "word", text: $t, start: $start })
      $i = $i + (($t | split chars) | length)
      continue
    }

    if ($rest | str starts-with "->") {
      $tokens = ($tokens | append { kind: "sym", text: "->", start: $start })
      $i = $i + 2
      continue
    }

    $tokens = ($tokens | append { kind: "other", text: $c, start: $start })
    $i = $i + 1
  }

  $tokens = ($tokens | append { kind: "eof", text: "", start: $n })
  { ok: true, error: "", tokens: $tokens }
}

def token-at [tokens: list, idx: int] {
  if $idx < 0 or $idx >= ($tokens | length) {
    { kind: "eof", text: "", start: -1 }
  } else {
    ($tokens | get $idx)
  }
}

def skip-to-significant [tokens: list, idx: int] {
  mut i = $idx
  let n = ($tokens | length)
  while $i < $n {
    let k = (token-at $tokens $i).kind
    if $k == "newline" or $k == "eof" { $i = $i + 1; continue }
    break
  }
  $i
}

def final-name [nm: string] {
  if ($nm | str contains ".") { ($nm | split row "." | last) } else { $nm }
}

# statements file: split at column-0 theorem/def/inductive/structure only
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

def parse-ctor-line [line: string] {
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

def parse-inductive-stmt [block: string] {
  let lines = ($block | lines)
  let head = ($lines | first | str trim)
  if ($head | str contains "(") {
    return { ok: false, error: $"inductive parameters refused in statements: ($head)" }
  }
  if ($head | str contains "extends") {
    return { ok: false, error: "extends refused in statements" }
  }
  if ($head | str contains "[") {
    return { ok: false, error: "indexed inductive refused in statements" }
  }
  let name = (decl-name-from-head $head "inductive")
  mut ctors = []
  for line in ($lines | skip 1) {
    let l = ($line | str trim)
    if $l == "" { continue }
    if ($l | str starts-with "|") {
      let p = (parse-ctor-line $l)
      if not $p.ok { return $p }
      $ctors = ($ctors | append $p.ctor)
    } else { break }
  }
  { ok: true, name: $name, ctors: $ctors, error: "" }
}

def parse-structure-stmt [block: string] {
  let lines = ($block | lines)
  let head = ($lines | first | str trim)
  if ($head | str contains "(") { return { ok: false, error: "structure parameters refused" } }
  if ($head | str contains "extends") { return { ok: false, error: "extends refused in statements" } }
  let name = (decl-name-from-head $head "structure")
  mut fields = []
  for line in ($lines | skip 1) {
    let l = ($line | str trim)
    if $l == "" { continue }
    if ($l | str contains ":=") {
      return { ok: false, error: "field default refused in statements" }
    }
    if ($l | str contains ":") {
      let parts = ($l | split row ":")
      let fn = ($parts | first | str trim)
      let ft = ($parts | skip 1 | str join ":" | str trim)
      $fields = ($fields | append { name: $fn, type: $ft })
    } else { break }
  }
  { ok: true, name: $name, fields: $fields, error: "" }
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

def find-code-site-chars [cs: list, kw: string, name: string] {
  let needle = $"($kw) ($name)"
  let nlen = (($needle | split chars) | length)
  let n = (chars-len $cs)
  if $nlen == 0 or $n < $nlen { return [] }
  mut hits = []
  for abs in 0..($n - $nlen) {
    if (chars-slice $cs $abs $nlen) != $needle { continue }
    let ok_before = if $abs == 0 { true } else {
      let before = (chars-at $cs ($abs - 1))
      ($before == " " or $before == "\n" or $before == "\r" or $before == "\t")
    }
    if $ok_before { $hits = ($hits | append $abs) }
  }
  $hits
}

def find-code-site [text: string, kw: string, name: string] {
  find-code-site-chars ($text | split chars) $kw $name
}

def skip-ws-comments-chars [cs: list, pos: int] {
  let n = (chars-len $cs)
  mut i = $pos
  while $i < $n {
    let rest = (chars-rest $cs $i)
    if ($rest =~ '^[\s]+') {
      let m = ($rest | parse -r '^(?P<w>\s+)')
      $i = $i + (($m | get 0 | get w) | str length)
      continue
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
      continue
    }
    break
  }
  $i
}

def read-token-after-span [text: string, pos: int] {
  let cs = ($text | split chars)
  let at = (skip-ws-comments-chars $cs $pos)
  let tokens = (lex-tokens $text).tokens
  for t in $tokens {
    if $t.start >= $at and $t.kind != "newline" {
      return $t
    }
  }
  { kind: "eof", text: "", start: -1 }
}

def check-banned-tokens [tokens: list] {
  mut errs = []
  let n = ($tokens | length)
  mut i = 0
  while $i < $n {
    let t = (token-at $tokens $i)
    if $t.kind == "hashcmd" {
      $errs = ($errs | append "banned # command in spec")
    }
    if $t.kind == "sym" and $t.text == "@[" {
      $errs = ($errs | append 'banned token: @[')
    }
    if $t.kind == "word" {
      if ($t.text in $BANNED) {
        $errs = ($errs | append $"banned token: ($t.text)")
      }
      if $t.text == "instance" {
        $errs = ($errs | append "banned token: instance")
      }
      if $t.text == "deriving" {
        mut j = $i + 1
        while $j < $n {
          let u = (token-at $tokens $j)
          if $u.kind == "newline" { break }
          if $u.kind == "word" and $u.text == "instance" {
            $errs = ($errs | append "banned token: instance")
            break
          }
          $j = $j + 1
        }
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
        if $u.kind == "newline" { break }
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
  for t in $tokens {
    if $t.kind == "word" and $t.text == "namespace" {
      # next significant word
    }
  }
  mut i = 0
  let n = ($tokens | length)
  while $i < $n {
    let t = (token-at $tokens $i)
    if $t.kind == "word" and $t.text == "namespace" {
      let nm = (token-at $tokens (skip-to-significant $tokens ($i + 1)))
      if $nm.kind == "word" { $names = ($names | append $nm.text) }
    }
    $i = $i + 1
  }
  $names
}

def is-decl-start [tokens: list, i: int] {
  let t = (token-at $tokens $i)
  if $t.kind != "word" { return { start: false, kw: "", name: "", idx: $i } }
  if ($t.text in $DECL_KW) {
    let nm = (token-at $tokens (skip-to-significant $tokens ($i + 1)))
    if $nm.kind == "word" {
      return { start: true, kw: $t.text, name: $nm.text, idx: $i }
    }
  }
  if ($t.text in $DECL_MODS) or $t.text == "private" {
    mut j = $i + 1
    while $j < ($tokens | length) {
      let u = (token-at $tokens $j)
      if $u.kind == "newline" { break }
      if $u.kind == "word" and ($u.text in $DECL_MODS) { $j = $j + 1; continue }
      if $u.kind == "word" and ($u.text in $DECL_KW) {
        let nm = (token-at $tokens (skip-to-significant $tokens ($j + 1)))
        if $nm.kind == "word" {
          return { start: true, kw: $u.text, name: $nm.text, idx: $j }
        }
      }
      break
    }
  }
  { start: false, kw: "", name: "", idx: $i }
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

def collect-spec-theorems [tokens: list] {
  mut out = []
  let n = ($tokens | length)
  mut i = 0
  while $i < $n {
    let t = (token-at $tokens $i)
    if $t.kind == "word" and $t.text == "private" {
      let j = (skip-to-significant $tokens ($i + 1))
      let u = (token-at $tokens $j)
      if $u.kind == "word" and $u.text == "theorem" {
        let nm = (token-at $tokens (skip-to-significant $tokens ($j + 1)))
        if $nm.kind == "word" {
          $out = ($out | append { name: $nm.text, private: true, pos: $j })
          $i = $j + 1
          continue
        }
      }
    }
    if $t.kind == "word" and $t.text == "theorem" {
      let nm = (token-at $tokens (skip-to-significant $tokens ($i + 1)))
      if $nm.kind == "word" {
        $out = ($out | append { name: $nm.text, private: false, pos: $i })
        $i = $i + 1
        continue
      }
    }
    $i = $i + 1
  }
  $out
}

def tokens-until-newline [tokens: list, start: int] {
  mut out = []
  mut i = $start
  let n = ($tokens | length)
  while $i < $n {
    let t = (token-at $tokens $i)
    if $t.kind == "newline" { break }
    $out = ($out | append $t)
    $i = $i + 1
  }
  $out
}

def header-refuses-shape [hline: list] {
  mut errs = []
  for t in $hline {
    if $t.kind == "word" and $t.text == "extends" {
      $errs = ($errs | append "extends refused")
    }
    if $t.text == "(" or $t.text == ")" {
      $errs = ($errs | append "parameters refused")
    }
    if $t.text == "[" or $t.text == "]" {
      $errs = ($errs | append "indexed type refused")
    }
  }
  $errs
}

def parse-inductive-from-tokens [tokens: list, kw_idx: int, raw: string] {
  let cs = ($raw | split chars)
  let name_t = (token-at $tokens (skip-to-significant $tokens ($kw_idx + 1)))
  if $name_t.kind != "word" {
    return { ok: false, error: "malformed inductive", name: "", ctors: [] }
  }
  mut i = (skip-to-significant $tokens ($kw_idx + 2))
  let hline = (tokens-until-newline $tokens $kw_idx)
  let shape_errs = (header-refuses-shape $hline)
  if not ($shape_errs | is-empty) {
    return { ok: false, error: ($shape_errs | first), name: $name_t.text, ctors: [] }
  }
  let w0 = (token-at $tokens $i)
  if $w0.kind == "word" and $w0.text == "where" {
    $i = (skip-to-significant $tokens ($i + 1))
  }
  mut ctors = []
  let n = ($tokens | length)
  while $i < $n {
    let t = (token-at $tokens $i)
    if $t.kind == "newline" { $i = $i + 1; continue }
    if $t.kind == "word" and $t.text == "deriving" { break }
    if $t.kind == "word" and $t.text == "where" {
      $i = (skip-to-significant $tokens ($i + 1))
      continue
    }
    if not ($t.kind == "other" and $t.text == "|") {
      if $t.kind == "word" and ($t.text in $DECL_KW) { break }
      if $t.kind == "word" and $t.text == "end" { break }
      break
    }
    let line_start = (token-at $tokens $i).start
    mut j = $i + 1
    mut saw_arrow = false
    mut ctor_name = ""
    mut line_end = $line_start
    while $j < $n {
      let u = (token-at $tokens $j)
      if $u.kind == "newline" { break }
      $line_end = $u.start + (($u.text | split chars) | length)
      if $u.kind == "sym" and ($u.text == "→" or $u.text == "->" or $u.text == ":=") {
        if $u.text != ":=" { $saw_arrow = true }
      }
      if $ctor_name == "" and $u.kind == "word" { $ctor_name = $u.text }
      $j = $j + 1
    }
    if $saw_arrow {
      return { ok: false, error: $"arrow-style constructor refused: ($ctor_name)", name: $name_t.text, ctors: [] }
    }
    let line = (chars-slice $cs $line_start ($line_end - $line_start))
    let p = (parse-ctor-line $line)
    if not $p.ok { return { ok: false, error: $p.error, name: $name_t.text, ctors: [] } }
    $ctors = ($ctors | append $p.ctor)
    $i = $j
  }
  { ok: true, error: "", name: $name_t.text, ctors: $ctors }
}

def parse-structure-from-tokens [tokens: list, kw_idx: int, raw: string] {
  let cs = ($raw | split chars)
  let name_t = (token-at $tokens (skip-to-significant $tokens ($kw_idx + 1)))
  if $name_t.kind != "word" {
    return { ok: false, error: "malformed structure", name: "", fields: [] }
  }
  let hline = (tokens-until-newline $tokens $kw_idx)
  let shape_errs = (header-refuses-shape $hline)
  if not ($shape_errs | is-empty) {
    return { ok: false, error: ($shape_errs | first), name: $name_t.text, fields: [] }
  }
  mut fields = []
  let n = ($tokens | length)
  mut i = (skip-to-significant $tokens ($kw_idx + 2))
  let sw = (token-at $tokens $i)
  if $sw.kind == "word" and $sw.text == "where" {
    $i = (skip-to-significant $tokens ($i + 1))
  }
  while $i < $n {
    let t = (token-at $tokens $i)
    if $t.kind == "newline" { $i = $i + 1; continue }
    if $t.kind == "word" and ($t.text in ($DECL_KW | append ["end" "deriving"])) { break }
    if $t.kind != "word" { break }
    let fn = $t.text
    let colon = (token-at $tokens ($i + 1))
    if not ($colon.text == ":") { break }
    let line_start = $t.start
    mut j = $i + 1
    mut line_end = $line_start
    mut saw_default = false
    while $j < $n {
      let u = (token-at $tokens $j)
      if $u.kind == "newline" { break }
      $line_end = $u.start + (($u.text | split chars) | length)
      if $u.kind == "sym" and $u.text == ":=" { $saw_default = true }
      $j = $j + 1
    }
    if $saw_default {
      return { ok: false, error: $"field default refused: ($name_t.text)", name: $name_t.text, fields: [] }
    }
    let line = (chars-slice $cs $line_start ($line_end - $line_start))
    let ci = ($line | str index-of ":")
    let ft = if $ci == null { "" } else { ($line | str substring ($ci + 1).. | str trim) }
    $fields = ($fields | append { name: $fn, type: $ft })
    $i = $j
  }
  { ok: true, error: "", name: $name_t.text, fields: $fields }
}

def scan-all-spec-types [tokens: list, raw: string] {
  mut decls = []
  let n = ($tokens | length)
  mut i = 0
  while $i < $n {
    let t = (token-at $tokens $i)
    if $t.kind == "word" and $t.text == "inductive" {
      let p = (parse-inductive-from-tokens $tokens $i $raw)
      $decls = ($decls | append { kind: "inductive", result: $p })
      $i = $i + 1
      continue
    }
    if $t.kind == "word" and $t.text == "structure" {
      let p = (parse-structure-from-tokens $tokens $i $raw)
      $decls = ($decls | append { kind: "structure", result: $p })
      $i = $i + 1
      continue
    }
    $i = $i + 1
  }
  $decls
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
  let dup = ($decls | group-by name | columns | where {|k|
    (($decls | where {|d| $d.name == $k} | length) > 1)
  })
  for d in $dup {
    $refusals = ($refusals | append $"duplicate final name: ($d)")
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

  let spec_types = (scan-all-spec-types $tokens $spec_raw)
  for td in $spec_types {
    let p = $td.result
    if not $p.ok {
      $refusals = ($refusals | append $p.error)
      continue
    }
    let stmt_block = ($blocks | where {|b|
      let k = (block-kind $b)
      if $k == "inductive" {
        (decl-name-from-head (($b | lines | first) | str trim) "inductive") == $p.name
      } else if $k == "structure" {
        (decl-name-from-head (($b | lines | first) | str trim) "structure") == $p.name
      } else { false }
    } | first)
    if $stmt_block != null {
      if $td.kind == "inductive" {
        let sp = (parse-inductive-stmt $stmt_block)
        if not $sp.ok {
          $refusals = ($refusals | append $sp.error)
        } else {
          if not (ctors-equal $sp.ctors $p.ctors) {
            $refusals = ($refusals | append $"inductive ($p.name) mismatch")
          }
        }
      } else {
        let sp = (parse-structure-stmt $stmt_block)
        if not $sp.ok {
          $refusals = ($refusals | append $sp.error)
        } else {
          if not (fields-equal $sp.fields $p.fields) {
            $refusals = ($refusals | append $"structure ($p.name) mismatch")
          }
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
      let sites = (find-code-site $spec_raw "theorem" $nm)
      if ($sites | length) != 1 {
        $refusals = ($refusals | append $"theorem ($nm) missing or duplicated in spec")
        continue
      }
      let site = ($sites | first)
      let flen = (($b | split chars) | length)
      if (chars-slice $spec_cs $site $flen) != $b {
        $refusals = ($refusals | append $"law statement mismatch: ($nm)")
        continue
      }
      let tok = (read-token-after-span $spec_raw ($site + $flen))
      if $tok.text != ":=" {
        $refusals = ($refusals | append $"law ($nm) not followed by :=")
      }
    } else if $k == "def" {
      let nm = (decl-name-from-head (($b | lines | first) | str trim) "def")
      let sites = (find-code-site $spec_raw "def" $nm)
      if ($sites | length) != 1 {
        $refusals = ($refusals | append $"frozen helper ($nm) missing or duplicated in spec")
        continue
      }
      let site = ($sites | first)
      let flen = (($b | split chars) | length)
      if (chars-slice $spec_cs $site $flen) != $b {
        $refusals = ($refusals | append $"helper mismatch: ($nm)")
        continue
      }
      let tok = (read-token-after-span $spec_raw ($site + $flen))
      if $tok.kind == "eof" { continue }
      if not ($tok.text in $TOP_AFTER_HELPER) and $tok.kind != "sym" {
        if $tok.text == "/-" { continue }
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