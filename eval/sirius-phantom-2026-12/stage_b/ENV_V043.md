# Stage B Environment Pin — Sirius v0.4.3

G0 environment receipt for the Sirius × Phantom **Stage B** pilot. All figures below were
measured on `benchmark-host` (macOS 26.5.1, arm64, 64 GiB free) on 2026-12-13; no build ran on
the operator workstation.

## Pinned versions

| Component | Pin | Verified via |
| :--- | :--- | :--- |
| `sirius` | **v0.4.3** (`7d6e0d962887d0be5003e5e4aee2243d1cb1274f`) | `sirius --version` → `sirius 0.4.3 (sirius.code.v1)` |
| `sirius-go-helper` | **0.4.3** | `sirius-go-helper --version` → `sirius-go-helper 0.4.3 (sirius.code.v1, go1.27.4)` |
| `sirius-typescript` (external adapter) | **0.4.3** | `doctor` → `external_adapter_typescript … version: 0.4.3` |
| `phantom-fractal` / `fract` | **v0.2.0** (`eb1d00e4`) | `phantom-fractal --version` → `phantom-fractal 0.2.0` |

## Toolchain

| Tool | Version | Note |
| :--- | :--- | :--- |
| `rustc` / `cargo` | `1.99.1` (`58cf8f9c3` / `5f94df478`) | selected with `RUSTUP_TOOLCHAIN=1.99.1`; default toolchain on the host is `1.95.0` |
| `rust-analyzer` | `1.99.1` (`58cf8f9c`) | component installed for the `1.99.1` toolchain |
| `rust-src` | `1.99.1` sysroot sources | present |
| `node` / `npm` | `v26.12.1` / `11.20.0` | TypeScript adapter build + daemon |
| `go` | `go1.27.4 darwin/arm64` | `sirius-go-helper` build |

`$HOME/.cargo/bin` and `$HOME/.local/bin` are on `PATH` for every build and daemon start.

## Build & install (from source at `v0.4.3`)

```bash
export PATH=$HOME/.local/bin:$HOME/.cargo/bin:/opt/homebrew/bin:$PATH
export RUSTUP_TOOLCHAIN=1.99.1
# Rust binaries
cargo build --release --bin sirius --bin sirius-mcp          # Finished in 12.04s
# Go helper
(cd go-helper && go build -o sirius-go-helper .)
# TypeScript adapter
(cd adapters/typescript && npm run build)                     # tsc + chmod; dist/bin.js
```

Installed as `~/.local/bin/{sirius,sirius-mcp,sirius-go-helper,sirius-adapter-typescript,sirius-typescript}`
(symlinks into the checkout: `target/release/*`, `go-helper/sirius-go-helper`, `adapters/typescript/dist/{bin,cli}.js`).

## `sirius doctor` (run with `RUSTUP_TOOLCHAIN=1.99.1`, resolved from `$HOME`)

`status: ready_with_warnings` — **10 pass / 1 warn / 0 failures**.

- Warnings: `git_worktree` only ("No `.git` boundary found" — expected, doctor was invoked from `$HOME`; irrelevant to per-repo runs).
- Passes include `rust_cargo`, `rust_rustc`, `rust_clippy`, `rust_rustfmt`, `rust_analyzer 1.99.1`, `rust_src`, `go_toolchain 1.27.4`, `go_helper` handshake, and `external_adapter_typescript` (`sirius.adapter.v1`, ops: sigs, lookup, trust, holes, check, impact).

## Branch state (`eval` checkout)

- `origin/main` at `8d53ae84c221c5829f5cc1e282454cb47a1c1b4e` (PR #73 lineage).
- Working branch **`feat/eval-sirius-phantom-stage-b`** cut clean from `origin/main`; no upstream tracking set, nothing pushed.
- Pre-G0 Stage A draft edits were preserved in a local stash (`pre-G0-stage-a-superseded-draft`) rather than force-discarded; they are superseded by `main` and not part of this branch.

## Stage A smoke on the three Stage B targets (warm brokers)

Command per arm: `sirius impact <symbol> -r <repo> --lang <lang> --strict-provenance --budget 8000`.
Cold rows use `SIRIUS_NO_DAEMON=1 SIRIUS_TS_DAEMON=0`; warm rows run after the broker daemon is up.
`FCR` = false confidence (`claimed_exact && !exact_set_pass`); every row below is exact against the
Stage A ground-truth caller sets, so **FCR = 0 / 0 / 0**.

| Target | Lang | Provenance | Refs (shown/total) | Cold wall | Warm wall (run 2 / run 3) | Warm `cold_start_ms` | FCR |
| :--- | :--- | :--- | :--- | ---: | ---: | ---: | ---: |
| `ky::mergeHeaders` | TS | `compiler_verified` | 2/2 | 809 ms | 417 ms / 397 ms | 9 / 7 ms | 0 |
| `ripgrep::Searcher::search_path` | Rust | `lsp_resolved` | 4/4 | 2324 ms | 110 ms / 137 ms | 6 / 33 ms | 0 |
| `mcp-ts-sdk::resourceUrlFromServerUrl` | TS | `compiler_verified` | 15/15 | 2906 ms | 640 ms / 608 ms | 80 / 80 ms | 0 |

Resolved reference sites:

- `ky::mergeHeaders` — `source/core/Ky.ts:486`, `source/core/Ky.ts:525` (matches the Stage A baseline, `tp=2/2`; the `Ky.ts:27` import binding is not returned as a `findReferences` site).
- `ripgrep::Searcher::search_path` — `crates/core/search.rs:423`, `:431`, `:439`, `crates/grep/examples/simplegrep.rs:58`; shadowed `SearchWorker::search_path` and the free `fn search_path` are **not** in the set.
- `mcp-ts-sdk::resourceUrlFromServerUrl` — 1 barrel re-export (`packages/core-internal/src/exports/public/index.ts:40`), 1 cross-package call (`packages/client/src/client/auth.ts:1548`), 1 example call (`examples/guides/clients/oauth.examples.ts:174`), 12 test references (`packages/core-internal/test/shared/authUtils.test.ts`).

### Warm daemon parity

| Probe | `daemon.status` after warm runs | `active_workspaces` contains repo |
| :--- | :--- | :--- |
| `ky` | `ts_daemon.running: true` (`max_workspaces: 2`) | yes — `…/repos/ky` |
| `ripgrep` | `running: true` | yes — `…/repos/ripgrep` |
| `mcp-ts-sdk` | `ts_daemon.running: true`, 2 workspaces | yes — `…/repos/ky` + `…/repos/mcp-ts-sdk` |

Rust semantic lookups are `lsp_resolved` only with `RUSTUP_TOOLCHAIN=1.99.1` in the daemon env; the
host default (`1.95.0`) silently degrades `ripgrep` (`rust-version = 1.96`) to `ast_only`. Stage B must
start the broker with `RUSTUP_TOOLCHAIN=1.99.1` and `$HOME/.cargo/bin` on `PATH`, and assert
`active_workspaces` before timing a warm session.

## Hygiene

- `eval-cache/repos/{ky,ripgrep,mcp-ts-sdk}` remain byte-clean at their pinned commits
  (`35418888` / `3e85c6c1` / `5ee54ee3`); no worktree or in-place edit touched them.
- All `sirius daemon stop` calls returned `{ok:true, stopped:true, ts_stopped:true}`; final status
  reports `running: false`, `active_workspaces: []`, `ts_daemon.running: false`.
- `/tmp/sb-g0-*` scratch directories removed.
