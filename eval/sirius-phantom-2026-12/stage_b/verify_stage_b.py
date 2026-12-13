#!/usr/bin/env python3
"""Deterministic Stage B verifier (Sirius x Phantom pilot).

Zero external dependencies (Python 3 stdlib only).

Each task in ``tasks_stage_b.json`` pins three things:

1. the checkout and commit the session must work in,
2. the exact verifier command sequence (no ``--all-targets`` traps),
3. a diff audit (``audit.checks``) proving the rename landed only where
   allowed: expected caller sites updated, shadowed symbols untouched,
   out-of-scope paths untouched.

``verify_task`` runs the audit first. The audit is cheap and fully
deterministic, so an untouched baseline fails fast without paying for a
full ``npm``/``cargo`` run; a correct rename then proves itself with the
pinned command sequence and the audit both green.

Usage::

    python3 verify_stage_b.py --tasks tasks_stage_b.json \
        --task b-ts-ky-merge-headers --repo /tmp/sirius-stage-b.xxx

Exit 0 when the task passes, 1 when it fails, 2 on usage/tasks error.
"""

from __future__ import annotations

import argparse
import fnmatch
import json
import os
import re
import subprocess
import sys
import time
from pathlib import Path
from typing import Any, Iterator

DEFAULT_PATH_DIRS = [
    str(Path.home() / ".cargo" / "bin"),
    "/opt/homebrew/bin",
    str(Path.home() / ".local" / "bin"),
    "/usr/bin",
    "/bin",
    "/usr/sbin",
    "/sbin",
]

MAX_HITS = 12


# --------------------------------------------------------------------------
# process / env
# --------------------------------------------------------------------------


def make_env(
    task: dict[str, Any] | None = None,
    *,
    bin_dir: str | os.PathLike[str] | None = None,
    restrict: bool = False,
    extra: dict[str, str] | None = None,
) -> dict[str, str]:
    """Build the child environment.

    ``restrict=True`` gives the child ONLY ``bin_dir`` plus the standard
    system directories; that is what the runner uses to enforce per-arm
    binary resolution. ``restrict=False`` (the verifier default) keeps the
    caller's PATH and appends the usual toolchain directories.
    """
    env = os.environ.copy()
    parts: list[str] = []
    if bin_dir:
        parts.append(str(bin_dir))
    parts.extend(DEFAULT_PATH_DIRS)
    if restrict:
        env["PATH"] = os.pathsep.join(parts)
    else:
        env["PATH"] = os.pathsep.join(parts + [env.get("PATH", "")])
    # Never inherit a cold/no-daemon toggle: warm broker parity is explicit.
    env.pop("SIRIUS_NO_DAEMON", None)
    env.pop("SIRIUS_TS_DAEMON", None)
    if task:
        env.update({str(k): str(v) for k, v in (task.get("env") or {}).items()})
    if extra:
        env.update({str(k): str(v) for k, v in extra.items()})
    return env


def run_command(
    argv: list[str],
    *,
    cwd: Path,
    env: dict[str, str],
    timeout_s: float,
) -> dict[str, Any]:
    t0 = time.perf_counter()
    try:
        proc = subprocess.run(
            argv,
            cwd=str(cwd),
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=timeout_s,
            check=False,
        )
        ms = int(round((time.perf_counter() - t0) * 1000))
        stdout = proc.stdout or b""
        stderr = proc.stderr or b""
        return {
            "rc": proc.returncode,
            "timed_out": False,
            "ms": ms,
            "stdout_bytes": len(stdout),
            "stderr_bytes": len(stderr),
            "stdout_tail": _tail(stdout),
            "stderr_tail": _tail(stderr),
        }
    except FileNotFoundError as exc:
        ms = int(round((time.perf_counter() - t0) * 1000))
        return {
            "rc": 127,
            "timed_out": False,
            "ms": ms,
            "stdout_bytes": 0,
            "stderr_bytes": 0,
            "stdout_tail": "",
            "stderr_tail": f"binary not found: {exc}",
        }
    except subprocess.TimeoutExpired as exc:
        ms = int(round((time.perf_counter() - t0) * 1000))
        return {
            "rc": None,
            "timed_out": True,
            "ms": ms,
            "stdout_bytes": len(exc.stdout or b""),
            "stderr_bytes": len(exc.stderr or b""),
            "stdout_tail": _tail(exc.stdout or b""),
            "stderr_tail": _tail(exc.stderr or b""),
        }


