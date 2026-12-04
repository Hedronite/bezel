#!/usr/bin/env python3
"""Mutate every field of both lean_spec fixtures.

Each node is dropped, given every other JSON type, emptied (strings, lists and
records) and replaced by whitespace; numbers also get a fraction. A
mutant must be refused with a named lean code, never NICKEL_ERROR, never a
hang. A mutant may be accepted only if it matches one ACCEPTED row below, and
then its render must change (or stay equal) exactly as the row says. A row that
matches nothing fails the run.
"""

from __future__ import annotations

import copy
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any, Iterator

CODES = frozenset(
    """TYPE_SHAPE TYPE_RECURSIVE TYPE_UNKNOWN SPEC_FLOAT LAW_UNQUANTIFIED LAW_ID_DUP
    TIE_MISSING SPEC_UNOWNED DOMAIN_TOO_LARGE HELPER_UNFROZEN EXAMPLE_MISSING
    SAYS_MISSING LAW_NO_FUNCTION EXPECT_MAP_PARTIAL EXPECT_MAP_NOT_INJECTIVE EXPECT_MAP_UNKNOWN
    UNREACHED_UNKNOWN NAME_COLLISION NAME_RESERVED""".split()
)

# (path regex, mutation kinds, render, why it is a legitimate record)
SAME, DIFFERS = "same", "differs"
ACCEPTED = [
    (r"records", {"drop"}, SAME, "no records declared"),
    (r"prose_only(\[\d+\])?", {"drop", "empty"}, DIFFERS, "optional list"),
    (r"corpus\.expect_map", {"drop", "empty"}, DIFFERS, "no output mapping"),
    (r"corpus\.unreached(\.\w+(\.\w+)?)?", {"drop", "empty"}, DIFFERS,
     "the judge refuses an output that then never appears"),
    (r"corpus\.sha256", {"drop"}, DIFFERS, "optional pin; the judge refuses without one"),
    (r"laws\[\d+\]", {"drop"}, DIFFERS, "one law fewer"),
    (r"examples\[\d+\]", {"drop"}, DIFFERS, "the function keeps another example"),
    (r"ties\[\d+\]", {"drop"}, DIFFERS, "another tie remains"),
    (r"ties\[\d+\]\.fns\[\d+\]", {"drop"}, SAME, "a tie's function list is not rendered"),
    (r"helpers\[\d+\]\.args\[\d+\]", {"drop"}, SAME,
     "helper signatures are not rendered; the lean text is"),
    (r"types\.\w+\[\d+\]", {"drop"}, DIFFERS, "a constructor no claim names"),
    (r"types\.Span\.Invalid", {"drop"}, DIFFERS, "a constructor no claim names"),
    (r"types\.Span\.Valid(\.day)?", {"drop", "empty"}, DIFFERS,
     "consistent as a record; only Lean sees the claim no longer type-checks"),
    (r"fns\[\d+\]\.args\[\d+\]", {"drop"}, DIFFERS,
     "consistent as a record; only Lean sees the claim no longer type-checks"),
]

OTHER_TYPES = [
    ("number", 42),
    ("frac", 3.5),
    ("bool", True),
    ("null", None),
    ("string", "mut"),
    ("array", []),
    ("record", {}),
]
BLANK = "  \t "


def path_str(parts: list[Any]) -> str:
    out = ""
    for p in parts:
        if isinstance(p, int):
            out += f"[{p}]"
        else:
            out += f".{p}" if out else str(p)
    return out


def iter_nodes(parts: list[Any], obj: Any) -> Iterator[tuple[list[Any], Any]]:
    if parts:
        yield parts, obj
    if isinstance(obj, dict):
        for key, val in obj.items():
            yield from iter_nodes(parts + [key], val)
    elif isinstance(obj, list):
        for i, val in enumerate(obj):
            yield from iter_nodes(parts + [i], val)


def mutated(root: Any, parts: list[Any], value: Any, drop: bool = False) -> Any:
    doc = copy.deepcopy(root)
    cur = doc
    for p in parts[:-1]:
        cur = cur[p]
    if drop:
        del cur[parts[-1]]
    else:
        cur[parts[-1]] = value
    return doc


def type_of(value: Any) -> str:
    if isinstance(value, bool):
        return "bool"
    if value is None:
        return "null"
    return {int: "number", float: "number", str: "string", list: "array", dict: "record"}[type(value)]


def mutants(spec: Any) -> Iterator[tuple[str, str, Any]]:
    for parts, node in iter_nodes([], spec):
        where = path_str(parts)
        yield where, "drop", mutated(spec, parts, None, drop=True)
        own = type_of(node)
        for tag, value in OTHER_TYPES:
            if tag == own or (tag == "frac" and own != "number"):
                continue
            yield where, "type:" + tag, mutated(spec, parts, value)
        if own in ("string", "array", "record"):
            empty = {"string": "", "array": [], "record": {}}[own]
            if node != empty:
                yield where, "empty", mutated(spec, parts, empty)
        yield where, "blank", mutated(spec, parts, BLANK)
        if own == "number":
            yield where, "frac", mutated(spec, parts, node + 0.5)


