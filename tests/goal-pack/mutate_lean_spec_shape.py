#!/usr/bin/env python3
"""Mutate every field of both lean_spec fixtures.

Each node is dropped, given every other JSON type, emptied (strings, lists and
records) and replaced by whitespace; numbers also get a fraction. A refused
mutant must give exactly the codes expected of it, with no hang and no
NICKEL_ERROR. A mutant may be accepted only if it matches one ACCEPTED row
below, and then its render must change (or stay equal) exactly as the row says.
A row that matches nothing fails the run.

A second pass appends text hazards to every string value: joined and invisible
characters must be refused, wherever they are.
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
    (r"types\.\w+\[\d+\]", {"drop"}, DIFFERS, "a constructor no claim names"),
    (r"types\.Span\.Invalid", {"drop"}, DIFFERS, "a constructor no claim names"),
    (r"types\.Span\.Valid(\.day)?", {"drop", "empty"}, DIFFERS,
     "consistent as a record; only Lean sees the claim no longer type-checks"),
    (r"fns\[\d+\]\.args\[\d+\]", {"drop"}, DIFFERS,
     "consistent as a record; only Lean sees the claim no longer type-checks"),
]

# A refused mutant must give exactly TYPE_SHAPE, unless a row here says which
# other codes it gives. (fixture or "", path regex, mutation kinds, codes)
DROP, EMPTIED = {"drop"}, {"drop", "empty", "blank"}
HELPER = "HELPER_UNFROZEN"
EM, UNREACHED = "EXPECT_MAP_UNKNOWN", "UNREACHED_UNKNOWN"
NO_FN = "LAW_NO_FUNCTION"
BRIDLE_TYPES = r"(EffectKind|Findings|GateState|Judgment|Mode|Verdict)"
EXPECTED = [
    ("", r"corpus\.expect_map\.\w+", DROP, "EXPECT_MAP_PARTIAL"),
    ("", r"corpus\.unreached\.\w+\.\w+", {"empty", "blank"}, "SAYS_MISSING"),
    ("", r"(laws|examples|prose_only)\[\d+\]\.says", EMPTIED, "SAYS_MISSING"),
    ("", r"prose_only\[\d+\]\.why", {"empty", "blank"}, "SAYS_MISSING"),
    ("", r"examples", {"drop", "empty"}, "EXAMPLE_MISSING"),
    ("", r"examples\[\d+\]", DROP, "EXAMPLE_MISSING"),
    # a blank mutant holds a tab, which Lean text may not: that is TYPE_SHAPE
    ("", r"laws\[\d+\]\.lean", {"empty"}, f"LAW_UNQUANTIFIED {NO_FN}"),
    ("", r"helpers", {"drop", "empty"}, HELPER),
    ("", r"helpers\[\d+\]", DROP, HELPER),
    ("", r"helpers\[\d+\]\.lean", {"drop", "empty"}, HELPER),
    ("", r"ties", {"empty"}, "TIE_MISSING"),
    ("bridle", r"ties\[0\]", DROP, "TIE_MISSING"),
    ("payload", r"fns\[[01]\]", DROP, f"{HELPER} {NO_FN} TIE_MISSING {UNREACHED}"),
    ("payload", r"fns\[2\]", DROP, f"{HELPER} {NO_FN} TIE_MISSING"),
    ("bridle", r"types", {"empty"}, f"{HELPER} TYPE_UNKNOWN"),
    ("bridle", r"types\." + BRIDLE_TYPES, DROP, f"{HELPER} TYPE_UNKNOWN"),
    ("bridle", r"types\." + BRIDLE_TYPES + r"\[\d+\]", DROP, HELPER),
    ("payload", r"types", {"empty"}, f"{EM} {HELPER} TYPE_UNKNOWN {UNREACHED}"),
    ("payload", r"types\.Row", DROP, f"{EM} {HELPER} TYPE_UNKNOWN {UNREACHED}"),
    ("payload", r"types\.(Span|Tag)", DROP, f"{HELPER} TYPE_UNKNOWN"),
    ("payload", r"types\.Tag\[\d+\]", DROP, HELPER),
    ("payload", r"types\.Span\.Valid", DROP, HELPER),
    # Row: Pass and Fail are in claims, Gap nowhere, Skip and Idle unreached,
    # Unset both
    ("payload", r"types\.Row\[[01]\]", DROP, f"{EM} {HELPER}"),
    ("payload", r"types\.Row\[2\]", DROP, EM),
    ("payload", r"types\.Row\[[34]\]", DROP, f"{EM} {UNREACHED}"),
    ("payload", r"types\.Row\[5\]", DROP, f"{EM} {HELPER} {UNREACHED}"),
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


# Text hazards, appended to every string value. Nickel drops a match that starts
# or ends inside a grapheme cluster, so several are joined on purpose.
HAZARDS = {
    "zwj": "a\u200d",
    "tag": "\U000e0041",
    "crlf": "\r\nx",
    "selector": "x\ufe0f",
    "joined-fence": " ```\u0301",
    "joined-quote": ' "\u0301',
    "prepend-quote": ' \u0d4e"',
    "combining": "\u0301",
}
# free prose may quote and may carry accents
PROSE_ALLOWS = {"joined-quote", "prepend-quote", "combining"}
PROSE = r"(laws|examples|prose_only)\[\d+\]\.says|prose_only\[\d+\]\.why|" \
    r"corpus\.(expect_map\.\w+|unreached\.\w+\.\w+)|ties\[\d+\]\.(impl|repo)"
TYPE_NAMES = r"fns\[\d+\]\.(returns|args\[\d+\]\.type)|types\.\w+\.\w+\.\w+|records\.\w+\.\w+"


def hazard_want(fixture: str, where: str, hazard: str) -> set[str] | None:
    """The exact codes a hazard must draw, or None when it is legitimate text."""
    if hazard in PROSE_ALLOWS:
        if re.fullmatch(PROSE, where):
            return None
        if re.fullmatch(TYPE_NAMES, where):
            # an unknown return type also orphans that function's unreached rows
            if fixture == "payload" and re.fullmatch(r"fns\[[01]\]\.returns", where):
                return {"TYPE_UNKNOWN", "UNREACHED_UNKNOWN"}
            return {"TYPE_UNKNOWN"}
    return {"TYPE_SHAPE"}


def hazards(spec: Any) -> Iterator[tuple[str, str, Any]]:
    for parts, node in iter_nodes([], spec):
        if isinstance(node, str):
            for name, text in HAZARDS.items():
                yield path_str(parts), name, mutated(spec, parts, node + text)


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
    expected_used = [0] * len(EXPECTED)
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
            dirty = list(hazards(spec))
            hazard_dir = work / f"{fixture}-hazards"
            hazard_dir.mkdir()
            with ThreadPoolExecutor(max_workers=os.cpu_count() or 2) as pool:
                found = list(pool.map(
                    lambda c: export(nickel, hazard_dir, repo, intent, c[0], c[1][2], timeout),
                    enumerate(dirty)))
            for (where, name, _), (accepted, detail) in zip(dirty, found):
                total += 1
                seen["hazard"] += 1
                want = hazard_want(fixture, where, name)
                got = None if accepted else set(detail.split())
                if got != want:
                    failures.append(
                        f"{fixture}: {where} hazard {name}: expected "
                        f"{'accepted' if want is None else ' '.join(sorted(want))}, "
                        f"got {'accepted' if accepted else detail}")
            for (where, kind, _), (accepted, detail) in zip(cases, results):
                total += 1
                label = f"{fixture}: {where} {kind}"
                if not accepted:
                    codes = set(detail.split())
                    hits = [i for i, (fx, rx, kinds, _) in enumerate(EXPECTED)
                            if fx in ("", fixture) and kind in kinds and re.fullmatch(rx, where)]
                    want = {"TYPE_SHAPE"}
                    if hits:
                        expected_used[hits[0]] += 1
                        want = set(EXPECTED[hits[0]][3].split())
                    if codes != want:
                        failures.append(f"{label}: expected {' '.join(sorted(want))}, got {detail}")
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
    for i, count in enumerate(expected_used):
        if not count:
            failures.append(f"EXPECTED row matched nothing: {EXPECTED[i][:2]} {sorted(EXPECTED[i][2])}")
    summary = ", ".join(f"{k}={v}" for k, v in sorted(seen.items()))
    if failures:
        print("\n".join(failures[:80]), file=sys.stderr)
        print(f"mutate_lean_spec_shape: {len(failures)} failures over {total} cases ({summary})", file=sys.stderr)
        return 1
    print(f"mutate_lean_spec_shape: ok ({total} cases; {summary})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
