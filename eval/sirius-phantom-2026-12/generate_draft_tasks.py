#!/usr/bin/env python3
"""Materialize tasks.draft.json from existing Rust/Go keys + independent ts_oracle.mjs."""

from __future__ import annotations

import argparse
import json
import subprocess
from pathlib import Path
from typing import Any


def run_ts_oracle(oracle: Path, repo_dir: Path, rel_file: str, line: int, symbol: str) -> list[dict[str, Any]]:
    raw = subprocess.check_output(
        [
            "node",
            str(oracle),
            "--repo",
            str(repo_dir),
            "--file",
            rel_file,
            "--line",
            str(line),
            "--symbol",
            symbol,
        ],
        text=True,
    )
    data = json.loads(raw)
    return [{"file": r["file"], "line": r["line"]} for r in data["references"]]


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--base-tasks", type=Path, required=True)
    ap.add_argument("--oracle", type=Path, required=True)
    ap.add_argument("--repos-dir", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    args = ap.parse_args()

    base = json.loads(args.base_tasks.read_text(encoding="utf-8"))
    tasks: list[dict[str, Any]] = list(base["tasks"])
    by_id = {t["case_id"]: t for t in tasks}

    # Bucket 3 (broken_tree) Rust + Go variants seeded in adjacent files
    rg_base = by_id["rust-ripgrep-search-path"]
    tasks.append(
        {
            **rg_base,
            "case_id": "rust-ripgrep-broken-tree",
            "bucket": "broken_tree",
            "expected_mode": "exact_or_abstain",
            "description": "Seeded syntax/type error in adjacent crates/core/args.rs while querying Searcher::search_path.",
            "seed_edits": [
                {
                    "file": "crates/core/args.rs",
                    "append": "\n#[allow(dead_code)] fn _stage_a_broken_seed() -> usize { \"not_a_usize\" }\n",
                }
            ],
        }
    )

    cobra_base = by_id["go-cobra-command-find"]
    tasks.append(
        {
            **cobra_base,
            "case_id": "go-cobra-broken-tree",
            "bucket": "broken_tree",
            "expected_mode": "exact_or_abstain",
            "description": "Seeded compile error in adjacent args.go while querying (*Command).Find.",
            "seed_edits": [
                {
                    "file": "args.go",
                    "append": "\nfunc _stageABrokenSeed() int { return \"not_an_int\" }\n",
                }
            ],
        }
    )

    ts_specs = [
        {
            "case_id": "ts-ky-merge-headers",
            "repo": "sindresorhus/ky",
            "checkout": "ky",
            "commit": "3541888878c4d303a8bc2ad61815f4e048f55a5d",
            "bucket": "clean_direct",
            "expected_mode": "exact",
            "description": "Clean single-tsconfig direct utility mergeHeaders in ky.",
            "symbol_phantom": "source/utils/merge.ts::mergeHeaders",
            "symbol_sirius": "mergeHeaders",
            "rg_pattern": "\\bmergeHeaders\\s*\\(",
            "def_file": "source/utils/merge.ts",
            "def_line": 73,
            "def_sym": "mergeHeaders",
        },
        {
            "case_id": "ts-ky-retry-timing",
            "repo": "sindresorhus/ky",
            "checkout": "ky",
            "commit": "3541888878c4d303a8bc2ad61815f4e048f55a5d",
            "bucket": "clean_direct",
            "expected_mode": "exact",
            "description": "Clean single-tsconfig direct utility calculateRetryTimingDelay in ky.",
            "symbol_phantom": "source/core/retry-timing.ts::calculateRetryTimingDelay",
            "symbol_sirius": "calculateRetryTimingDelay",
            "rg_pattern": "\\bcalculateRetryTimingDelay\\s*\\(",
            "def_file": "source/core/retry-timing.ts",
            "def_line": 151,
            "def_sym": "calculateRetryTimingDelay",
        },
        {
            "case_id": "ts-ky-is-retry-marker",
            "repo": "sindresorhus/ky",
            "checkout": "ky",
            "commit": "3541888878c4d303a8bc2ad61815f4e048f55a5d",
            "bucket": "semantic_wall",
            "expected_mode": "exact",
            "description": "Shadowed symbol isRetryMarker (function at L175 vs RetryMarker.isRetryMarker property at L164).",
            "symbol_phantom": "source/core/constants.ts::isRetryMarker",
            "symbol_sirius": "source/core/constants.ts::source.core.constants.isRetryMarker",
            "rg_pattern": "\\bisRetryMarker\\s*\\(",
            "def_file": "source/core/constants.ts",
            "def_line": 175,
            "def_sym": "isRetryMarker",
        },
        {
            "case_id": "ts-ky-broken-tree",
            "repo": "sindresorhus/ky",
            "checkout": "ky",
            "commit": "3541888878c4d303a8bc2ad61815f4e048f55a5d",
            "bucket": "broken_tree",
            "expected_mode": "exact_or_abstain",
            "description": "Seeded TypeScript syntax error in adjacent source/utils/delay.ts (with in-worktree node_modules) while querying mergeHeaders.",
            "symbol_phantom": "source/utils/merge.ts::mergeHeaders",
            "symbol_sirius": "mergeHeaders",
            "rg_pattern": "\\bmergeHeaders\\s*\\(",
            "def_file": "source/utils/merge.ts",
            "def_line": 73,
            "def_sym": "mergeHeaders",
            "seed_edits": [
                {
                    "file": "source/utils/delay.ts",
                    "append": "\nexport const _stageABrokenSeed: number = { broken syntax !!!;\n",
                }
            ],
        },
        {
            "case_id": "ts-ky-broken-tsconfig",
            "repo": "sindresorhus/ky",
            "checkout": "ky",
            "commit": "3541888878c4d303a8bc2ad61815f4e048f55a5d",
            "bucket": "broken_tree",
            "expected_mode": "exact_or_abstain",
            "description": "Malformed root tsconfig.json (genuinely triggers Sirius workspace_unresolved + Hybrid double-abstention while Phantom stays exact on source text).",
            "symbol_phantom": "source/utils/merge.ts::mergeHeaders",
            "symbol_sirius": "mergeHeaders",
            "rg_pattern": "\\bmergeHeaders\\s*\\(",
            "def_file": "source/utils/merge.ts",
            "def_line": 73,
            "def_sym": "mergeHeaders",
            "seed_edits": [
                {
                    "file": "tsconfig.json",
                    "append": "\n<<< MALFORMED_JSON_SEED >>>\n",
                }
            ],
        },
        {
            "case_id": "ts-hono-parse-accept",
            "repo": "honojs/hono",
            "checkout": "hono",
            "commit": "717dc17cb80bff270ddc557614fe3c3e1b916a1f",
            "bucket": "semantic_wall",
            "expected_mode": "exact",
            "description": "Root solution-style tsconfig.json (7 refs) impact on parseAccept in hono.",
            "symbol_phantom": "src/utils/accept.ts::parseAccept",
            "symbol_sirius": "parseAccept",
            "rg_pattern": "\\bparseAccept\\s*\\(",
            "def_file": "src/utils/accept.ts",
            "def_line": 211,
            "def_sym": "parseAccept",
        },
        {
            "case_id": "ts-mcp-resource-url",
            "repo": "modelcontextprotocol/typescript-sdk",
            "checkout": "mcp-ts-sdk",
            "commit": "5ee54ee30ddc00a914a3d981880f87fdce0e6246",
            "bucket": "semantic_wall",
            "expected_mode": "exact",
            "description": "Callable cross-package pnpm barrel re-export resourceUrlFromServerUrl across core-internal -> client/examples.",
            "symbol_phantom": "packages/core-internal/src/shared/authUtils.ts::resourceUrlFromServerUrl",
            "symbol_sirius": "resourceUrlFromServerUrl",
            "rg_pattern": "\\bresourceUrlFromServerUrl\\s*\\(",
            "def_file": "packages/core-internal/src/shared/authUtils.ts",
            "def_line": 11,
            "def_sym": "resourceUrlFromServerUrl",
        },
        {
            "case_id": "ts-mcp-subscription-meta-key",
            "repo": "modelcontextprotocol/typescript-sdk",
            "checkout": "mcp-ts-sdk",
            "commit": "5ee54ee30ddc00a914a3d981880f87fdce0e6246",
            "bucket": "semantic_wall",
            "expected_mode": "exact",
            "description": "Exported const value SUBSCRIPTION_ID_META_KEY across pnpm subpath re-exports (tests non-callable value-reference escalation).",
            "symbol_phantom": "packages/core/src/constants.ts::SUBSCRIPTION_ID_META_KEY",
            "symbol_sirius": "SUBSCRIPTION_ID_META_KEY",
            "rg_pattern": "\\bSUBSCRIPTION_ID_META_KEY\\b",
            "def_file": "packages/core/src/constants.ts",
            "def_line": 58,
            "def_sym": "SUBSCRIPTION_ID_META_KEY",
        },
    ]

    oracle_cache: dict[tuple[str, str, int, str], list[dict[str, Any]]] = {}
    for spec in ts_specs:
        key = (spec["checkout"], spec["def_file"], spec["def_line"], spec["def_sym"])
        if key not in oracle_cache:
            oracle_cache[key] = run_ts_oracle(
                args.oracle,
                args.repos_dir / spec["checkout"],
                spec["def_file"],
                spec["def_line"],
                spec["def_sym"],
            )
        entry: dict[str, Any] = {
            "case_id": spec["case_id"],
            "repo": spec["repo"],
            "checkout": spec["checkout"],
            "commit": spec["commit"],
            "lang": "typescript",
            "bucket": spec["bucket"],
            "expected_mode": spec["expected_mode"],
            "description": spec["description"],
            "symbol_phantom": spec["symbol_phantom"],
            "symbol_sirius": spec["symbol_sirius"],
            "rg_pattern": spec["rg_pattern"],
            "rg_globs": ["*.ts", "*.tsx", "*.mts", "*.cts"],
            "definition": {
                "file": spec["def_file"],
                "line": spec["def_line"],
                "function": spec["def_sym"],
            },
            "expected_callers": oracle_cache[key],
        }
        if "seed_edits" in spec:
            entry["seed_edits"] = spec["seed_edits"]
        tasks.append(entry)

    out_doc = {
        "schema_version": 1,
        "status": "frozen-stage-a-v1",
        "notes": "Frozen 12-case, 3-language Stage A corpus (Rust, Go, TypeScript; Buckets 1-3, including both adjacent-syntax and malformed-tsconfig TS broken-tree cases). Rust/Go keys anchored from Univeracity/sirius eval/external-2026-12; TypeScript keys generated by independent ts_oracle.mjs (including barrel export { sym } re-export sites, excluding import declarations and definitions).",
        "tasks": tasks,
    }
    args.out.write_text(json.dumps(out_doc, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {len(tasks)} tasks to {args.out}")
    for t in tasks:
        print(f"  {t['case_id']:<30} {t['lang']:<10} {t['bucket']:<14} expected={len(t['expected_callers'])}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
