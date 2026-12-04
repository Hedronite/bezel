#!/usr/bin/env nu
# Compare committed statements.lean against product spec (lean-sync / R4).

const CMD = "lean-sync"

const BANNED = [
  "variable" "include" "omit" "notation" "macro" "macro_rules" "syntax"
  "sorry" "admit" "axiom" "native_decide" "attribute" "set_option" "mutual"
  "abbrev" "opaque" "section" "elab" "infix" "infixl" "infixr" "prefix" "postfix"
  "example" "instance"
]

const TOP_AFTER_HELPER = [
  "theorem" "def" "inductive" "structure" "namespace" "end" "private" "import" "open"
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

def chars-index-of [cs: list, start: int, needle: string] {
  let n = ($needle | split chars | length)
  let m = (chars-len $cs)
  if $n == 0 { return null }
  mut hits = []
  for i in $start..($m - $n) {
    if (chars-slice $cs $i $n) == $needle {
      $hits = ($hits | append $i)
    }
  }
  if ($hits | is-empty) { null } else { ($hits | first) }
}

# --- lexer: build a mask (comments -> spaces); refuse raw/guillemet ---
def lex-mask-chars [cs: list] {
  let n = (chars-len $cs)
  mut i = 0
  mut out = ""
  while $i < $n {
    let rest = (chars-rest $cs $i)
    if ($rest | str starts-with "r\"") or ($rest | str starts-with "r#") {
      return { ok: false, error: "raw string literal refused", mask: "" }
    }
    if ($rest | str starts-with "«") {
      return { ok: false, error: "guillemet identifier refused", mask: "" }
    }
    if ($rest | str starts-with "--") {
      while $i < $n and (chars-at $cs $i) != "\n" {
        $out = $out + " "
        $i = $i + 1
      }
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
          $out = $out + "  "
          $i = $i + 2
        } else {
          if ($r2 | str starts-with "-/") {
            $depth = $depth - 1
            $out = $out + "  "
            $i = $i + 2
          } else {
            $out = $out + " "
            $i = $i + 1
          }
        }
      }
      continue
    }
    let c = (chars-at $cs $i)
    if $c == "\"" {
      $out = $out + "\""
      $i = $i + 1
      mut esc = false
      while $i < $n {
        let ch = (chars-at $cs $i)
        $out = $out + $ch
        $i = $i + 1
        if $esc { $esc = false; continue }
        if $ch == "\\" { $esc = true; continue }
        if $ch == "\"" { break }
      }
      continue
    }
    if $c == "'" {
      $out = $out + "'"
      $i = $i + 1
      mut esc = false
      while $i < $n {
        let ch = (chars-at $cs $i)
        $out = $out + $ch
        $i = $i + 1
        if $esc { $esc = false; continue }
        if $ch == "\\" { $esc = true; continue }
        if $ch == "'" { break }
      }
      continue
    }
    $out = $out + $c
    $i = $i + 1
  }
  { ok: true, error: "", mask: $out }
}

def lex-mask [text: string] {
  lex-mask-chars ($text | split chars)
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
        } else {
          if ($r2 | str starts-with "-/") {
            $depth = $depth - 1
            $i = $i + 2
          } else {
            $i = $i + 1
          }
        }
      }
      continue
    }
    break
  }
  $i
}

def skip-ws-comments [text: string, pos: int] {
  skip-ws-comments-chars ($text | split chars) $pos
}

def read-token-chars [cs: list, pos: int] {
  let i = (skip-ws-comments-chars $cs $pos)
  let n = (chars-len $cs)
  if $i >= $n { return { pos: $i, token: "", kind: "eof" } }
  let rest = (chars-rest $cs $i)
  if ($rest | str starts-with "/-") {
    return { pos: $i, token: "/-", kind: "comment" }
  }
  if ($rest | str starts-with ":=") {
    return { pos: ($i + 2), token: ":=", kind: "sym" }
  }
  if ($rest | str starts-with "≠") or ($rest | str starts-with "→") or ($rest | str starts-with "←") {
    let ch = (chars-at $cs $i)
    return { pos: ($i + 1), token: $ch, kind: "sym" }
  }
  let m = ($rest | parse -r '^(?P<t>[A-Za-z][A-Za-z0-9_.]*)')
  if not ($m | is-empty) {
    let t = (($m | get 0) | get t)
    return { pos: ($i + (($t | split chars) | length)), token: $t, kind: "word" }
  }
  { pos: ($i + 1), token: (chars-at $cs $i), kind: "other" }
}