def _tail(blob: bytes, limit: int = 1200) -> str:
    text = blob.decode("utf-8", errors="replace")
    text = text.replace(str(Path.home()), "~")
    if len(text) <= limit:
        return text
    return "…" + text[-limit:]


# --------------------------------------------------------------------------
# audit primitives
# --------------------------------------------------------------------------


def ignored(rel: str, globs: list[str]) -> bool:
    # Verifier/tool artifacts are never agent edits. `sirius check` persists
    # snapshots and run logs under .sirius-artifacts/ inside the worktree.
    if rel == ".sirius-artifacts" or rel.startswith(".sirius-artifacts/"):
        return True
    for glob in globs:
        if glob.endswith("/**"):
            prefix = glob[:-3]
            if rel == prefix or rel.startswith(prefix + "/"):
                return True
        if fnmatch.fnmatch(rel, glob):
            return True
        if "/" not in glob and any(part == glob for part in rel.split("/")):
            return True
    return False


def walk_roots(root: Path, roots: list[str], ignore: list[str]) -> Iterator[Path]:
    for entry in roots:
        base = root / entry
        if base.is_file():
            yield base
            continue
        if not base.is_dir():
            continue
        for path in sorted(base.rglob("*")):
            if not path.is_file():
                continue
            rel = path.relative_to(root).as_posix()
            if ignored(rel, ignore):
                continue
            yield path


def read_text(path: Path) -> str:
    return path.read_text(encoding="utf-8", errors="replace")


def git_changed_files(repo: Path, env: dict[str, str]) -> list[str]:
    """Changed tracked files plus untracked (non-ignored) files."""
    changed: list[str] = []
    proc = subprocess.run(
        ["git", "diff", "--name-only", "HEAD"],
        cwd=str(repo),
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        check=False,
        timeout=60,
    )
    for line in proc.stdout.decode("utf-8", errors="replace").splitlines():
        if line.strip():
            changed.append(line.strip())
    proc = subprocess.run(
        ["git", "ls-files", "--others", "--exclude-standard"],
        cwd=str(repo),
        env=env,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        check=False,
        timeout=60,
    )
    for line in proc.stdout.decode("utf-8", errors="replace").splitlines():
        if line.strip():
            changed.append(line.strip())
    return sorted(set(changed))


# --------------------------------------------------------------------------
# audit check kinds
# --------------------------------------------------------------------------


def check_pattern_absent(
    root: Path, spec: dict[str, Any], env: dict[str, str]
) -> dict[str, Any]:
    pattern = re.compile(spec["pattern"])
    ignore = list(spec.get("ignore") or [])
    hits: list[str] = []
    for path in walk_roots(root, list(spec.get("roots") or ["."]), ignore):
        rel = path.relative_to(root).as_posix()
        for lineno, line in enumerate(read_text(path).splitlines(), start=1):
            if pattern.search(line):
                hits.append(f"{rel}:{lineno}")
                if len(hits) >= MAX_HITS:
                    break
        if len(hits) >= MAX_HITS:
            break
    return {
        "kind": "pattern_absent",
        "label": spec.get("label") or f"no `{spec['pattern']}`",
        "ok": not hits,
        "hits": hits,
        "detail": "" if not hits else f"{len(hits)} unexpected match(es)",
    }


def check_pattern_present(
    root: Path, spec: dict[str, Any], env: dict[str, str]
) -> dict[str, Any]:
    pattern = re.compile(spec["pattern"])
    want = int(spec.get("min", 1))
    ignore = list(spec.get("ignore") or [])
    hits: list[str] = []
    for path in walk_roots(root, list(spec.get("roots") or ["."]), ignore):
        rel = path.relative_to(root).as_posix()
        for lineno, line in enumerate(read_text(path).splitlines(), start=1):
            if pattern.search(line):
                hits.append(f"{rel}:{lineno}")
    return {
        "kind": "pattern_present",
        "label": spec.get("label") or f"`{spec['pattern']}` present",
        "ok": len(hits) >= want,
        "hits": hits[:MAX_HITS],
        "detail": "" if len(hits) >= want else f"expected >= {want}, found {len(hits)}",
    }


