# Changelog

## Unreleased

- **Bridle repairs (`bezel-bridle` 0.2.1, PRs #51–#53).** A stdlib-only RFC 8259 structural JSON parser replaces harness key-scan parsing; hook events read `toolName` only at the top level and take `command` / `path` from `toolInput`. Read-class tools (`Read`, `read_file`, `View`, `view_file`) map to class `read`; `normalize_path` and `is_secret_path` enforce secret-path law (`.env` and `.env.*` case-folded, keys and pem materials, `.aws/credentials`, traversal-normalized forms). With no judge key, safe reads defer on law alone under active `JEV_MODE` or `JEV_PERMISSION_MODE`; secret-path reads and writes deny with `detail=secret_path`; shell and non-secret writes still escalate with `detail=missing_key`. `tests/bridle_repairs.rs` adds the adversarial and empty-judge boundary suite; optional `#[cfg(kani)]` harnesses live in `json.rs` and `policy.rs`. Live transport stays off (`LIVE_ON = false`); shadow remains the default; policy ids and crate version are unchanged.
- **Phantom skill, W17.** Re-copied byte for byte from Phantom `main` at `ddf22aca`. The skill covers Go trees as well as Rust: Go names use `.` (`pkg.Func`, `Type.Method`, `import/path.Func`, `file.go::Type.Method`) and Go displays read back as given. It asks for one `phantomq` command per shell call, trusts a `path` reply only when `found` is true and `confidence` is at least 0.5, and says that `index` cannot clear `meta.stale_cause`. `help` carries the same rules. `phantom.nu` is now mode 755, as in Phantom.
- **`tops-verify`, Go trees.** Step 1 (`phantomq diff-impact`) now covers Rust and Go trees, with the `.` forms of Go names; only a TypeScript tree skips it. The gate table is unchanged (`cargo-tops gate`, `gotops gate`, `webtops gate`), and the recipe stays outside `phantom.nu`.
- **Lapis skill: no value reaches `lapis` as a flag.** `lapis.nu` now puts `--` before every positional value (the `search` query, the `list` prefix, and the `read`, `neighbors`, `resolve` and `reindex` argument) and attaches the `--domain` and `--vault` values as `--name=value`. A value that starts with `-`, such as `--all` or `--lattice=URL`, is now only ever a value: before, `reindex -- --all` rebuilt the whole index and `list --prefix "--lattice=URL"` sent the request to that URL. Subcommands, options and envelopes are unchanged. `scripts/check-skill-cli.sh` compares the whole argv of each such call against a fake `lapis`.
- **Phantom skill, W16.** Re-copied byte for byte from Phantom `main` at `ee8a28b7`. Names may use a workspace crate's own name (`<crate>::item`) or `path:line` of a definition (fresh index only). A `--limit` above 100 is cut to 100 and the reply says so (`meta.limit`, `data.truncated`). A miss is never guessed at: it may carry `did_you_mean` and a copyable `retry`. `help` carries the name forms, the limit cap, the miss rule and the trust rule. `scripts/check-skill-cli.sh` covers each.
- **Lapis skill, synced.** Adds `reindex` (the index only, never a note), `search --mode` (default `bm25`) with snippets, `read --section` and `--max-bytes`, `status --brief`, paging on `list`, and a vault-root check for absolute paths. `recent` reads Lapis 0.4.2's column and row lists. **Breaking:** lapis now prints `{ ok, command, data, meta? }` or `{ ok: false, command, error: { kind, message, exit } }`, not the envelope Facet and Geode print. A write command or a missing `lapis` binary now fails with a Nushell error instead of an envelope, and values that start with `-` are no longer refused by the script.
- **`tops-verify` recipe.** A `SKILL.md` that composes `phantomq diff-impact`, a focused edit, and a TOPS gate (`cargo-tops gate`, `gotops gate`, `webtops gate`), outside `phantom.nu`. `scripts/check-skill-copies.sh` now requires the lapis files and the recipe in every tree.
- **Phantom skill.** `.agents/skills/phantom` is Phantom's code-graph skill, a byte copy of Phantom `main`, and `scripts/sync-skills` copies it into the three harness directories. `scripts/check-skill-copies.sh` covers it. `scripts/check-skill-cli.sh` runs it against a fake `phantom-fractal` that records its argv, with no real binary: no read sends `index`, `index` takes one path and no flag, and SKILL.md says where `index` writes. An agent may run `index` whenever the index is missing or stale; it writes only to Phantom's own data directory, never to the repository. The skill keeps Phantom's own envelope.
- **omp overlay.** `bezel` and `bezel-pinned` install `share/bezel/omp-overlay.yml`, which sets `tools.outputMaxColumns: 8192` and nothing else, so one-line JSON skill replies are not cut at omp's 768-byte default. `bezel-omp` passes it as `--config` ahead of the caller's arguments; a caller's own `--config` still wins. `BEZEL_OMP_OVERLAY=0` passes no overlay. `scripts/check-omp-overlay.sh` checks the default, the opt-out, and the argument order against a fake `omp`.
- **Rust router.** `jev-router` is the `bezel-bridle` binary for every argument, and the package build refuses any JavaScript. The ten `.mjs` files are removed; their assertions are the crate's 64 unit tests in `src/oracle.rs` plus all 36 `tests/oracle_*.rs` integration tests, 100 tests total. Both the Nix check `jev-router-unit` and the `jev-router` package build now run all 100. Stale JavaScript prototype references in crate comments and `.agents/skills/laws/SKILL.md` point at the removed prototype (`57352ac^`). `grok-build-jev` `smoke` and `config` come from the crate.
- **Live transport.** The only live command is `facet request run --environment typesafe --no-record`, built in `cli.rs`. It is compiled off (`LIVE_ON = false`): verdicts are computed offline, and no TypeSafe SDK is linked.
- **Read-only skills.** Lapis (before the sync above), Facet, and Geode skills ship in `.agents/skills`, each a `SKILL.md` plus a Nushell body over the tool's JSON CLI. Skill plus CLI is the default; MCP stays supported.
- **Harness skill copies.** Home Manager copies each skill directory, as regular files, into `~/.agents/skills`, `~/.claude/skills`, `~/.grok/skills`, and `~/.cursor/skills`. A drifted file or a symlink stops the install unless `--force` is passed, which keeps the file's mode.
- **Nickel and `goal-pack`.** Nickel is pinned beside Nushell from the same nixpkgs lock. `goal-pack` renders a goal pack from one Nickel intent, and its contracts judge the pack before any write. The materializer and law are hardened: `--force` refuses after `awaiting-approval` (`PACK_LOCKED`); non-generated `schema/<slug>/` entries are refused (`PATH_UNSAFE`); `flat` and `nested` layouts are supported; `STEP_ID_INVALID` enforces `^G[0-9]+[a-z]?$`; live `--facts` rendering fills seats with `FACTS_INVALID` fence safety; and staging happens outside the vault with rollback on failure.
- **Antigravity.** `programs.bezel.antigravity.enable` (default off) registers `~/.agents/skills` in `~/.gemini/config/skills.json`.
- **Private-name guard.** `scripts/check-private-hashes.sh` scans a tree against an adopter's own salted hash list and never prints the names. It is opt-in.
- **Platforms.** `x86_64-darwin` is dropped.
- **Docs.** The README, `docs/`, and the crate README describe the Rust router and the off live transport. `LICENSE` and `AGENTS.md` are added. The orphaned `packages/jev-router/package*.json` and the unused `templates/` are removed.
- The policy ids and the nixpkgs pin are unchanged. No tag.

## 0.2.1

Compatible patch. `v0.2.0` is not moved.

- `scripts/bend-gate.sh` runs `bend` on the shipped proof and exits non-zero when a law name is missing.
- The Rust public API is unchanged.

## 0.2.0

Breaking on 0.x, per Cargo's rule. `0.1.0` is unchanged on crates.io and the git tag `v0.1.0` is not moved.

- `deterministic_flags` treats key, pem, and credentials paths as secrets, not only `.env`.
- `write_from_flags` reports `writer_parent` when flags are present.
- Hook, calls, and permission surfaces match the JavaScript oracle.
- `LAWS.bend` and `PROOF.bend` ship with the pack. Bend is not the hook.
- `bezel-bridle --version` prints `bezel-bridle 0.2.0`.

## 0.1.0

Name reservation. Code-deny flags, the `0.4` write-concern bar, and an empty check that never approves.