def read-token [text: string, pos: int] {
  read-token-chars ($text | split chars) $pos
}

def split-statement-blocks [text: string] {
  let normalized = ($text | str trim)
  if $normalized == "" { return [] }
  $normalized | split row "\n\n" | each {|b| $b | str trim } | where {|b| $b != "" }
}

def block-kind [block: string] {
  let head = (($block | lines | first | default "") | str trim)
  if ($head | str starts-with "inductive ") {
    "inductive"
  } else if ($head | str starts-with "structure ") {
    "structure"
  } else if ($head | str starts-with "def ") {
    "def"
  } else if ($head | str starts-with "theorem ") {
    "theorem"
  } else {
    "unknown"
  }
}

def decl-name-from-head [head: string, kw: string] {
  let rest = ($head | str substring (($kw | str length) + 1)..)
  ($rest | split row " " | first | default "")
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
  let raw = ($head | str replace -r '^inductive\s+' "" | str trim)
  mut norm_head = $raw
  if ($norm_head | str ends-with " where") {
    $norm_head = ($norm_head | str substring 0..(($norm_head | str length) - 6) | str trim)
  }
  if $norm_head != $name {
    return { ok: false, error: $"malformed inductive header: ($head)" }
  }
  mut ctors = []
  for line in ($lines | skip 1) {
    let l = ($line | str trim)
    if $l == "" { continue }
    if ($l | str starts-with "|") {
      if ($l | str contains "->") or ($l | str contains "→") {
        return { ok: false, error: $"arrow-style constructor refused: ($l)" }
      }
      let p = (parse-ctor-line $l)
      if not $p.ok { return $p }
      $ctors = ($ctors | append $p.ctor)
    } else {
      break
    }
  }
  { ok: true, name: $name, ctors: $ctors, error: "" }
}

def parse-structure-stmt [block: string] {
  let lines = ($block | lines)
  let head = ($lines | first | str trim)
  if ($head | str contains "(") { return { ok: false, error: "structure parameters refused" } }
  let name = (decl-name-from-head $head "structure")
  mut fields = []
  for line in ($lines | skip 1) {
    let l = ($line | str trim)
    if $l == "" { continue }
    if ($l | str contains ":") {
      let parts = ($l | split row ":")
      let fn = ($parts | first | str trim)
      let ft = ($parts | skip 1 | str join ":" | str trim)
      $fields = ($fields | append { name: $fn, type: $ft })
    } else { break }
  }
  { ok: true, name: $name, ctors: $fields, error: "" }
}