def check_site_match(
    root: Path, spec: dict[str, Any], env: dict[str, str]
) -> dict[str, Any]:
    rel = spec["file"]
    line_no = int(spec["line"])
    pattern = re.compile(spec["pattern"])
    path = root / rel
    if not path.exists():
        return {
            "kind": "site_match",
            "label": spec.get("label") or f"{rel}:{line_no}",
            "ok": False,
            "site": f"{rel}:{line_no}",
            "detail": "file missing",
            "role": spec.get("role"),
        }
    lines = read_text(path).splitlines()
    if line_no < 1 or line_no > len(lines):
        return {
            "kind": "site_match",
            "label": spec.get("label") or f"{rel}:{line_no}",
            "ok": False,
            "site": f"{rel}:{line_no}",
            "detail": f"line out of range (file has {len(lines)} lines)",
            "role": spec.get("role"),
        }
    actual = lines[line_no - 1]
    ok = bool(pattern.search(actual))
    return {
        "kind": "site_match",
        "label": spec.get("label") or f"{rel}:{line_no}",
        "ok": ok,
        "site": f"{rel}:{line_no}",
        "detail": "" if ok else f"got: {actual.strip()[:160]}",
        "role": spec.get("role"),
    }


def check_files_only(
    root: Path, spec: dict[str, Any], env: dict[str, str]
) -> dict[str, Any]:
    allow = list(spec.get("allow") or [])
    ignore = list(spec.get("ignore") or [])
    changed = [p for p in git_changed_files(root, env) if not ignored(p, ignore)]
    extra = [p for p in changed if p not in allow]
    return {
        "kind": "files_only",
        "label": spec.get("label") or "changed files within the allowed set",
        "ok": not extra,
        "changed": changed,
        "unexpected": extra,
        "detail": "" if not extra else f"unexpected edit(s): {', '.join(extra[:6])}",
    }


def check_paths_untouched(
    root: Path, spec: dict[str, Any], env: dict[str, str]
) -> dict[str, Any]:
    prefixes = list(spec.get("prefixes") or [])
    ignore = list(spec.get("ignore") or [])
    changed = [p for p in git_changed_files(root, env) if not ignored(p, ignore)]
    bad = [p for p in changed if any(p == pref or p.startswith(pref.rstrip("/") + "/") for pref in prefixes)]
    return {
        "kind": "paths_untouched",
        "label": spec.get("label") or f"untouched: {', '.join(prefixes)}",
        "ok": not bad,
        "unexpected": bad,
        "detail": "" if not bad else f"touched: {', '.join(bad[:6])}",
    }


AUDIT_KINDS = {
    "pattern_absent": check_pattern_absent,
    "pattern_present": check_pattern_present,
    "site_match": check_site_match,
    "files_only": check_files_only,
    "paths_untouched": check_paths_untouched,
}


def run_audit(task: dict[str, Any], repo: Path, env: dict[str, str]) -> list[dict[str, Any]]:
    results: list[dict[str, Any]] = []
    specs = ((task.get("audit") or {}).get("checks")) or []
    for spec in specs:
        kind = spec.get("kind")
        fn = AUDIT_KINDS.get(kind)
        if fn is None:
            results.append(
                {
                    "kind": kind,
                    "label": spec.get("label") or str(kind),
                    "ok": False,
                    "detail": f"unknown audit kind: {kind}",
                }
            )
            continue
        result = fn(repo, spec, env)
        if spec.get("role") and not result.get("role"):
            result["role"] = spec["role"]
        results.append(result)
    return results


# --------------------------------------------------------------------------
# verifier
# --------------------------------------------------------------------------


