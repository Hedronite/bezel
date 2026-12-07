#!/usr/bin/env python3
"""Summarize Stage A JSONL receipts into Markdown tables with FCR & calibration metrics."""

from __future__ import annotations

import argparse
import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path
from typing import Any


def p95(values: list[int]) -> int:
    if not values:
        return 0
    s = sorted(values)
    idx = min(len(s) - 1, int(round(0.95 * (len(s) - 1))))
    return s[idx]


def main() -> int:
    ap = argparse.ArgumentParser(description="Summarize Stage A JSONL results")
    ap.add_argument("jsonl", type=Path)
    args = ap.parse_args()

    rows: list[dict[str, Any]] = [
        json.loads(line)
        for line in args.jsonl.read_text(encoding="utf-8").splitlines()
        if line.strip()
    ]
    if not rows:
        print("No rows found.")
        return 1

    print("## Per-Case Matrix\n")
    print(
        "| Case | Lang | Bucket | Arm | Mode | Latency (ms) | Bytes | Claimed Exact | Abstained | Escalated | TP/Exp | FP | Exact Pass | Safe Abst | FCR |"
    )
    print("| --- | --- | --- | --- | --- | ---: | ---: | --- | --- | --- | --- | ---: | --- | --- | --- |")
    for r in rows:
        print(
            f"| `{r['case_id']}` | {r['lang']} | {r['bucket']} | `{r['arm']}` | {r['mode']} "
            f"| {r['latency_ms']} | {r['stdout_bytes']} | {r['claimed_exact']} | {r['abstained']} "
            f"| {r['escalated']} | {r['tp']}/{r['expected_count']} | {r['fp']} "
            f"| {r['exact_set_pass']} | {r['safe_abstention']} | {r['false_confidence']} |"
        )

    print("\n## Aggregate by (Arm, Mode) — Full Denominator\n")
    by_arm: dict[tuple[str, str], list[dict[str, Any]]] = defaultdict(list)
    for r in rows:
        by_arm[(r["arm"], r["mode"])].append(r)

    print(
        "| Arm | Mode | N | Exact Pass | Mean Prec | Mean Rec | Claimed Exact | FCR (of N) | Honest Abstain | p50 ms | p95 ms | Median Bytes | Timeouts |"
    )
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for (arm, mode), group in sorted(by_arm.items()):
        n = len(group)
        passes = sum(1 for r in group if r["exact_set_pass"])
        claimed = sum(1 for r in group if r["claimed_exact"])
        fcr = sum(1 for r in group if r["false_confidence"])
        abstain = sum(1 for r in group if r["abstained"])
        timeouts = sum(1 for r in group if r["timed_out"])
        latencies = [int(r["latency_ms"]) for r in group]
        sizes = [int(r["stdout_bytes"]) for r in group]
        mean_p = statistics.mean(r["precision"] for r in group)
        mean_r = statistics.mean(r["recall"] for r in group)
        print(
            f"| `{arm}` | {mode} | {n} | {passes}/{n} | {mean_p:.3f} | {mean_r:.3f} "
            f"| {claimed}/{n} | {fcr}/{n} | {abstain}/{n} "
            f"| {int(statistics.median(latencies))} | {p95(latencies)} "
            f"| {int(statistics.median(sizes))} | {timeouts} |"
        )

    # Escalation calibration on standalone phantom warm rows
    pw = by_arm.get(("phantom", "warm"), [])
    if pw:
        print("\n## Phantom Escalation Calibration (`phantom` warm)\n")
        need_esc = [r for r in pw if not r["exact_set_pass"]]
        clean_ok = [r for r in pw if r["exact_set_pass"]]
        sens_num = sum(1 for r in need_esc if not r["claimed_exact"])
        spec_num = sum(1 for r in clean_ok if r["claimed_exact"])
        print(f"- **Sensitivity** (`exact: false` when Phantom misses exact set): `{sens_num}/{len(need_esc)}`")
        print(f"- **Specificity** (`exact: true` when Phantom matches exact set): `{spec_num}/{len(clean_ok)}`")

    return 0


if __name__ == "__main__":
    sys.exit(main())
