#!/usr/bin/env python3
"""Summarize Stage B session receipts into Markdown (stdlib only).

    python3 summarize_stage_b.py results_stage_b.jsonl > RESULTS_STAGE_B.md

Reports, per (task, arm) and overall:

* pass rate / false-confidence rate (FCR),
* missed callers and unintended edits,
* cross-arm tool violations,
* tokens (prompt / cached input / completion / reasoning),
* wall-clock p50 / p95 and turns,
* hybrid escalation calibration.
"""

from __future__ import annotations

import argparse
import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path
from typing import Any

ARMS = ("rg", "phantom", "sirius", "hybrid")


def pct(part: int, total: int) -> str:
    if not total:
        return "0%"
    return f"{round(100 * part / total)}%"


def p50(values: list[int]) -> int:
    return int(statistics.median(values)) if values else 0


def p95(values: list[int]) -> int:
    if not values:
        return 0
    ordered = sorted(values)
    idx = min(len(ordered) - 1, int(round(0.95 * (len(ordered) - 1))))
    return ordered[idx]


def mean(values: list[int]) -> float:
    return round(sum(values) / len(values), 1) if values else 0.0


def load(path: Path) -> list[dict[str, Any]]:
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line:
            rows.append(json.loads(line))
    return rows


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Summarize Stage B JSONL receipts")
    ap.add_argument("jsonl", type=Path)
    ap.add_argument("--tasks", type=Path, default=None, help="tasks_stage_b.json for the pins header")
    args = ap.parse_args(argv)

    rows = load(args.jsonl)
    if not rows:
        print("No rows found.", file=sys.stderr)
        return 1
    if args.tasks and args.tasks.exists():
        doc = json.loads(args.tasks.read_text(encoding="utf-8"))
        pins = doc.get("pins") or {}
        print("## Pins\n")
        print("| Component | Version | Commit |")
        print("| :--- | :--- | :--- |")
        for name in ("sirius", "sirius_typescript", "sirius_go_helper", "phantom"):
            key = f"{name}_commit"
            print(f"| `{name}` | {pins.get(name, '?')} | `{pins.get(key, '—')}` |")
        print()

    models = sorted({r.get("model") for r in rows})
    print(f"## Run\n")
    print(f"- sessions: **{len(rows)}**")
    print(f"- model(s): {', '.join(f'`{m}`' for m in models)}")
    print(f"- backend: {', '.join(sorted({r.get('backend', '?') for r in rows}))}")
    print(f"- run_id: {', '.join(sorted({r.get('run_id', '?') for r in rows}))}")
    print()

    # ---- per-session matrix -------------------------------------------
    print("## Session matrix\n")
    print(
        "| Task | Arm | Rep | Slot | Pass | Verifier | Missed | Unintended | Viol | Esc | FCR | Turns | Tools | Wall ms | Tool bytes | Prompt | Cached | Completion | Term |"
    )
    print("| --- | --- | ---: | ---: | --- | --- | ---: | ---: | ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |")
    for row in sorted(rows, key=lambda r: (r["task_id"], ARMS.index(r["arm"]), r["replicate"])):
        print(
            f"| `{row['task_id']}` | `{row['arm']}` | {row['replicate']} | "
            f"{row.get('arm_order_index', '—')} | "
            f"{'PASS' if row['pass'] else 'fail'} | {'ok' if row['verifier_ok'] else 'fail'} | "
            f"{row['missed_callers']} | {row['unintended_edits']} | {row['cross_arm_violations']} | "
            f"{'yes' if row['escalated'] else 'no'} | {1 if row['false_confidence'] else 0} | "
            f"{row['turns']} | {row['tool_calls']} | {row['wall_ms']} | "
            f"{row.get('tool_stdout_bytes', 0)} | "
            f"{row['prompt_tokens']} | {row['cached_input_tokens']} | {row['completion_tokens']} | "
            f"`{row['termination_reason']}` |"
        )
    print()

    # ---- aggregates ----------------------------------------------------
    print("## Aggregate by task and arm\n")
    print(
        "| Task | Arm | N | Pass | FCR | Mean missed | Mean unintended | Viol | Mean tool bytes | Mean prompt | Mean cached | Mean completion | p50 ms | p95 ms | p50 turns |"
    )
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    groups: dict[tuple[str, str], list[dict[str, Any]]] = defaultdict(list)
    for row in rows:
        groups[(row["task_id"], row["arm"])].append(row)
    for (task_id, arm), group in sorted(groups.items(), key=lambda kv: (kv[0][0], ARMS.index(kv[0][1]))):
        n = len(group)
        passes = sum(1 for r in group if r["pass"])
        fcr = sum(1 for r in group if r["false_confidence"])
        print(
            f"| `{task_id}` | `{arm}` | {n} | {passes}/{n} ({pct(passes, n)}) | {fcr}/{n} | "
            f"{mean([r['missed_callers'] for r in group])} | {mean([r['unintended_edits'] for r in group])} | "
            f"{sum(r['cross_arm_violations'] for r in group)} | "
            f"{mean([r.get('tool_stdout_bytes', 0) for r in group])} | "
            f"{mean([r['prompt_tokens'] for r in group])} | {mean([r['cached_input_tokens'] for r in group])} | "
            f"{mean([r['completion_tokens'] for r in group])} | "
            f"{p50([r['wall_ms'] for r in group])} | {p95([r['wall_ms'] for r in group])} | "
            f"{p50([r['turns'] for r in group])} |"
        )
    print()

    print("## Aggregate by arm\n")
    print(
        "| Arm | N | Pass | FCR | Violations | Mean tool bytes | Mean prompt | Mean cached | Mean completion | Mean reasoning | p50 ms | p95 ms |"
    )
    print("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    by_arm: dict[str, list[dict[str, Any]]] = defaultdict(list)
    for row in rows:
        by_arm[row["arm"]].append(row)
    for arm in ARMS:
        group = by_arm.get(arm)
        if not group:
            continue
        n = len(group)
        passes = sum(1 for r in group if r["pass"])
        fcr = sum(1 for r in group if r["false_confidence"])
        print(
            f"| `{arm}` | {n} | {passes}/{n} ({pct(passes, n)}) | {fcr}/{n} | "
            f"{sum(r['cross_arm_violations'] for r in group)} | "
            f"{mean([r.get('tool_stdout_bytes', 0) for r in group])} | "
            f"{mean([r['prompt_tokens'] for r in group])} | {mean([r['cached_input_tokens'] for r in group])} | "
            f"{mean([r['completion_tokens'] for r in group])} | {mean([r['reasoning_tokens'] for r in group])} | "
            f"{p50([r['wall_ms'] for r in group])} | {p95([r['wall_ms'] for r in group])} |"
        )
    print()

    # ---- hybrid escalation --------------------------------------------
    hybrid = by_arm.get("hybrid") or []
    if hybrid:
        print("## Hybrid escalation calibration\n")
        escalated = [r for r in hybrid if r["escalated"]]
        not_escalated = [r for r in hybrid if not r["escalated"]]
        print("| Group | N | Pass | FCR |")
        print("| --- | ---: | ---: | ---: |")
        for label, group in (("escalated", escalated), ("phantom-exact (no escalation)", not_escalated)):
            n = len(group)
            print(
                f"| {label} | {n} | {sum(1 for r in group if r['pass'])}/{n} | "
                f"{sum(1 for r in group if r['false_confidence'])}/{n} |"
            )
        reasons: dict[str, int] = defaultdict(int)
        for row in escalated:
            for reason in row.get("escalation_reasons") or []:
                reasons[reason] += 1
        if reasons:
            print()
            print("Escalation reasons: " + ", ".join(f"`{k}`×{v}" for k, v in sorted(reasons.items())))
        print()

    failures = [r for r in rows if not r["pass"]]
    if failures:
        print("## Failure detail\n")
        print("| Task | Arm | Rep | Term | Failed checks | Failed commands | Error |")
        print("| --- | --- | ---: | --- | --- | --- | --- |")
        for row in sorted(failures, key=lambda r: (r["task_id"], ARMS.index(r["arm"]), r["replicate"]))[:60]:
            checks = ", ".join(
                row.get("failed_check_details") or row.get("failed_checks") or []
            )[:200] or "—"
            commands = ", ".join(row.get("failed_commands") or [])[:120] or "—"
            err = (row.get("error") or "—")[:120]
            print(
                f"| `{row['task_id']}` | `{row['arm']}` | {row['replicate']} | "
                f"`{row['termination_reason']}` | {checks} | {commands} | {err} |"
            )
        print()
    return 0


if __name__ == "__main__":
    sys.exit(main())
