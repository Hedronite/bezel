#!/usr/bin/env python3
"""Mutate every node of tests/goal-pack/payload/lean_spec.json and assert coded refusal."""

from __future__ import annotations

import copy
import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any, Iterator

ALLOWED_CODES = frozenset(
    {
        "TYPE_SHAPE",
        "TYPE_RECURSIVE",
        "TYPE_UNKNOWN",
        "SPEC_FLOAT",
        "LAW_UNQUANTIFIED",
        "LAW_ID_DUP",
        "LAW_NAME_DUP",
        "TIE_MISSING",
        "SPEC_UNOWNED",
        "DOMAIN_TOO_LARGE",
        "PACK_INVALID",
        "FENCE_OVER_CAP",
        "FENCE_NON_ASCII",
        "FENCE_FORBIDDEN",
        "STEP_ID_DUP",
        "STEP_ID_INVALID",
        "OWNER_ROLE_UNDECLARED",
        "OWNER_OVERLAP",
        "G_OWNER_UNKNOWN",
        "LAYER_WEAKENED",
        "IDENT_INVALID",
        "PATH_UNSAFE",
        "STAGE_COLLISION",
        "FACTS_INVALID",
    }
)

MUTANTS = (
    ("number", 42),
    ("frac", 3.14),
    ("bool", True),
    ("null", None),
    ("string", "mut"),
    ("array", []),
    ("record", {}),
)


def path_str(parts: list[Any]) -> str:
    out = ""
    for p in parts:
        if isinstance(p, int):
            out += f"[{p}]"
        else:
            out += f".{p}" if out else str(p)
    return out


def iter_nodes(parts: list[Any], obj: Any) -> Iterator[tuple[list[Any], Any]]:
    yield parts, obj
    if isinstance(obj, dict):
        for key, val in obj.items():
            yield from iter_nodes(parts + [key], val)
    elif isinstance(obj, list):
        for i, val in enumerate(obj):
            yield from iter_nodes(parts + [i], val)


def set_at(root: Any, parts: list[Any], value: Any) -> Any:
    if not parts:
        return copy.deepcopy(value)
    doc = copy.deepcopy(root)
    cur = doc
    for p in parts[:-1]:
        cur = cur[p]
    cur[parts[-1]] = value
    return doc


def delete_at(root: Any, parts: list[Any]) -> Any | None:
    if not parts or not isinstance(parts[-1], str):
        return None
    doc = copy.deepcopy(root)
    parent = doc
    for p in parts[:-1]:
        parent = parent[p]
    if parts[-1] not in parent:
        return None
    del parent[parts[-1]]
    return doc


def write_mutation_pack(repo: Path, mutant_path: Path) -> Path:
    law = (repo / ".agents/skills/goal-pack/law.ncl").resolve()
    intent = (repo / "tests/goal-pack/payload/intent.ncl").resolve()
    mutant = mutant_path.resolve()
    body = f"""let law = import {json.dumps(str(law))} in
let payload = import {json.dumps(str(intent))} in
let base =
  std.record.from_array
    (std.array.filter (fun e => e.field != "lean_spec") (std.record.to_array payload)) in
((law & base) & {{ lean_spec = import {json.dumps(str(mutant))} }}).out
"""
    pack_path = mutant_path.parent / "pack.ncl"
    pack_path.write_text(body, encoding="utf-8")
    return pack_path


def run_materialize(
    *,
    nu: str,
    materialize: Path,
    pack: Path,
    mutant: Path,
    timeout_s: float,
    repo: Path,
) -> tuple[int, dict | None, str]:
    vault = tempfile.mkdtemp(prefix="gp-mut-")
    env = os.environ.copy()
    env["NICKEL_BIN"] = os.environ.get("NICKEL_BIN", "nickel")
    cmd = [
        nu,
        "--no-config-file",
        str(materialize),
        str(pack),
        "--vault",
        vault,
    ]
    try:
        proc = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout_s,
            env=env,
            cwd=str(repo),
        )
    except subprocess.TimeoutExpired:
        return 124, None, "timeout"
    finally:
        import shutil

        shutil.rmtree(vault, ignore_errors=True)

    raw = proc.stdout.strip()
    if not raw:
        return proc.returncode, None, proc.stderr.strip() or "empty stdout"
    try:
        doc = json.loads(raw)
    except json.JSONDecodeError as exc:
        return proc.returncode, None, f"bad envelope json: {exc}\n{raw[:500]}"
    return proc.returncode, doc, proc.stderr.strip()