def verify_task(
    task: dict[str, Any],
    repo: Path,
    *,
    run_commands: bool = True,
    force_commands: bool = False,
    bin_dir: str | os.PathLike[str] | None = None,
    timeout_scale: float = 1.0,
) -> dict[str, Any]:
    """Audit + pinned commands for one task in one worktree."""
    env = make_env(task, bin_dir=bin_dir)
    audit = run_audit(task, repo, env)
    audit_ok = all(c["ok"] for c in audit)

    commands: list[dict[str, Any]] = []
    should_run = run_commands and (audit_ok or force_commands)
    if should_run:
        for spec in (task.get("verifier") or {}).get("commands") or []:
            cwd = repo / str(spec.get("cwd") or ".")
            timeout_s = float(spec.get("timeout_s", 900)) * timeout_scale
            res = run_command(list(spec["argv"]), cwd=cwd, env=env, timeout_s=timeout_s)
            commands.append(
                {
                    "id": spec.get("id") or " ".join(spec["argv"][:3]),
                    "argv": spec["argv"],
                    "cwd": str(spec.get("cwd") or "."),
                    "ok": (res["rc"] == 0) and not res["timed_out"],
                    **res,
                }
            )
    commands_ok = all(c["ok"] for c in commands) if should_run else None

    missed_callers = sum(
        1 for c in audit if c.get("role") == "caller" and not c["ok"]
    )
    unintended_edits = sum(
        1
        for c in audit
        if c.get("role") == "scope" and not c["ok"]
    )
    if run_commands:
        ok = bool(audit_ok and commands_ok and should_run)
    else:
        ok = audit_ok

    return {
        "task_id": task.get("task_id"),
        "ok": ok,
        "audit_ok": audit_ok,
        "commands_ok": commands_ok,
        "commands_ran": should_run,
        "checks": audit,
        "commands": commands,
        "missed_callers": missed_callers,
        "unintended_edits": unintended_edits,
    }


def verify_summary(result: dict[str, Any]) -> str:
    failed = [c["label"] for c in result["checks"] if not c["ok"]]
    failed += [c["id"] for c in result["commands"] if not c["ok"]]
    if result["ok"]:
        return "PASS"
    return "FAIL: " + "; ".join(failed[:5])


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------


def load_tasks(path: Path) -> list[dict[str, Any]]:
    doc = json.loads(path.read_text(encoding="utf-8"))
    tasks = doc.get("tasks")
    if not isinstance(tasks, list) or not tasks:
        raise ValueError("tasks file has no `tasks` list")
    return tasks


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Deterministic Stage B verifier")
    ap.add_argument("--tasks", type=Path, required=True)
    ap.add_argument("--task", required=True, help="task_id (or unique prefix)")
    ap.add_argument("--repo", type=Path, required=True)
    ap.add_argument("--json", action="store_true", help="emit the full JSON receipt")
    ap.add_argument("--audit-only", action="store_true", help="skip pinned commands")
    ap.add_argument("--force-commands", action="store_true", help="run commands even on audit failure")
    ap.add_argument("--timeout-scale", type=float, default=1.0)
    args = ap.parse_args(argv)

    try:
        tasks = load_tasks(args.tasks)
    except Exception as exc:  # noqa: BLE001 - CLI boundary
        print(f"error: {exc}", file=sys.stderr)
        return 2
    matches = [t for t in tasks if str(t.get("task_id")) == args.task]
    if not matches:
        matches = [t for t in tasks if str(t.get("task_id")).startswith(args.task)]
    if len(matches) != 1:
        print(f"error: --task matched {len(matches)} tasks", file=sys.stderr)
        return 2
    task = matches[0]
    if not args.repo.is_dir():
        print(f"error: --repo is not a directory: {args.repo}", file=sys.stderr)
        return 2

    result = verify_task(
        task,
        args.repo,
        run_commands=not args.audit_only,
        force_commands=args.force_commands,
        timeout_scale=args.timeout_scale,
    )
    if args.json:
        print(json.dumps(result, indent=2, sort_keys=False))
    else:
        print(f"{result['task_id']}: {verify_summary(result)}")
        for check in result["checks"]:
            mark = "ok  " if check["ok"] else "FAIL"
            print(f"  [{mark}] {check['label']} {check.get('detail') or ''}".rstrip())
        for cmd in result["commands"]:
            mark = "ok  " if cmd["ok"] else "FAIL"
            print(f"  [{mark}] $ {' '.join(cmd['argv'])} ({cmd['ms']} ms)")
    return 0 if result["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
