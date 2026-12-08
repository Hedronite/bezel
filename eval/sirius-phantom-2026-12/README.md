# Sirius × Phantom Stage A Deterministic Evaluation (2026-12)

Track 2 deterministic ($0 model cost) evaluation harness comparing four arms across pinned Rust, Go, and TypeScript repositories:

1. **`rg`** — lexical ripgrep baseline (`claimed_exact: false`; definition line excluded since `rg` is raw text search)
2. **`phantom`** — `fract impact --depth 1 --json` + `fract callers --max-tokens 100000 --json` (cold index+query and warm query recorded separately; graded verbatim with no post-filtering)
3. **`sirius`** — `sirius impact --strict-provenance --budget 100000` (cold `--no-daemon`; plus warm daemon for Rust and TypeScript (`v0.3.3+`); graded verbatim with no post-filtering)
4. **`hybrid`** — Phantom fast pass escalating to Sirius if and only if `!claimed_exact` (`!intra_repo_exact`, `parse_skipped_files > 0`, truncated, or error)

## Locked Scoring & Calibration Rules

- **Canonical match key:** unique `(workspace_rel_file, line)` reference sites.
- **TypeScript oracle convention (`ts_oracle.mjs`):** generated via the target repository's own `node_modules/typescript` LanguageService (`findReferences`), **excluding** `import` declarations and definitions, and **including** barrel re-export statements (`export { sym } from ...`) because renaming or deleting an exported symbol breaks barrel re-exports just like Rust `pub use`.
- **Verbatim structured grading:** `phantom` and `sirius` outputs are graded verbatim without stripping definition lines in the runner.
- **`claimed_exact`:**
  - `rg`: always `false`
  - `phantom`: `ok && intra_repo_exact == true && parse_skipped_files == 0 && !truncated` (falls back to `exact` on pre-`#88` binaries)
  - `sirius`: `ok && provenance in ["lsp_resolved", "compiler_verified"] && shown_references >= total_references`
  - `hybrid`: authoritative arm (`phantom` if not escalated; `sirius` if escalated)
- **`abstained`:**
  - `phantom`: `intra_repo_exact == false` (falls back to `exact` on pre-`#88` binaries; or error/truncated)
  - `sirius`: `code == "workspace_unresolved"` uniformly across Rust, Go, and TypeScript (`v0.3.2+`)
  - `hybrid`: if `phantom` escalates and `sirius` abstains, records `escalated: true, claimed_exact: false, abstained: true, false_confidence: false`
- **`false_confidence`:** `claimed_exact && !exact_set_pass` (`fp > 0 || fn > 0`, or nonzero exit / timeout).
- **Bucket 3 (`broken_tree`):** executed inside a disposable `git worktree` (leaving pinned checkouts untouched) and tagged `"expected_mode": "exact_or_abstain"` so honest abstention scores `safe_abstention: true, false_confidence: false`.
- **Full denominator:** timeouts and errors remain in all reported rates.

## Preflight & Pre-Stage-B Upgrades Documented Candidly

Before locking receipts, preflight runs and the Stage A baseline (`results-baseline-v0.3.2-6e9750ce.jsonl`) drove concrete improvements in both tools:
- **Sirius (`v0.3.0 → v0.3.1 → v0.3.2 → v0.3.3`):** TS 5.9.3 bump, root solution-style `tsconfig.json` `impact` expansion, bare `extends` package resolution + string shorthand (`"exports": "./tsconfig.json"`), `pathsBasePath` preservation (`0/93 → 93/93`), cross-program self-definition deduplication in multi-tsconfig monorepos, Go `broken_tree` promotion to `code: "workspace_unresolved"`, and in `v0.3.3` cold AST alias-closure pruning + warm per-user Unix-socket TS daemon (`dist/bin.js`, cutting TS p95 from `20.8 s` to `4.1 s` cold / `764 ms` warm).
- **Phantom (`v0.1.0 → #80 / 6e9750ce → #88 / eb1d00e4`, `v0.2.0`, extractor 22):** `../` parent-directory import folding, type-wrapped `const` arrow/function unwrapping (`as`/`satisfies`/`<T>`/parens), nested-callable caller placement in factory closures (`2.2×–5.8×` TS call-edge increase), and in `#88` additive `intra_repo_exact: bool`, static optional-chaining (`a?.b()`), split `__ts_dynamic_global__` vs scoped `__ts_dynamic_computed__`, and non-callable target `ValueReference` guard (lifting escalation specificity `0/7 → 3/7` and `hybrid warm` to `11/12` exact pass at `347 ms` p50 / `900 ms` p95 with `0/81` FCR).

## Files

- `schema.json` — JSON Schema for every line in `results.jsonl`
- `tasks.json` — frozen 12-case, 3-language corpus (Rust, Go, TypeScript; Buckets 1–3)
- `ts_oracle.mjs` — independent standalone TypeScript compiler-API oracle
- `generate_draft_tasks.py` — reproducible generator for `tasks.json` from base Rust/Go keys + `ts_oracle.mjs`
- `run_stage_a.py` — zero-dependency Python 3 runner
- `summarize.py` — Markdown table + FCR / Honest-Abstention / Escalation Calibration aggregator
- `results-baseline-v0.3.2-6e9750ce.jsonl` — archived Stage A baseline receipts (`Sirius v0.3.2 × Phantom 6e9750ce`, `74` rows)
- `results.jsonl` — combined post-upgrade Stage A receipts (`Sirius v0.3.3 × Phantom eb1d00e4`, `81` rows)
- `RESULTS.md` — generated Markdown summary of `results.jsonl`

## Usage

```bash
python3 run_stage_a.py \
  --tasks tasks.json \
  --repos-dir /path/to/pinned/repos \
  --out results.jsonl

python3 summarize.py results.jsonl
```