def parse-ctor-line [line: string] {
  let body = ($line | str trim | str substring 1.. | str trim)
  if $body == "" { return { ok: false, error: $"empty constructor: ($line)", ctor: null } }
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
  if ($t | str contains ":") {
    let parts = ($t | split row ":")
    let fn = ($parts | first | str trim)
    let ft = ($parts | skip 1 | str join ":" | str trim)
    { ok: true, field: { name: $fn, type: $ft } }
  } else {
    { ok: true, field: { name: "", type: $t } }
  }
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

def extract-spec-inductive [spec: string, name: string] {
  let sites = (find-code-site $spec "inductive" $name)
  if ($sites | length) != 1 {
    return { ok: false, error: $"spec inductive ($name) not found uniquely", ctors: [] }
  }
  let start = ($sites | first)
  let chunk = (chars-rest ($spec | split chars) $start)
  let lines = ($chunk | lines)
  let head = ($lines | first | str trim)
  if ($head | str contains "(") { return { ok: false, error: $"spec inductive ($name) has parameters" } }
  mut ctors = []
  mut active = true
  for line in ($lines | skip 1) {
    if not $active { continue }
    let l = ($line | str trim)
    if $l == "" { continue }
    if ($l | str starts-with "deriving") { $active = false; continue }
    if ($l | str starts-with "|") {
      if ($l | str contains "->") or ($l | str contains "→") {
        return { ok: false, error: $"arrow constructor in spec: ($l)" }
      }
      let p = (parse-ctor-line $l)
      if not $p.ok { return { ok: false, error: $p.error, ctors: [] } }
      $ctors = ($ctors | append $p.ctor)
    } else {
      $active = false
    }
  }
  { ok: true, error: "", ctors: $ctors }
}

def extract-spec-structure [spec: string, name: string] {
  let sites = (find-code-site $spec "structure" $name)
  if ($sites | length) != 1 {
    return { ok: false, error: $"spec structure ($name) not found uniquely", ctors: [] }
  }
  let chunk = (chars-rest ($spec | split chars) ($sites | first))
  mut fields = []
  mut active = true
  for line in ($chunk | lines | skip 1) {
    if not $active { continue }
    let l = ($line | str trim)
    if $l == "" { continue }
    if ($l | str contains ":") and not ($l | str starts-with "|") {
      let parts = ($l | split row ":")
      let fn = ($parts | first | str trim)
      let ft = ($parts | skip 1 | str join ":" | str trim)
      $fields = ($fields | append { name: $fn, type: $ft })
    } else {
      $active = false
    }
  }
  { ok: true, error: "", ctors: $fields }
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

def instance-allowed-on-line [line: string] {
  let m = ($line | str index-of "deriving")
  if $m < 0 { return false }
  let inst = ($line | str index-of "instance")
  if $inst < 0 { return false }
  $inst > $m
}

def check-banned [mask: string] {
  mut errs = []
  if ($mask | str contains '@[') {
    $errs = ($errs | append 'banned token: @[')
  }
  for line in ($mask | lines) {
    if ($line | str index-of "#") != null {
      let stripped = ($line | str trim)
      if ($stripped | str starts-with "#") or ($stripped | str contains " #") {
        if ($stripped | parse -r '#[a-zA-Z]' | is-not-empty) {
          $errs = ($errs | append "banned # command in spec")
        }
      }
    }
  }
  for w in $BANNED {
    let pat = ('(?m)(?<![A-Za-z0-9_.])(?i)(' + $w + ')(?![A-Za-z0-9_.])')
    if $w == "instance" {
      for line in ($mask | lines) {
        if (instance-allowed-on-line $line) { continue }
        if ($line =~ $pat) {
          $errs = ($errs | append $"banned token: ($w)")
        }
      }
    } else {
      if ($mask =~ $pat) {
        $errs = ($errs | append $"banned token: ($w)")
      }
    }
  }
  $errs | uniq
}

def check-imports-opens [mask: string, ns: string] {
  mut errs = []
  for line in ($mask | lines) {
    let l = ($line | str trim)
    if ($l | str starts-with "import ") {
      let mod = (($l | str substring 7..) | split row " " | first)
      if not (($mod | str starts-with "Lean.") or ($mod | str starts-with "Std.")) {
        $errs = ($errs | append $"import not allowed: ($mod)")
      }
    }
    if ($l | str starts-with "open ") {
      let tgt = (($l | str substring 5..) | split row " " | first)
      if $tgt != "Lean" and $tgt != $ns {
        $errs = ($errs | append $"open not allowed: ($tgt)")
      }
    }
  }
  $errs
}

def namespace-name [mask: string] {
  mut names = []
  for line in ($mask | lines) {
    let l = ($line | str trim)
    if ($l | str starts-with "namespace ") {
      $names = ($names | append (($l | str substring 10..) | split row " " | first))
    }
  }
  $names
}

def collect-decl-final-names [mask: string] {
  mut names = []
  for line in ($mask | lines) {
    let l = ($line | str trim)
    for kw in ["def" "theorem" "inductive" "structure"] {
      if ($l | str starts-with $"($kw) ") or ($l | str starts-with $"private ($kw) ") {
        let rest = if ($l | str starts-with "private ") {
          ($l | str substring 8..)
        } else { $l }
        let nm = (decl-name-from-head $rest $kw)
        let final = if ($nm | str contains ".") { ($nm | split row "." | last) } else { $nm }
        if $final != "" {
          $names = ($names | append { kind: $kw, name: $final, full: $nm })
        }
      }
    }
  }
  $names
}

def collect-spec-theorems-chars [cs: list] {
  mut out = []
  let n = (chars-len $cs)
  mut pos = 0
  while $pos < $n {
    let i = (skip-ws-comments-chars $cs $pos)
    let rest = (chars-rest $cs $i)
    if ($rest | str starts-with "private ") {
      let after = (skip-ws-comments-chars $cs ($i + 8))
      let t = (read-token-chars $cs $after)
      if $t.token == "theorem" {
        let t2 = (read-token-chars $cs $t.pos)
        if $t2.kind == "word" {
          $out = ($out | append { name: $t2.token, private: true, pos: $after })
        }
        $pos = $t2.pos
        continue
      }
    }
    let t = (read-token-chars $cs $i)
    if $t.token == "theorem" {
      let t2 = (read-token-chars $cs $t.pos)
      if $t2.kind == "word" {
        $out = ($out | append { name: $t2.token, private: false, pos: $i })
        $pos = $t2.pos
        continue
      }
    }
    if $t.kind == "eof" { break }
    $pos = if $t.pos > $i { $t.pos } else { $i + 1 }
  }
  $out
}

def main [statements_path: string, spec_path: string] {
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

  let spec_cs = ($spec_raw | split chars)
  let spec_lex = (lex-mask-chars $spec_cs)
  if not $spec_lex.ok { refuse [$spec_lex.error] }
  let mask = $spec_lex.mask

  mut refusals = []
  $refusals = ($refusals | append (check-banned $mask))

  let nss = (namespace-name $mask)
  if ($nss | length) > 1 {
    $refusals = ($refusals | append "at most one namespace allowed")
  }
  let ns = ($nss | first | default "")
  $refusals = ($refusals | append (check-imports-opens $mask $ns))

  let decls = (collect-decl-final-names $mask)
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

  let spec_thms = (collect-spec-theorems-chars $spec_cs)
  for th in $spec_thms {
    if not $th.private and not ($th.name in $law_names) {
      $refusals = ($refusals | append $"unlisted theorem in spec: ($th.name)")
    }
  }

  for b in $blocks {
    let k = (block-kind $b)
    if $k == "unknown" {
      $refusals = ($refusals | append "unknown statement block kind")
      continue
    }
    if $k == "inductive" {
      let p = (parse-inductive-stmt $b)
      if not $p.ok { $refusals = ($refusals | append $p.error); continue }
      let sp = (extract-spec-inductive $spec_raw $p.name)
      if not $sp.ok { $refusals = ($refusals | append $sp.error); continue }
      if not (ctors-equal $p.ctors $sp.ctors) {
        $refusals = ($refusals | append $"inductive ($p.name) mismatch")
      }
    } else if $k == "structure" {
      let p = (parse-structure-stmt $b)
      if not $p.ok { $refusals = ($refusals | append $p.error); continue }
      let sp = (extract-spec-structure $spec_raw $p.name)
      if not $sp.ok { $refusals = ($refusals | append $sp.error); continue }
      if not (ctors-equal $p.ctors $sp.ctors) {
        $refusals = ($refusals | append $"structure ($p.name) mismatch")
      }
    } else if $k == "theorem" {
      let nm = (decl-name-from-head (($b | lines | first) | str trim) "theorem")
      let sites = (find-code-site-chars $spec_cs "theorem" $nm)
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
      let tok = (read-token-chars $spec_cs ($site + $flen))
      if $tok.token != ":=" {
        $refusals = ($refusals | append $"law ($nm) not followed by :=")
      }
    } else if $k == "def" {
      let nm = (decl-name-from-head (($b | lines | first) | str trim) "def")
      let sites = (find-code-site-chars $spec_cs "def" $nm)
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
      let tok = (read-token-chars $spec_cs ($site + $flen))
      if $tok.kind == "eof" { continue }
      if $tok.token == "/-" { continue }
      if not ($tok.token in $TOP_AFTER_HELPER) {
        $refusals = ($refusals | append $"helper ($nm) not closed before ($tok.token)")
      }
    }
  }

  $refusals = ($refusals | uniq)
  if not ($refusals | is-empty) {
    refuse $refusals
  }
  succeed
}