def check_case(
    label: str,
    doc: dict,
    expect_shape_only: bool,
) -> None:
    if doc.get("exit") == 0 and (doc.get("data") or {}).get("passed") is True:
        return
    data = doc.get("data") or {}
    if data.get("passed") is not False:
        raise AssertionError(f"{label}: expected passed=false: {doc}")
    if data.get("files_written"):
        raise AssertionError(f"{label}: wrote files: {data['files_written']}")
    violations = data.get("violations") or []
    if not violations:
        raise AssertionError(f"{label}: no violations on refusal: {doc}")
    codes = {v["code"] for v in violations}
    unknown = codes - ALLOWED_CODES
    if "NICKEL_ERROR" in codes:
        raise AssertionError(f"{label}: NICKEL_ERROR: {violations}")
    if unknown:
        raise AssertionError(f"{label}: uncoded {unknown}: {violations}")
    if expect_shape_only and codes - {"TYPE_SHAPE"}:
        raise AssertionError(
            f"{label}: expected only TYPE_SHAPE, got {sorted(codes)}: {violations}"
        )
    if "TYPE_SHAPE" in codes and codes != {"TYPE_SHAPE"}:
        raise AssertionError(
            f"{label}: TYPE_SHAPE must be exclusive when shape fails: {violations}"
        )


def main() -> int:
    repo = Path(os.environ.get("BEZEL_ROOT", Path(__file__).resolve().parents[2]))
    fixture = repo / "tests/goal-pack/payload/lean_spec.json"
    materialize = repo / ".agents/skills/goal-pack/materialize.nu"
    nu = os.environ.get("NU", "nu")
    timeout_s = float(os.environ.get("GP_LEAN_MUT_TIMEOUT", "15"))
    work_dir = Path(
        os.environ.get(
            "GP_LEAN_MUT_WORK",
            tempfile.mkdtemp(prefix="gp-lean-mut-"),
        )
    )
    work_dir.mkdir(parents=True, exist_ok=True)
    mutant_path = work_dir / "lean_spec_mutant.json"
    pack = write_mutation_pack(repo, mutant_path)

    lean = json.loads(fixture.read_text(encoding="utf-8"))
    nodes = list(iter_nodes([], lean))

    # Huge list_max must TYPE_SHAPE immediately, not hang or DOMAIN_TOO_LARGE.
    huge = copy.deepcopy(lean)
    huge["corpus"]["list_max"] = 10_000_000
    mutant_path.write_text(json.dumps(huge, indent=2) + "\n", encoding="utf-8")
    rc, doc, err = run_materialize(
        nu=nu,
        materialize=materialize,
        pack=pack,
        mutant=mutant_path,
        timeout_s=timeout_s,
        repo=repo,
    )
    if rc == 124:
        raise SystemExit("huge list_max: timed out (hang)")
    if doc is None:
        raise SystemExit(f"huge list_max: {err}")
    check_case("huge-list_max", doc, expect_shape_only=True)
    vs = doc["data"].get("violations") or []
    if not any(v.get("code") == "TYPE_SHAPE" for v in vs):
        raise SystemExit(f"huge list_max: expected TYPE_SHAPE: {doc}")
    detail_blob = " ".join(v.get("detail", "") for v in vs)
    if "list_max" not in detail_blob:
        raise SystemExit(f"huge list_max: missing path in detail: {doc}")
    if any(v.get("code") == "DOMAIN_TOO_LARGE" for v in vs):
        raise SystemExit("huge list_max: reached DOMAIN_TOO_LARGE (shape gate failed)")

    cases = 0
    for parts, _ in nodes:
        if not parts:
            continue
        for tag, value in MUTANTS:
            mutant = set_at(lean, parts, value)
            mutant_path.write_text(json.dumps(mutant, indent=2) + "\n", encoding="utf-8")
            label = f"{path_str(parts)}={tag}"
            rc, doc, err = run_materialize(
                nu=nu,
                materialize=materialize,
                pack=pack,
                mutant=mutant_path,
                timeout_s=timeout_s,
                repo=repo,
            )
            cases += 1
            if rc == 124:
                raise SystemExit(f"{label}: timed out after {timeout_s}s")
            if doc is None:
                raise SystemExit(f"{label}: {err}")
            check_case(label, doc, expect_shape_only=False)

        deleted = delete_at(lean, parts)
        if deleted is not None:
            mutant_path.write_text(json.dumps(deleted, indent=2) + "\n", encoding="utf-8")
            label = f"{path_str(parts)}=delete"
            rc, doc, err = run_materialize(
                nu=nu,
                materialize=materialize,
                pack=pack,
                mutant=mutant_path,
                timeout_s=timeout_s,
                repo=repo,
            )
            cases += 1
            if rc == 124:
                raise SystemExit(f"{label}: timed out after {timeout_s}s")
            if doc is None:
                raise SystemExit(f"{label}: {err}")
            check_case(label, doc, expect_shape_only=False)

    print(f"mutate_lean_spec_shape: ok ({cases + 1} cases)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())