def pack_text(repo: Path, intent: Path, mutant: Path) -> str:
    law = repo / ".agents/skills/goal-pack/law.ncl"
    return (
        f"let law = import {json.dumps(str(law))} in\n"
        f"let intent = import {json.dumps(str(intent))} in\n"
        'let base = std.record.remove "lean_spec" intent in\n'
        f"((law & base) & {{ lean_spec = import {json.dumps(str(mutant))} }}).out\n"
    )


def export(nickel: str, work: Path, repo: Path, intent: Path, index: int, spec: Any,
           timeout: float) -> tuple[bool, str]:
    """(accepted, render digest) or (False, space-separated codes)."""
    d = work / str(index)
    d.mkdir()
    (d / "mutant.json").write_text(json.dumps(spec), encoding="utf-8")
    (d / "pack.ncl").write_text(pack_text(repo, intent, d / "mutant.json"), encoding="utf-8")
    try:
        proc = subprocess.run(
            [nickel, "export", "--format", "json", "--error-format", "json", str(d / "pack.ncl")],
            capture_output=True, text=True, timeout=timeout,
        )
    except subprocess.TimeoutExpired:
        return False, "HANG"
    shutil.rmtree(d)
    if proc.returncode == 0:
        doc = json.loads(proc.stdout)
        blob = json.dumps(doc["files"], sort_keys=True) + doc["fence"].__repr__()
        return True, hashlib.sha256(blob.encode()).hexdigest()
    codes: set[str] = set()
    try:
        diagnostics = json.loads(proc.stderr)["diagnostics"]
    except (json.JSONDecodeError, KeyError):
        return False, "UNPARSED:" + proc.stderr[:200].replace(" ", "_")
    for diag in diagnostics:
        for line in [diag.get("message", "")] + list(diag.get("notes", [])):
            for text in str(line).splitlines():
                if m := re.match(r"\s*([A-Z][A-Z0-9_]+):", text):
                    codes.add(m.group(1))
    codes.discard("PACK_INVALID")
    return False, " ".join(sorted(codes)) or "NICKEL_ERROR"


def main() -> int:
    repo = Path(os.environ.get("BEZEL_ROOT", Path(__file__).resolve().parents[2])).resolve()
    nickel = os.environ.get("NICKEL_BIN") or os.environ.get("NICKEL") or "nickel"
    timeout = float(os.environ.get("GP_LEAN_MUT_TIMEOUT", "60"))
    work = Path(tempfile.mkdtemp(prefix="gp-lean-mut-"))
    failures: list[str] = []
    used = [0] * len(ACCEPTED)
    seen: Counter = Counter()
    total = 0
    try:
        for fixture in ("bridle", "payload"):
            intent = repo / f"tests/goal-pack/{fixture}/intent.ncl"
            export_ncl = work / f"{fixture}-spec.ncl"
            export_ncl.write_text(f"(import {json.dumps(str(intent))}).lean_spec\n", encoding="utf-8")
            spec = json.loads(subprocess.run(
                [nickel, "export", "--format", "json", str(export_ncl)],
                capture_output=True, text=True, check=True).stdout)
            sub = work / fixture
            sub.mkdir()
            ok, base = export(nickel, sub, repo, intent, 0, spec, timeout)
            if not ok:
                raise SystemExit(f"{fixture}: the unmutated fixture is refused: {base}")
            cases = list(mutants(spec))
            # a huge bound must be refused by shape, immediately
            huge = copy.deepcopy(spec)
            huge["corpus"]["list_max"] = 10_000_000
            cases.append(("corpus.list_max", "huge", huge))
            with ThreadPoolExecutor(max_workers=os.cpu_count() or 2) as pool:
                results = list(pool.map(
                    lambda c: export(nickel, sub, repo, intent, c[0] + 1, c[1][2], timeout),
                    enumerate(cases)))
            for (where, kind, _), (accepted, detail) in zip(cases, results):
                total += 1
                label = f"{fixture}: {where} {kind}"
                if not accepted:
                    codes = set(detail.split())
                    if not codes <= CODES:
                        failures.append(f"{label}: refused without a named code: {detail}")
                    elif kind == "huge" and codes != {"TYPE_SHAPE"}:
                        failures.append(f"{label}: expected TYPE_SHAPE, got {detail}")
                    seen.update(codes)
                    continue
                seen["accepted"] += 1
                rows = [i for i, (rx, kinds, _, _) in enumerate(ACCEPTED)
                        if re.fullmatch(rx, where) and kind in kinds]
                if not rows:
                    failures.append(f"{label}: accepted, and no ACCEPTED row allows it")
                    continue
                used[rows[0]] += 1
                render = SAME if detail == base else DIFFERS
                if render != ACCEPTED[rows[0]][2]:
                    failures.append(f"{label}: render {render}, row says {ACCEPTED[rows[0]][2]}")
    finally:
        shutil.rmtree(work, ignore_errors=True)
    for i, count in enumerate(used):
        if not count:
            failures.append(f"ACCEPTED row matched nothing: {ACCEPTED[i][0]} {sorted(ACCEPTED[i][1])}")
    summary = ", ".join(f"{k}={v}" for k, v in sorted(seen.items()))
    if failures:
        print("\n".join(failures[:80]), file=sys.stderr)
        print(f"mutate_lean_spec_shape: {len(failures)} failures over {total} cases ({summary})", file=sys.stderr)
        return 1
    print(f"mutate_lean_spec_shape: ok ({total} cases; {summary})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
