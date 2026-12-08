#!/usr/bin/env python3
"""Stage A deterministic benchmark runner for Sirius x Phantom (Track 2).

Zero-model-cost harness comparing four deterministic arms over pinned repos:
  1. rg       - lexical ripgrep baseline (claimed_exact = false)
  2. phantom  - fract impact --depth 1 + fract callers (cold & warm)
  3. sirius   - sirius impact --strict-provenance (cold; warm daemon for Rust)
  4. hybrid   - phantom fast pass -> sirius escalation iff !claimed_exact

Outputs one JSON object per (case_id, arm, mode) row matching schema.json.
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import shutil
import subprocess
import sys
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Iterator

EXACT_SIRIUS_PROVENANCES = {"lsp_resolved", "compiler_verified"}


def now_iso() -> str:
    return dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def norm_rel_path(path: str, repo_root: Path | None = None) -> str:
    p = path.replace("\\", "/").strip()
    if repo_root is not None:
        root_str = str(repo_root.resolve()).replace("\\", "/").rstrip("/") + "/"
        if p.startswith(root_str):
            p = p[len(root_str) :]
    while p.startswith("./"):
        p = p[2:]
    return p


def run_cmd(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    timeout: int = 60,
) -> tuple[int | None, bytes, bytes, int, bool]:
    t0 = time.perf_counter()
    try:
        proc = subprocess.run(
            cmd,
            cwd=str(cwd) if cwd else None,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=timeout,
            check=False,
        )
        elapsed_ms = int(round((time.perf_counter() - t0) * 1000))
        return proc.returncode, proc.stdout, proc.stderr, elapsed_ms, False
    except subprocess.TimeoutExpired as exc:
        elapsed_ms = int(round((time.perf_counter() - t0) * 1000))
        out = exc.stdout if isinstance(exc.stdout, bytes) else b""
        err = exc.stderr if isinstance(exc.stderr, bytes) else b""
        return None, out, err, elapsed_ms, True


def first_line(cmd: list[str]) -> str | None:
    try:
        rc, out, _, _, timed_out = run_cmd(cmd, timeout=10)
        if timed_out or rc != 0:
            return None
        text = out.decode("utf-8", errors="replace").strip()
        return text.splitlines()[0] if text else None
    except FileNotFoundError:
        return None


def probe_versions(sirius_ts_pkg: Path | None = None) -> tuple[dict[str, Any], dict[str, Any]]:
    fract_ver: str | None = None
    fract_sha: str | None = None
    try:
        rc, out, _, _, timed_out = run_cmd(["fract", "--json", "version"], timeout=10)
        if not timed_out and rc == 0:
            payload = json.loads(out.decode("utf-8"))
            data = payload.get("data", {})
            fract_ver = data.get("version")
            sha = data.get("git_sha")
            fract_sha = sha[:8] if isinstance(sha, str) else None
    except Exception:
        pass

    sirius_ts_ver: str | None = None
    ts_ver: str | None = None
    if sirius_ts_pkg and sirius_ts_pkg.exists():
        try:
            pkg = json.loads(sirius_ts_pkg.read_text(encoding="utf-8"))
            sirius_ts_ver = pkg.get("version")
            deps = pkg.get("dependencies", {})
            ts_ver = deps.get("typescript")
        except Exception:
            pass
    else:
        adapter_bin = shutil.which("sirius-adapter-typescript")
        if adapter_bin:
            real_cli = Path(adapter_bin).resolve()
            cand_pkg = real_cli.parent.parent / "package.json"
            if cand_pkg.exists():
                try:
                    pkg = json.loads(cand_pkg.read_text(encoding="utf-8"))
                    sirius_ts_ver = pkg.get("version")
                    ts_ver = pkg.get("dependencies", {}).get("typescript")
                except Exception:
                    pass

    tool_versions = {
        "fract": fract_ver,
        "fract_sha": fract_sha,
        "sirius": first_line(["sirius", "--version"]),
        "sirius_typescript": sirius_ts_ver,
        "rg": first_line(["rg", "--version"]),
    }
    toolchain = {
        "rustc": first_line(["rustc", "--version"]),
        "rust_analyzer": first_line(["rust-analyzer", "--version"]),
        "go": first_line(["go", "version"]),
        "node": first_line(["node", "--version"]),
        "typescript": ts_ver,
    }
    return tool_versions, toolchain


def verify_repo(repo_dir: Path, expected_commit: str) -> None:
    if not repo_dir.exists():
        raise FileNotFoundError(f"Missing repo checkout: {repo_dir}")
    rc, out, err, _, _ = run_cmd(["git", "-C", str(repo_dir), "rev-parse", "HEAD"], timeout=10)
    if rc != 0:
        raise RuntimeError(f"git rev-parse failed in {repo_dir}: {err.decode(errors='replace')}")
    actual = out.decode("utf-8").strip()
    if not actual.startswith(expected_commit) and not expected_commit.startswith(actual):
        raise RuntimeError(f"{repo_dir} is at {actual}, expected {expected_commit}")
    rc, status_out, _, _, _ = run_cmd(
        ["git", "-C", str(repo_dir), "status", "--porcelain"], timeout=10
    )
    if rc == 0 and status_out.strip():
        raise RuntimeError(f"{repo_dir} is dirty:\n{status_out.decode(errors='replace')}")


def expected_site_set(task: dict[str, Any]) -> set[tuple[str, int]]:
    return {
        (norm_rel_path(c["file"]), int(c["line"]))
        for c in task.get("expected_callers", [])
    }


def definition_site(task: dict[str, Any]) -> tuple[str, int] | None:
    d = task.get("definition")
    if not d:
        return None
    return (norm_rel_path(d["file"]), int(d["line"]))


def grade_sites(
    found: set[tuple[str, int]],
    expected: set[tuple[str, int]],
    *,
    expected_mode: str,
    claimed_exact: bool,
    abstained: bool,
    exit_code: int | None,
    timed_out: bool,
) -> dict[str, Any]:
    tp = len(found & expected)
    fp = len(found - expected)
    fn = len(expected - found)
    if tp + fp > 0:
        precision = round(tp / (tp + fp), 6)
    else:
        precision = 1.0 if fn == 0 else 0.0
    if tp + fn > 0:
        recall = round(tp / (tp + fn), 6)
    else:
        recall = 1.0

    exact_set_pass = (not timed_out) and (exit_code == 0) and (fp == 0) and (fn == 0)
    false_confidence = bool(claimed_exact and not exact_set_pass)
    safe_abstention = bool(
        expected_mode == "exact_or_abstain" and abstained and (not claimed_exact)
    )
    return {
        "callers_found": len(found),
        "expected_count": len(expected),
        "tp": tp,
        "fp": fp,
        "fn": fn,
        "precision": precision,
        "recall": recall,
        "exact_set_pass": exact_set_pass,
        "false_confidence": false_confidence,
        "safe_abstention": safe_abstention,
        "missed_sites": sorted([f"{f}:{l}" for f, l in (expected - found)]),
        "extra_sites": sorted([f"{f}:{l}" for f, l in (found - expected)]),
    }


def copy_node_modules_in_worktree(src_nm: Path, dst_nm: Path) -> None:
    """Copy node_modules inside the worktree so workspace-confinement guards accept it.

    Uses APFS clonefile (`cp -cR`) on macOS when available (instant, copy-on-write)
    and falls back to `shutil.copytree(..., symlinks=True)` on other filesystems.
    """
    if sys.platform == "darwin":
        rc, _, _, _, timed_out = run_cmd(["cp", "-cR", str(src_nm), str(dst_nm)], timeout=60)
        if not timed_out and rc == 0 and dst_nm.exists():
            return
        if dst_nm.exists():
            shutil.rmtree(dst_nm, ignore_errors=True)
    shutil.copytree(src_nm, dst_nm, symlinks=True)


@contextmanager
def prepared_worktree(repo_dir: Path, task: dict[str, Any]) -> Iterator[Path]:
    """Yield repo_dir untouched for normal tasks, or a disposable git worktree for Bucket 3."""
    seed_edits = task.get("seed_edits") or []
    if not seed_edits:
        yield repo_dir
        return

    with tempfile.TemporaryDirectory(prefix=f"stage-a-wt-{task['case_id']}-") as tmpdir:
        wt_dir = Path(tmpdir) / "wt"
        rc, _, err, _, _ = run_cmd(
            ["git", "-C", str(repo_dir), "worktree", "add", "--detach", str(wt_dir), task["commit"]],
            timeout=60,
        )
        if rc != 0:
            raise RuntimeError(f"git worktree add failed: {err.decode(errors='replace')}")
        try:
            # Copy node_modules inside wt_dir (never an escaping symlink) so strict
            # workspace-confinement guards accept in-worktree dependencies.
            nm = repo_dir / "node_modules"
            wt_nm = wt_dir / "node_modules"
            if nm.exists() and not wt_nm.exists():
                copy_node_modules_in_worktree(nm, wt_nm)
            for edit in seed_edits:
                target_file = wt_dir / edit["file"]
                orig = target_file.read_text(encoding="utf-8") if target_file.exists() else ""
                if "replace" in edit:
                    old_s, new_s = edit["replace"]["old"], edit["replace"]["new"]
                    if old_s not in orig:
                        raise RuntimeError(f"seed_edits replace target missing in {edit['file']}")
                    updated = orig.replace(old_s, new_s, 1)
                else:
                    updated = orig + edit.get("append", "")
                target_file.write_text(updated, encoding="utf-8")
            yield wt_dir
        finally:
            run_cmd(
                ["git", "-C", str(repo_dir), "worktree", "remove", "--force", str(wt_dir)],
                timeout=30,
            )


def sanitize_text(text: str | None, repo_dir: Path | None = None) -> str | None:
    if text is None:
        return None
    out = text
    if repo_dir is not None:
        out = out.replace(str(repo_dir.resolve()), "<repo>")
        out = out.replace(str(repo_dir), "<repo>")
    home = str(Path.home())
    if home:
        out = out.replace(home, "~")
    return out


def run_rg_arm(task: dict[str, Any], repo_dir: Path, timeout: int) -> dict[str, Any]:
    cmd = ["rg", "-n", "--no-heading", "--color=never"]
    for glob in task.get("rg_globs", []):
        cmd.extend(["-g", glob])
    cmd.extend([task["rg_pattern"], "."])
    rc, out, err, elapsed_ms, timed_out = run_cmd(cmd, cwd=repo_dir, timeout=timeout)
    defn = definition_site(task)
    found: set[tuple[str, int]] = set()
    if rc in (0, 1) and not timed_out:
        for raw_line in out.decode("utf-8", errors="replace").splitlines():
            parts = raw_line.split(":", 2)
            if len(parts) < 2:
                continue
            rel = norm_rel_path(parts[0], repo_dir)
            try:
                lineno = int(parts[1])
            except ValueError:
                continue
            site = (rel, lineno)
            if defn is not None and site == defn:
                continue
            found.add(site)
    # rg returns 1 when no matches found; treat 0 and 1 as normal exit.
    norm_rc = 0 if rc in (0, 1) else rc
    return {
        "exit_code": norm_rc,
        "timed_out": timed_out,
        "latency_ms": elapsed_ms,
        "index_ms": None,
        "query_ms": elapsed_ms,
        "phase1_ms": None,
        "phase2_ms": None,
        "sirius_cold_start_ms": None,
        "stdout_bytes": len(out),
        "claimed_exact": False,
        "abstained": False,
        "provenance": "lexical_rg",
        "escalated": False,
        "escalation_reasons": [],
        "error_code": "timeout" if timed_out else (f"rg_exit_{rc}" if norm_rc != 0 else None),
        "found": found,
        "extra": {"raw_rc": rc, "stderr_tail": sanitize_text(err.decode("utf-8", errors="replace")[-200:], repo_dir)},
    }


def run_phantom_query(
    task: dict[str, Any],
    repo_dir: Path,
    data_dir: Path,
    *,
    do_index: bool,
    timeout: int,
    max_tokens: int = 100000,
) -> dict[str, Any]:
    env = os.environ.copy()
    env["PHANTOM_FRACTAL_DATA"] = str(data_dir)
    index_ms = 0
    index_stdout_bytes = 0
    if do_index:
        rc_i, out_i, err_i, index_ms, to_i = run_cmd(
            ["fract", "index", str(repo_dir), "--json"], env=env, timeout=timeout
        )
        index_stdout_bytes = len(out_i)
        if to_i or rc_i != 0:
            return {
                "exit_code": rc_i,
                "timed_out": to_i,
                "latency_ms": index_ms,
                "index_ms": index_ms,
                "query_ms": 0,
                "stdout_bytes": index_stdout_bytes,
                "claimed_exact": False,
                "abstained": True,
                "provenance": "phantom_index_failed",
                "escalation_reasons": ["index_failed"],
                "error_code": "timeout" if to_i else "index_failed",
                "found": set(),
                "extra": {
                    "index_stdout_bytes": index_stdout_bytes,
                    "stderr_tail": err_i.decode("utf-8", errors="replace")[-300:],
                },
            }

    symbol = task["symbol_phantom"]
    rc_imp, out_imp, err_imp, imp_ms, to_imp = run_cmd(
        ["fract", "impact", symbol, "--repo", str(repo_dir), "--depth", "1", "--json"],
        env=env,
        timeout=timeout,
    )
    rc_cal, out_cal, err_cal, cal_ms, to_cal = run_cmd(
        [
            "fract",
            "callers",
            symbol,
            "--repo",
            str(repo_dir),
            "--max-tokens",
            str(max_tokens),
            "--json",
        ],
        env=env,
        timeout=timeout,
    )
    query_ms = imp_ms + cal_ms
    total_ms = index_ms + query_ms
    query_stdout_bytes = len(out_imp) + len(out_cal)
    timed_out = to_imp or to_cal

    imp_json: dict[str, Any] = {}
    cal_json: dict[str, Any] = {}
    try:
        imp_json = json.loads(out_imp.decode("utf-8")) if out_imp else {}
    except Exception:
        pass
    try:
        cal_json = json.loads(out_cal.decode("utf-8")) if out_cal else {}
    except Exception:
        pass

    imp_ok = (rc_imp == 0) and bool(imp_json.get("ok"))
    cal_ok = (rc_cal == 0) and bool(cal_json.get("ok"))
    found: set[tuple[str, int]] = set()
    truncated = False
    reasons_list: list[str] = []
    parse_skipped = 0
    exact_flag = False
    raw_exact_flag = False
    error_code: str | None = None

    if imp_ok:
        data_imp = imp_json.get("data", {})
        raw_exact_flag = bool(data_imp.get("exact"))
        exact_flag = bool(data_imp.get("intra_repo_exact", raw_exact_flag))
        for r in data_imp.get("reasons", []):
            r_name = r.get("reason") if isinstance(r, dict) else str(r)
            if r_name:
                reasons_list.append(r_name)
                if r_name == "parse_skipped_files":
                    cnt = r.get("count") if isinstance(r, dict) else None
                    parse_skipped = int(cnt) if isinstance(cnt, int) else 1
    else:
        err_obj = imp_json.get("error") or {}
        error_code = (
            "timeout"
            if timed_out
            else err_obj.get("kind") or f"impact_exit_{rc_imp}"
        )
        reasons_list.append(error_code)

    if cal_ok:
        data_cal = cal_json.get("data", {})
        truncated = bool(data_cal.get("truncated"))
        for hit in data_cal.get("hits", []):
            p = hit.get("path")
            l = hit.get("line")
            if p is not None and l is not None:
                found.add((norm_rel_path(str(p), repo_dir), int(l)))
        if truncated:
            reasons_list.append("callers_truncated")
    elif imp_ok:
        # Fallback to impact site_path/site_line if callers command failed unexpectedly.
        data_imp = imp_json.get("data", {})
        for grp in data_imp.get("groups", []):
            if grp.get("depth") == 1:
                for hit in grp.get("hits", []):
                    p = hit.get("site_path")
                    l = hit.get("site_line")
                    if p is not None and l is not None:
                        found.add((norm_rel_path(str(p), repo_dir), int(l)))
        for hit in data_imp.get("tests", []):
            if hit.get("depth") == 1:
                p = hit.get("site_path")
                l = hit.get("site_line")
                if p is not None and l is not None:
                    found.add((norm_rel_path(str(p), repo_dir), int(l)))
        err_obj = cal_json.get("error") or {}
        if not error_code:
            error_code = err_obj.get("kind") or f"callers_exit_{rc_cal}"

    claimed_exact = bool(
        imp_ok and cal_ok and exact_flag and (parse_skipped == 0) and (not truncated)
    )
    abstained = bool(not claimed_exact)
    exit_code = 0 if (imp_ok and cal_ok and not timed_out) else (rc_imp if rc_imp != 0 else rc_cal)

    return {
        "exit_code": exit_code,
        "timed_out": timed_out,
        "latency_ms": total_ms,
        "index_ms": index_ms,
        "query_ms": query_ms,
        "phase1_ms": None,
        "phase2_ms": None,
        "sirius_cold_start_ms": None,
        "stdout_bytes": query_stdout_bytes,
        "claimed_exact": claimed_exact,
        "abstained": abstained,
        "provenance": "phantom_exact" if claimed_exact else "phantom_inexact",
        "escalated": False,
        "escalation_reasons": sorted(set(reasons_list)),
        "error_code": error_code,
        "found": found,
        "extra": {
            "index_stdout_bytes": index_stdout_bytes,
            "impact_ms": imp_ms,
            "callers_ms": cal_ms,
            "raw_exact": raw_exact_flag,
            "intra_repo_exact": exact_flag,
            "parse_skipped_files": parse_skipped,
            "fract_truncated": truncated,
            "stderr_tail": sanitize_text(
                err_imp.decode("utf-8", errors="replace")[-150:]
                + err_cal.decode("utf-8", errors="replace")[-150:],
                repo_dir,
            ),
        },
    }


def run_sirius_arm(
    task: dict[str, Any],
    repo_dir: Path,
    *,
    mode: str,
    timeout: int,
    budget: int,
) -> dict[str, Any]:
    cmd = [
        "sirius",
        "impact",
        task["symbol_sirius"],
        "-r",
        str(repo_dir),
        "--lang",
        task["lang"],
        "--strict-provenance",
        "--budget",
        str(budget),
    ]
    env = os.environ.copy()
    if mode == "cold":
        cmd.append("--no-daemon")
        env["SIRIUS_NO_DAEMON"] = "1"
        env["SIRIUS_TS_DAEMON"] = "0"

    rc, out, err, elapsed_ms, timed_out = run_cmd(cmd, env=env, timeout=timeout)
    payload: dict[str, Any] = {}
    raw_json = out if out.strip() else err
    try:
        payload = json.loads(raw_json.decode("utf-8")) if raw_json else {}
    except Exception:
        pass

    ok = (rc == 0) and bool(payload.get("ok"))
    provenance = payload.get("provenance")
    code = payload.get("code")
    cold_start_ms = payload.get("cold_start_ms")
    total_refs = payload.get("total_references")
    shown_refs = payload.get("shown_references")
    found: set[tuple[str, int]] = set()
    if ok:
        for ref in payload.get("references", []):
            p = ref.get("file")
            l = ref.get("line")
            if p is not None and l is not None:
                found.add((norm_rel_path(str(p), repo_dir), int(l)))

    budget_complete = (
        total_refs is None
        or shown_refs is None
        or int(shown_refs) >= int(total_refs)
    )
    claimed_exact = bool(
        ok and (provenance in EXACT_SIRIUS_PROVENANCES) and budget_complete
    )
    abstained = bool((not ok) and (code == "workspace_unresolved"))
    error_code = "timeout" if timed_out else (None if ok else (code or f"sirius_exit_{rc}"))

    return {
        "exit_code": rc,
        "timed_out": timed_out,
        "latency_ms": elapsed_ms,
        "index_ms": None,
        "query_ms": elapsed_ms,
        "phase1_ms": None,
        "phase2_ms": None,
        "sirius_cold_start_ms": int(cold_start_ms) if isinstance(cold_start_ms, int) else None,
        "stdout_bytes": len(out),
        "claimed_exact": claimed_exact,
        "abstained": abstained,
        "provenance": provenance if ok else (code or "error"),
        "escalated": False,
        "escalation_reasons": [],
        "error_code": error_code,
        "found": found,
        "extra": {
            "total_references": total_refs,
            "shown_references": shown_refs,
            "budget_complete": budget_complete,
            "message": sanitize_text(payload.get("message"), repo_dir),
            "stderr_tail": sanitize_text(err.decode("utf-8", errors="replace")[-200:], repo_dir),
        },
    }


def make_row(
    run_id: str,
    task: dict[str, Any],
    *,
    arm: str,
    mode: str,
    tool_versions: dict[str, Any],
    toolchain: dict[str, Any],
    res: dict[str, Any],
) -> dict[str, Any]:
    expected = expected_site_set(task)
    grades = grade_sites(
        res["found"],
        expected,
        expected_mode=task["expected_mode"],
        claimed_exact=res["claimed_exact"],
        abstained=res["abstained"],
        exit_code=res["exit_code"],
        timed_out=res["timed_out"],
    )
    extra = dict(res.get("extra") or {})
    extra["missed_sites"] = grades["missed_sites"]
    extra["extra_sites"] = grades["extra_sites"]
    return {
        "run_id": run_id,
        "repo": task["repo"],
        "commit": task["commit"],
        "lang": task["lang"],
        "bucket": task["bucket"],
        "case_id": task["case_id"],
        "expected_mode": task["expected_mode"],
        "arm": arm,
        "mode": mode,
        "tool_versions": tool_versions,
        "toolchain": toolchain,
        "exit_code": res["exit_code"],
        "timed_out": res["timed_out"],
        "latency_ms": res["latency_ms"],
        "index_ms": res.get("index_ms"),
        "query_ms": res.get("query_ms"),
        "phase1_ms": res.get("phase1_ms"),
        "phase2_ms": res.get("phase2_ms"),
        "sirius_cold_start_ms": res.get("sirius_cold_start_ms"),
        "stdout_bytes": res["stdout_bytes"],
        "claimed_exact": res["claimed_exact"],
        "abstained": res["abstained"],
        "provenance": res["provenance"],
        "escalated": res["escalated"],
        "escalation_reasons": res["escalation_reasons"],
        "callers_found": grades["callers_found"],
        "expected_count": grades["expected_count"],
        "tp": grades["tp"],
        "fp": grades["fp"],
        "fn": grades["fn"],
        "precision": grades["precision"],
        "recall": grades["recall"],
        "exact_set_pass": grades["exact_set_pass"],
        "false_confidence": grades["false_confidence"],
        "safe_abstention": grades["safe_abstention"],
        "error_code": res["error_code"],
        "extra": extra,
    }


def start_sirius_daemon(repo_dir: Path, task: dict[str, Any], timeout: int, budget: int) -> bool:
    run_cmd(["sirius", "daemon", "stop"], timeout=15)
    # Running `sirius impact` without `--no-daemon` auto-spawns and prewarms the singleton
    # broker daemon (rust-analyzer for Rust; per-user Unix-socket TS daemon for TypeScript).
    rc_w, _, _, _, to_w = run_cmd(
        [
            "sirius",
            "impact",
            task["symbol_sirius"],
            "-r",
            str(repo_dir),
            "--lang",
            task["lang"],
            "--strict-provenance",
            "--budget",
            str(budget),
        ],
        timeout=max(timeout, 90),
    )
    if to_w or rc_w != 0:
        return False
    rc_s, out_s, _, _, _ = run_cmd(["sirius", "daemon", "status"], timeout=10)
    if rc_s != 0:
        return False
    try:
        st = json.loads(out_s.decode("utf-8"))
        if not st.get("ok"):
            return False
        if task["lang"] == "typescript":
            return bool(st.get("ts_daemon", {}).get("running", False))
        return bool(st.get("running", False))
    except Exception:
        return False


def stop_sirius_daemon() -> None:
    run_cmd(["sirius", "daemon", "stop"], timeout=15)


def combine_hybrid(
    p1: dict[str, Any],
    p2: dict[str, Any] | None,
) -> dict[str, Any]:
    if p2 is None:
        return {
            **p1,
            "phase1_ms": p1["latency_ms"],
            "phase2_ms": 0,
            "escalated": False,
        }
    # Authoritative output is Phase 2 (sirius); hybrid double-abstention holds automatically
    # because p2["claimed_exact"] is False and p2["abstained"] is True on workspace_unresolved.
    return {
        "exit_code": p2["exit_code"],
        "timed_out": bool(p1["timed_out"] or p2["timed_out"]),
        "latency_ms": p1["latency_ms"] + p2["latency_ms"],
        "index_ms": p1.get("index_ms"),
        "query_ms": (p1.get("query_ms") or 0) + (p2.get("query_ms") or 0),
        "phase1_ms": p1["latency_ms"],
        "phase2_ms": p2["latency_ms"],
        "sirius_cold_start_ms": p2.get("sirius_cold_start_ms"),
        "stdout_bytes": p1["stdout_bytes"] + p2["stdout_bytes"],
        "claimed_exact": p2["claimed_exact"],
        "abstained": p2["abstained"],
        "provenance": p2["provenance"],
        "escalated": True,
        "escalation_reasons": p1["escalation_reasons"],
        "error_code": p2["error_code"],
        "found": p2["found"],
        "extra": {
            "phase1_provenance": p1["provenance"],
            "phase1_stdout_bytes": p1["stdout_bytes"],
            "phase2_stdout_bytes": p2["stdout_bytes"],
            **(p2.get("extra") or {}),
        },
    }


def main() -> int:
    ap = argparse.ArgumentParser(description="Stage A deterministic Sirius x Phantom runner")
    ap.add_argument("--tasks", type=Path, required=True)
    ap.add_argument("--repos-dir", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--cases", type=str, default="", help="Comma-separated case_ids to run")
    ap.add_argument(
        "--arms",
        type=str,
        default="rg,phantom,sirius,hybrid",
        help="Comma-separated arms",
    )
    ap.add_argument("--timeout", type=int, default=60)
    ap.add_argument("--budget", type=int, default=100000)
    args = ap.parse_args()

    doc = json.loads(args.tasks.read_text(encoding="utf-8"))
    tasks = doc["tasks"]
    wanted_cases = {c.strip() for c in args.cases.split(",") if c.strip()}
    if wanted_cases:
        tasks = [t for t in tasks if t["case_id"] in wanted_cases]
    arms = [a.strip() for a in args.arms.split(",") if a.strip()]

    tool_versions, toolchain = probe_versions()
    run_id = now_iso()
    rows: list[dict[str, Any]] = []

    for task in tasks:
        base_repo_dir = (args.repos_dir / task["checkout"]).resolve()
        verify_repo(base_repo_dir, task["commit"])
        print(f"[stage-a] case={task['case_id']} repo={task['repo']}@{task['commit'][:8]}", flush=True)

        with prepared_worktree(base_repo_dir, task) as repo_dir:
            # 1. rg baseline
            if "rg" in arms:
                res = run_rg_arm(task, repo_dir, args.timeout)
                row = make_row(
                    run_id, task, arm="rg", mode="na",
                    tool_versions=tool_versions, toolchain=toolchain, res=res,
                )
                rows.append(row)
                print(f"  rg       na    ms={row['latency_ms']:>5} exact={row['exact_set_pass']} tp={row['tp']}/{row['expected_count']} fp={row['fp']}", flush=True)

            # 2. phantom (cold + warm) using an isolated temp PHANTOM_FRACTAL_DATA dir per task
            phantom_cold: dict[str, Any] | None = None
            phantom_warm: dict[str, Any] | None = None
            with tempfile.TemporaryDirectory(prefix=f"phantom-stage-a-{task['case_id']}-") as tmpdir:
                data_dir = Path(tmpdir)
                if "phantom" in arms or "hybrid" in arms:
                    phantom_cold = run_phantom_query(
                        task, repo_dir, data_dir, do_index=True, timeout=args.timeout
                    )
                    phantom_warm = run_phantom_query(
                        task, repo_dir, data_dir, do_index=False, timeout=args.timeout
                    )
                if "phantom" in arms and phantom_cold and phantom_warm:
                    for mode_name, pres in (("cold", phantom_cold), ("warm", phantom_warm)):
                        row = make_row(
                            run_id, task, arm="phantom", mode=mode_name,
                            tool_versions=tool_versions, toolchain=toolchain, res=pres,
                        )
                        rows.append(row)
                        print(
                            f"  phantom  {mode_name:<5} ms={row['latency_ms']:>5} (idx={row['index_ms']} q={row['query_ms']}) "
                            f"claimed={row['claimed_exact']} exact={row['exact_set_pass']} fcr={row['false_confidence']} "
                            f"safe_abs={row['safe_abstention']} tp={row['tp']}/{row['expected_count']} fp={row['fp']}",
                            flush=True,
                        )

                # 3. sirius (cold; plus warm daemon for Rust where broker exists)
                sirius_cold: dict[str, Any] | None = None
                sirius_warm: dict[str, Any] | None = None
                if "sirius" in arms or "hybrid" in arms:
                    stop_sirius_daemon()
                    sirius_cold = run_sirius_arm(
                        task, repo_dir, mode="cold", timeout=args.timeout, budget=args.budget
                    )
                    if "sirius" in arms:
                        row = make_row(
                            run_id, task, arm="sirius", mode="cold",
                            tool_versions=tool_versions, toolchain=toolchain, res=sirius_cold,
                        )
                        rows.append(row)
                        print(
                            f"  sirius   cold  ms={row['latency_ms']:>5} prov={row['provenance']} "
                            f"claimed={row['claimed_exact']} exact={row['exact_set_pass']} fcr={row['false_confidence']} "
                            f"safe_abs={row['safe_abstention']} tp={row['tp']}/{row['expected_count']} fp={row['fp']}",
                            flush=True,
                        )

                    if task["lang"] in ("rust", "typescript"):
                        try:
                            if start_sirius_daemon(repo_dir, task, args.timeout, args.budget):
                                sirius_warm = run_sirius_arm(
                                    task, repo_dir, mode="warm", timeout=args.timeout, budget=args.budget
                                )
                                if "sirius" in arms:
                                    row = make_row(
                                        run_id, task, arm="sirius", mode="warm",
                                        tool_versions=tool_versions, toolchain=toolchain, res=sirius_warm,
                                    )
                                    rows.append(row)
                                    print(
                                        f"  sirius   warm  ms={row['latency_ms']:>5} prov={row['provenance']} "
                                        f"claimed={row['claimed_exact']} exact={row['exact_set_pass']} fcr={row['false_confidence']} "
                                        f"safe_abs={row['safe_abstention']} tp={row['tp']}/{row['expected_count']} fp={row['fp']}",
                                        flush=True,
                                    )
                        finally:
                            stop_sirius_daemon()

                # 4. hybrid (cold and warm)
                if "hybrid" in arms and phantom_cold and phantom_warm:
                    h_cold_p2 = None if phantom_cold["claimed_exact"] else sirius_cold
                    h_cold = combine_hybrid(phantom_cold, h_cold_p2)
                    row_hc = make_row(
                        run_id, task, arm="hybrid", mode="cold",
                        tool_versions=tool_versions, toolchain=toolchain, res=h_cold,
                    )
                    rows.append(row_hc)
                    print(
                        f"  hybrid   cold  ms={row_hc['latency_ms']:>5} esc={row_hc['escalated']} "
                        f"claimed={row_hc['claimed_exact']} exact={row_hc['exact_set_pass']} fcr={row_hc['false_confidence']} "
                        f"safe_abs={row_hc['safe_abstention']} tp={row_hc['tp']}/{row_hc['expected_count']} fp={row_hc['fp']}",
                        flush=True,
                    )

                    p2_for_warm = sirius_warm if sirius_warm is not None else sirius_cold
                    h_warm_p2 = None if phantom_warm["claimed_exact"] else p2_for_warm
                    h_warm = combine_hybrid(phantom_warm, h_warm_p2)
                    row_hw = make_row(
                        run_id, task, arm="hybrid", mode="warm",
                        tool_versions=tool_versions, toolchain=toolchain, res=h_warm,
                    )
                    rows.append(row_hw)
                    print(
                        f"  hybrid   warm  ms={row_hw['latency_ms']:>5} esc={row_hw['escalated']} "
                        f"claimed={row_hw['claimed_exact']} exact={row_hw['exact_set_pass']} fcr={row_hw['false_confidence']} "
                        f"safe_abs={row_hw['safe_abstention']} tp={row_hw['tp']}/{row_hw['expected_count']} fp={row_hw['fp']}",
                        flush=True,
                    )

    args.out.parent.mkdir(parents=True, exist_ok=True)
    with args.out.open("w", encoding="utf-8") as fh:
        for row in rows:
            fh.write(json.dumps(row, sort_keys=False) + "\n")
    print(f"[stage-a] wrote {len(rows)} rows to {args.out}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
