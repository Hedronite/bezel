# Stage B — Sirius × Phantom live-agent pilot

Milestone 3 of the Sirius × Phantom evaluation: a 3-task, 4-arm, 3-replicate pilot
run by a **live language model** (`--backend openai-compat`, free models only),
graded by deterministic verifiers and diff audits.

Pinned environment: **Sirius v0.4.3** (`7d6e0d96`, `sirius-typescript@0.4.3`,
`sirius-go-helper 0.4.3`) alongside **Phantom v0.2.0** (`eb1d00e4`). The G0 receipt
lives in [`ENV_V043.md`](./ENV_V043.md).

## The pilot

| Task | Repo @ commit | Rename | Bucket |
| :--- | :--- | :--- | :--- |
| `b-ts-ky-merge-headers` | `sindresorhus/ky` @ `35418888` | `mergeHeaders` → `mergeKyHeaders` | clean direct, TS fast path |
| `b-rust-ripgrep-search-path` | `BurntSushi/ripgrep` @ `3e85c6c1` | `Searcher::search_path` → `search_file_path` | semantic wall, Rust + warm RA |
| `b-ts-mcp-resource-url` | `modelcontextprotocol/typescript-sdk` @ `5ee54ee3` | `resourceUrlFromServerUrl` → `toOAuthResourceUrl` | semantic wall, TS monorepo + warm TS daemon |

Every task is a surgical rename anchored to the Stage A ground-truth caller sets.
The ripgrep task carries two **shadowed** symbols that share the name and must not
be touched; the `ky` task must also update an import binding; the MCP task must
leave `docs/` alone.

## Four isolated arms

| Arm | Extra tools | Isolation |
| :--- | :--- | :--- |
| `rg` | — (base tools only) | no `fract`, no `sirius` on `PATH` |
| `phantom` | `phantom_where`, `phantom_impact`, `phantom_callers` | `fract` only |
| `sirius` | `sirius_sigs`, `sirius_lookup`, `sirius_impact`, `sirius_check` | `sirius` only, warm broker preflight |
| `hybrid` | `hybrid_impact`, `sirius_check` | Phantom fast pass, Sirius only when escalation is warranted |

Base tools (`read_file`, `list_files`, `edit_file`, `rg_search`, `run_verify`) are
shared and confined to the disposable worktree. There is no arbitrary shell tool.

Isolation is enforced twice: the request's tool schema lists only that arm's tools,
and each session gets a private `PATH` directory where only the arm's binaries are
symlinked in. Each call is checked against the allowlist; an out-of-arm call is
refused and counted as a `cross_arm_violation`.

## Grading

A session passes only when **all** hold:

1. the pinned verifier command sequence exits `0`,
2. no expected caller site is missed (diff audit `site_match` / `pattern_absent`),
3. no unintended edit to a shadowed symbol or out-of-scope file (`site_match`, `files_only`, `paths_untouched`),
4. `cross_arm_violations == 0`.

That is the frozen SPEC's `ONLY if` list, so `termination_reason` is reported
alongside the verdict rather than folded into it: a tree that is correct at the
turn or wall cap still passes, with `claimed_exact: false`. Generated tool
artifacts such as `sirius check`'s `.sirius-artifacts/` are never counted as
edits.

`claimed_exact` means the agent finished with a final answer after editing files.
`false_confidence` (FCR) = `claimed_exact && !pass` — the Stage A definition,
carried over so a confident wrong answer is visible rather than hidden.

Each receipt also records `tool_stdout_bytes` (total UTF-8 bytes of tool result
payloads fed back into the message stream) and `arm_order_index` (the arm's
0–3 execution slot in a deterministic per-(task, replicate) shuffle, so arm
order is not confounded with warm caches).

Prompts are arm-neutral: the target is given as a bare/qualified symbol name plus
its defining `path:line`. The hybrid arm resolves that location through Phantom
before escalating, because Sirius accepts `path:line` but not `file.ts::Name`.

## Files

| File | Purpose |
| :--- | :--- |
| `tasks_stage_b.json` | Frozen 3-task corpus: pins, symbols, verifier commands, diff audits |
| `schema_stage_b.json` | JSON Schema for every line of `results_stage_b.jsonl` |
| `verify_stage_b.py` | Deterministic verifier: audit first, then the pinned commands |
| `run_stage_b.py` | Zero-dependency runner: OpenAI-compatible backend, 4 arms, worktrees, brokers |
| `summarize_stage_b.py` | Markdown summary: pass rate, FCR, missed callers, tokens, p50/p95 |
| `test_stage_b.py` | Offline suite: mock HTTP server + fixture repos + shims |

## Usage

Prerequisites: the three pinned checkouts under `--repos-dir` (`ky`, `ripgrep`,
`mcp-ts-sdk`) with their `node_modules`/`target` already populated, Sirius v0.4.3
installed, Phantom v0.2.0 installed, and `RUSTUP_TOOLCHAIN=1.99.1` available.

```bash
# One task, one arm, one replicate, key from the environment
python3 run_stage_b.py \
  --tasks tasks_stage_b.json --repos-dir ~/repos \
  --out results_stage_b.jsonl \
  --base-url https://api.example.com/v1 --model meta/muse-ember-1.1:free \
  --api-key-env COMMAND_CODE_KEY \
  --arms sirius --only b-rust-ripgrep-search-path --replicates 1

# Key on stdin, never on a command line or disk
printf '%s' "$COMMAND_CODE_KEY" | python3 run_stage_b.py ... --api-key-stdin

python3 summarize_stage_b.py results_stage_b.jsonl --tasks tasks_stage_b.json \
  > RESULTS_STAGE_B.md
```

`--max-turns` defaults to `25`, `--max-wall-s` to `300`, `--replicates` to `3`.
Requests carry a default `User-Agent` (`sirius-stage-b-pilot/1.0`, overridable with
`--user-agent`); the free Command Code endpoint sits behind Cloudflare and rejects
requests with Python's default agent.
Sessions run in APFS-cloned worktrees under `--work-dir` (default
`/tmp/sirius-stage-b.<pid>`), each with an isolated `PHANTOM_FRACTAL_DATA`
directory; both are removed in `finally` even on error.

For `sirius` and `hybrid` arms the runner warms the broker before the model runs:
`RUSTUP_TOOLCHAIN=1.99.1` with `$HOME/.cargo/bin` on `PATH`, then it asserts
`daemon status` reports `running: true` (Rust) or `ts_daemon.running: true` (TS)
**and** that `active_workspaces` contains this worktree. If the assertion fails the
session aborts with `broker_preflight_ok: false` instead of recording a cold
latency as warm.

## Verifying a worktree by hand

```bash
python3 verify_stage_b.py --tasks tasks_stage_b.json \
  --task b-rust-ripgrep-search-path --repo /tmp/sirius-stage-b.xxx/some-session

python3 verify_stage_b.py ... --json          # full receipt
python3 verify_stage_b.py ... --audit-only    # skip the pinned commands
```

The audit runs first: an untouched checkout fails on the leftover identifier
without paying for `cargo`/`npm`, while a correct rename then proves itself with
the full pinned command sequence.

## Tests

```bash
python3 test_stage_b.py -v
```

Covers all four arms, cross-arm rejection, hybrid escalation gating, verifier
pass/fail, shadowed over-edit detection, `--api-key-stdin` redaction, turn and
wall caps, bounded 429 backoff, worktree/phantom-data cleanup, and schema
validation. Nothing in the suite touches the network, cargo, node, or real
Sirius/Phantom binaries.
