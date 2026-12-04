#!/usr/bin/env bash
# The lean_spec judge. See SKILL.md.
#
#   judge.sh FROZEN.lean SPEC.lean DATA.judge.json CORPUS.json
#   judge.sh --write OUT.json FROZEN.lean SPEC.lean DATA.judge.json
#
# Needs `lean` on PATH (or LEAN=/path/to/lean) and perl for the time limit
# (JUDGE_TIMEOUT seconds per step, default 600). Writes only in its own mktemp
# directories, and OUT.json with --write.
# A pass is exit 0 with a last line of JUDGE_OK (JUDGE_WROTE with --write).
#
# Writer code runs while its module is compiled and can find and edit this file.
# So the script copies itself to a private directory first, bash reads the whole
# of `main` before running any of it, and the last line exits without reading on.

usage() {
  echo "usage: judge.sh FROZEN.lean SPEC.lean DATA.json CORPUS.json" >&2
  echo "       judge.sh --write OUT.json FROZEN.lean SPEC.lean DATA.json" >&2
  exit 2
}

refuse() {
  echo "REFUSE $1: $2"
  exit 1
}

sha() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}

limited() {
  perl -e 'alarm shift; exec @ARGV or exit 127' "$limit" "$@"
}

main() {
  set -euo pipefail
  if [ "${1:-}" != --private ]; then
    here="$(cd "$(dirname "$0")" && pwd)"
    private="$(mktemp -d)"
    cp "$here/judge.sh" "$here/Judge.lean" "$private/"
    exec bash "$private/judge.sh" --private "$here" "$private" "$@"
  fi
  orig="$2" P="$3"
  shift 3
  B="" R=""
  trap 'rm -rf "$P" ${B:+"$B"} ${R:+"$R"}' EXIT

  mode=check out="" corpus=""
  if [ "${1:-}" = --write ]; then
    mode=write
    [ $# -eq 5 ] || usage
    out="$2" frozen="$3" spec="$4" data="$5"
  else
    [ $# -eq 4 ] || usage
    frozen="$1" spec="$2" data="$3" corpus="$4"
  fi
  limit="${JUDGE_TIMEOUT:-600}"
  case "$limit" in '' | *[!0-9]* | 0) echo "judge: JUDGE_TIMEOUT must be a positive integer" >&2; exit 2 ;; esac
  lean="${LEAN:-lean}"
  unset LEAN_PATH LEAN_SRC_PATH
  for f in "$frozen" "$spec" "$data"; do
    [ -f "$f" ] || { echo "judge: no such file: $f" >&2; exit 2; }
  done
  module="$(basename "$frozen" .lean)"
  [[ "$module" =~ ^[A-Za-z_][A-Za-z0-9_]*_frozen$ ]] \
    || refuse FROZEN_BAD "the frozen file must be named <stem>_frozen.lean"

  # Snapshot every input before any writer code is elaborated.
  B="$(mktemp -d)"
  mkdir "$P/src" "$P/fa" "$B/src" "$B/dep" "$B/out"
  cp "$frozen" "$P/src/$module.lean"
  cp "$data" "$P/src/data.json"
  inputs=("$frozen" "$spec" "$data" "$orig/judge.sh" "$orig/Judge.lean" "$P/judge.sh" "$P/Judge.lean"
    "$P/src/$module.lean" "$P/src/data.json")
  if [ "$mode" = check ]; then
    [ -f "$corpus" ] || refuse CORPUS_MISSING "$corpus (generate a first corpus with --write)"
    cp "$corpus" "$P/src/corpus.json"
    inputs+=("$corpus" "$P/src/corpus.json")
  fi
  before="$(sha "${inputs[@]}")"

  build_frozen "$P/fa"
  cp "$P/fa/$module.olean" "$B/dep/"
  cp "$spec" "$B/src/Writer.lean"

  rc=0
  (cd "$B/src" && LEAN_PATH="$B/dep" limited "$lean" -R "$B/src" -o "$B/out/Writer.olean" Writer.lean) >"$P/log" 2>&1 || rc=$?

  [ "$(sha "${inputs[@]}" 2>/dev/null)" = "$before" ] \
    || refuse SOURCE_TAMPERED "an input changed while the writer module was built"
  if [ "$rc" -ne 0 ]; then
    { grep -m3 -A4 'error' "$P/log" || head -n 5 "$P/log"; } | sed 's/^/  | /'
    [ "$rc" -ne 142 ] || refuse JUDGE_TIMEOUT "writer module not built in $limit s"
    refuse WRITER_COMPILE_FAILED "lean exit $rc"
  fi
  if [ ! -f "$B/out/Writer.olean" ] || [ -L "$B/out/Writer.olean" ]; then
    refuse WRITER_NO_OLEAN "lean exit 0 but no regular Writer.olean"
  fi
  extra="$(cd "$B/out" && find . -mindepth 1 ! -path ./Writer.olean)"
  [ -z "$extra" ] || refuse EXTRA_OUTPUT "$(printf '%s' "$extra" | tr '\n' ' ')"

  # Rebuild frozen from the snapshot and take only the one writer file, into
  # directories that did not exist while writer code was running.
  R="$(mktemp -d)"
  mkdir "$R/fb" "$R/w"
  build_frozen "$R/fb"
  cp "$B/out/Writer.olean" "$R/w/Writer.olean"

  rc=0
  (cd "$R" && limited "$lean" --run "$P/Judge.lean" "$R/fb" "$R/w/Writer.olean" "$module" \
    "$P/src/data.json" "$R/corpus.json" "$R/pin") >"$R/verdict" 2>&1 || rc=$?
  cat "$R/verdict"
  # Exit status alone is not a pass.
  if [ "$rc" -ne 0 ]; then
    [ "$rc" -ne 142 ] || refuse JUDGE_TIMEOUT "no verdict in $limit s"
    grep -q '^REFUSE ' "$R/verdict" || refuse JUDGE_CRASHED "exit $rc"
    exit 1
  fi
  [ "$(tail -n 1 "$R/verdict")" = SEMANTIC_OK ] || refuse JUDGE_NO_VERDICT "exit 0 without SEMANTIC_OK"

  # The corpus belongs to the pack: its pin and the committed file, not the writer.
  computed="$(sha <"$R/corpus.json" | cut -c1-64)"
  echo "NOTE corpus $(wc -c <"$R/corpus.json" | tr -d ' ') bytes sha256 $computed"
  if [ "$mode" = write ]; then
    cp "$R/corpus.json" "$out"
    echo JUDGE_WROTE
    exit 0
  fi
  pin="$(cat "$R/pin")"
  [ -n "$pin" ] || refuse CORPUS_UNPINNED "the data file has no corpus_sha256"
  [ "$computed" = "$pin" ] || refuse CORPUS_PIN_MISMATCH "computed $computed, pinned $pin"
  cmp -s "$R/corpus.json" "$P/src/corpus.json" || refuse CORPUS_DRIFT "$corpus differs from the computed corpus"
  echo JUDGE_OK
  exit 0
}

build_frozen() {
  limited "$lean" -R "$P/src" -o "$1/$module.olean" -i "$1/$module.ilean" "$P/src/$module.lean" >"$P/log" 2>&1 || {
    sed 's/^/  | /' "$P/log" | head -n 20
    refuse FROZEN_BAD "the frozen module does not compile"
  }
}

main "$@"; exit
