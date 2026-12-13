#!/usr/bin/env python3
"""Stage B live-agent pilot runner (Sirius x Phantom).

Zero external dependencies (Python 3 stdlib only).

Four strictly isolated arms, identical prompt structure, differing only in
the tool allowlist:

    rg       base tools only
    phantom  base + phantom_where / phantom_impact / phantom_callers
    sirius   base + sirius_sigs / sirius_lookup / sirius_impact / sirius_check
    hybrid   base + hybrid_impact (phantom fast pass, escalate to sirius when
             intra-repo exactness is not provable) + sirius_check

Isolation is enforced twice: a JSON-schema tool allowlist in the request and a
per-session restricted ``PATH`` (only the arm's binaries are symlinked in), so an
``rg`` session cannot resolve ``fract`` or ``sirius`` even by accident.

Each session gets a disposable APFS-cloned worktree and its own
``PHANTOM_FRACTAL_DATA`` directory. Everything is cleaned in ``finally``.

Keys never touch a command line or disk: pass ``--api-key-env NAME`` or
``--api-key-stdin``. The key is held only in memory and never serialised.

Example (on the benchmark host, key on stdin)::

    COMMAND_CODE_KEY=... python3 run_stage_b.py \
        --tasks tasks_stage_b.json --repos-dir ~/repos \
        --out results_stage_b.jsonl --base-url https://api.example.com/v1 \
        --model meta/muse-ember-1.1:free --api-key-env COMMAND_CODE_KEY \
        --replicates 3
"""

from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import random
import re
import shutil
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any

import verify_stage_b as verifier

BASE_TOOLS = ("read_file", "list_files", "edit_file", "rg_search", "run_verify")
ARM_TOOLS: dict[str, tuple[str, ...]] = {
    "rg": BASE_TOOLS,
    "phantom": BASE_TOOLS + ("phantom_where", "phantom_impact", "phantom_callers"),
    "sirius": BASE_TOOLS + ("sirius_sigs", "sirius_lookup", "sirius_impact", "sirius_check"),
    "hybrid": BASE_TOOLS + ("hybrid_impact", "sirius_check"),
}

PHANTOM_BINS = ("fract", "phantom-fractal")
SIRIUS_BINS = (
    "sirius",
    "sirius-go-helper",
    "sirius-adapter-typescript",
    "sirius-typescript",
    "sirius-mcp",
)
COMMON_BINS = (
    "rg",
    "git",
    "node",
    "npm",
    "npx",
    "cargo",
    "rustc",
    "rustup",
    "rust-analyzer",
    "rustfmt",
    "go",
    "gofmt",
    "python3",
    "bash",
    "sh",
)

SYSTEM_PATH = ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]

TOOL_RESULT_LIMIT = 20000
DEFAULT_USER_AGENT = "sirius-stage-b-pilot/1.0"
MYSTERY_SYSTEM = (
    "You are a careful refactoring agent. You work inside a disposable git worktree of a "
    "real repository. Complete the requested rename exactly, keep the change minimal, and "
    "do not touch unrelated files, shadowed symbols, tests, or documentation. Use the tools "
    "provided and verify your work before finishing. When you are done, reply with a short "
    "summary of the files you changed and stop calling tools. If the task cannot be "
    "completed, say so plainly instead of guessing."
)


# --------------------------------------------------------------------------
# utilities
# --------------------------------------------------------------------------


def now_iso() -> str:
    return dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def sh(
    argv: list[str],
    *,
    cwd: Path | None = None,
    env: dict[str, str] | None = None,
    timeout: float = 120,
    stdin_data: bytes | None = None,
) -> dict[str, Any]:
    t0 = time.perf_counter()
    try:
        proc = subprocess.run(
            argv,
            cwd=str(cwd) if cwd else None,
            env=env,
            input=stdin_data,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            timeout=timeout,
            check=False,
        )
        return {
            "rc": proc.returncode,
            "timed_out": False,
            "ms": int(round((time.perf_counter() - t0) * 1000)),
            "out": proc.stdout or b"",
            "err": proc.stderr or b"",
        }
    except FileNotFoundError as exc:
        return {
            "rc": 127,
            "timed_out": False,
            "ms": int(round((time.perf_counter() - t0) * 1000)),
            "out": b"",
            "err": str(exc).encode(),
        }
    except subprocess.TimeoutExpired as exc:
        return {
            "rc": None,
            "timed_out": True,
            "ms": int(round((time.perf_counter() - t0) * 1000)),
            "out": exc.stdout or b"",
            "err": exc.stderr or b"",
        }


def decode(blob: bytes) -> str:
    return blob.decode("utf-8", errors="replace")


def real(path: str | os.PathLike[str]) -> str:
    return os.path.realpath(str(path))


# --------------------------------------------------------------------------
# HTTP (openai-compatible) with bounded backoff
# --------------------------------------------------------------------------


class ApiError(RuntimeError):
    pass


def post_chat(
    *,
    base_url: str,
    model: str,
    api_key: str,
    messages: list[dict[str, Any]],
    tools: list[dict[str, Any]],
    extra_headers: dict[str, str],
    timeout_s: float,
    seed: int | None,
    user_agent: str = DEFAULT_USER_AGENT,
    max_retries: int = 4,
) -> dict[str, Any]:
    url = base_url.rstrip("/") + "/chat/completions"
    payload: dict[str, Any] = {
        "model": model,
        "messages": messages,
        "tools": tools,
        "tool_choice": "auto",
        "temperature": 0,
    }
    if seed is not None:
        payload["seed"] = seed
    body = json.dumps(payload).encode("utf-8")
    headers = {
        "Content-Type": "application/json",
        "Authorization": f"Bearer {api_key}",
        "User-Agent": user_agent,
        **extra_headers,
    }
    attempt = 0
    while True:
        req = urllib.request.Request(url, data=body, headers=headers, method="POST")
        try:
            with urllib.request.urlopen(req, timeout=timeout_s) as resp:
                return json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            status = exc.code
            retryable = status in (408, 409, 425, 429, 500, 502, 503, 504)
            if not retryable or attempt >= max_retries:
                detail = decode(exc.read() or b"")[:400]
                raise ApiError(f"http_{status}: {detail}") from None
            retry_after = exc.headers.get("Retry-After") if exc.headers else None
            attempt += 1
            time.sleep(_backoff(attempt, retry_after))
        except (urllib.error.URLError, TimeoutError) as exc:
            if attempt >= max_retries:
                raise ApiError(f"transport: {exc}") from None
            attempt += 1
            time.sleep(_backoff(attempt, None))


def _backoff(attempt: int, retry_after: str | None) -> float:
    if retry_after:
        try:
            return min(float(retry_after), 30.0)
        except ValueError:
            pass
    return float(min(2 ** (attempt - 1), 30))


# --------------------------------------------------------------------------
# tools
# --------------------------------------------------------------------------


TOOL_SPECS: dict[str, dict[str, Any]] = {
    "read_file": {
        "description": "Read a text file inside the worktree. Returns numbered lines.",
        "parameters": {
            "type": "object",
            "properties": {
                "path": {"type": "string", "description": "Repo-relative path"},
                "offset": {"type": "integer", "description": "1-based first line"},
                "limit": {"type": "integer", "description": "Max lines (default 400)"},
            },
            "required": ["path"],
            "additionalProperties": False,
        },
    },
    "list_files": {
        "description": "List files under a directory of the worktree (build and vendor dirs skipped).",
        "parameters": {
            "type": "object",
            "properties": {
                "path": {"type": "string", "description": "Repo-relative directory (default .)"},
                "depth": {"type": "integer", "description": "Max depth (default 2)"},
            },
            "required": [],
            "additionalProperties": False,
        },
    },
    "edit_file": {
        "description": "Replace exact text in a file. `old` must be unique unless replace_all is true.",
        "parameters": {
            "type": "object",
            "properties": {
                "path": {"type": "string"},
                "old": {"type": "string"},
                "new": {"type": "string"},
                "replace_all": {"type": "boolean"},
            },
            "required": ["path", "old", "new"],
            "additionalProperties": False,
        },
    },
    "rg_search": {
        "description": "Regex search across the worktree. Returns file:line:text.",
        "parameters": {
            "type": "object",
            "properties": {
                "pattern": {"type": "string"},
                "glob": {"type": "string", "description": "Optional rg glob, e.g. '*.ts'"},
                "max_results": {"type": "integer"},
            },
            "required": ["pattern"],
            "additionalProperties": False,
        },
    },
    "run_verify": {
        "description": "Run the task's pinned verification commands (all, or one by index).",
        "parameters": {
            "type": "object",
            "properties": {"index": {"type": "integer"}},
            "required": [],
            "additionalProperties": False,
        },
    },
    "phantom_where": {
        "description": "Where is a symbol defined (Phantom index).",
        "parameters": {
            "type": "object",
            "properties": {"symbol": {"type": "string"}},
            "required": ["symbol"],
            "additionalProperties": False,
        },
    },
    "phantom_impact": {
        "description": (
            "What a change to a symbol reaches (Phantom impact, depth 1-5). "
            "Accepted symbol forms: bare name (`mergeHeaders`), qualified name "
            "(`Type::method`), or `path:line`. Do not pass `file.ts::Name`."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "symbol": {"type": "string"},
                "depth": {"type": "integer"},
            },
            "required": ["symbol"],
            "additionalProperties": False,
        },
    },
    "phantom_callers": {
        "description": "Resolved call sites of a symbol (Phantom callers).",
        "parameters": {
            "type": "object",
            "properties": {"symbol": {"type": "string"}},
            "required": ["symbol"],
            "additionalProperties": False,
        },
    },
    "sirius_sigs": {
        "description": "Compact API skeleton for a path scope (Sirius sigs).",
        "parameters": {
            "type": "object",
            "properties": {"scope": {"type": "string"}},
            "required": [],
            "additionalProperties": False,
        },
    },
    "sirius_lookup": {
        "description": "Focused symbol view with semantic callers (Sirius explain --with-impact).",
        "parameters": {
            "type": "object",
            "properties": {"symbol": {"type": "string"}},
            "required": ["symbol"],
            "additionalProperties": False,
        },
    },
    "sirius_impact": {
        "description": (
            "Provenance-tagged callers and references (Sirius impact --strict-provenance). "
            "Accepted symbol forms: bare name (`mergeHeaders`), qualified name "
            "(`Type::method`), or `path:line` such as `source/utils/merge.ts:73`. "
            "`file.ts::Name` is NOT accepted by Sirius; use `path:line` instead."
        ),
        "parameters": {
            "type": "object",
            "properties": {"symbol": {"type": "string"}},
            "required": ["symbol"],
            "additionalProperties": False,
        },
    },
    "sirius_check": {
        "description": "Normalized compiler diagnostics for the worktree (Sirius check).",
        "parameters": {
            "type": "object",
            "properties": {"scope": {"type": "string"}},
            "required": [],
            "additionalProperties": False,
        },
    },
    "hybrid_impact": {
        "description": "Phantom fast pass; escalates to Sirius only when Phantom cannot prove intra-repo exactness.",
        "parameters": {
            "type": "object",
            "properties": {"symbol": {"type": "string"}},
            "required": ["symbol"],
            "additionalProperties": False,
        },
    },
}


def tool_specs(names: tuple[str, ...]) -> list[dict[str, Any]]:
    return [
        {"type": "function", "function": {"name": name, **TOOL_SPECS[name]}}
        for name in names
    ]


SKIP_DIRS = {".git", "node_modules", "target", "dist", "distribution", "coverage", ".next", "vendor"}


class Session:
    """One (task, arm, replicate) run in a disposable worktree."""

    def __init__(
        self,
        *,
        task: dict[str, Any],
        arm: str,
        worktree: Path,
        env: dict[str, str],
        phantom_data: Path,
        budget: int,
        tool_timeout_s: float,
        bin_dir: Path,
        trace,
    ) -> None:
        self.task = task
        self.arm = arm
        self.worktree = worktree.resolve()
        self.env = env
        self.phantom_data = phantom_data
        self.budget = budget
        self.tool_timeout_s = tool_timeout_s
        self.bin_dir = bin_dir
        self.trace = trace
        self.tool_ms = 0
        self.tool_calls = 0
        self.tool_stdout_bytes = 0
        self.by_name: dict[str, int] = {}
        self.violations: list[dict[str, Any]] = []
        self.cross_arm_violations = 0
        self.escalated = False
        self.escalation_reasons: list[str] = []
        self.phantom_index_ms: int | None = None

    # ---- confinement -------------------------------------------------
    def _resolve(self, path: str) -> Path:
        candidate = (self.worktree / str(path)).resolve()
        root = str(self.worktree)
        if candidate != Path(root) and not str(candidate).startswith(root + os.sep):
            raise ValueError(f"path escapes worktree: {path}")
        return candidate

    def _rel(self, path: Path) -> str:
        return path.relative_to(self.worktree).as_posix()

    # ---- base tools --------------------------------------------------
    def read_file(self, args: dict[str, Any]) -> dict[str, Any]:
        path = self._resolve(args["path"])
        if not path.is_file():
            raise ValueError(f"not a file: {args['path']}")
        lines = path.read_text(encoding="utf-8", errors="replace").splitlines()
        offset = max(int(args.get("offset") or 1), 1)
        limit = min(max(int(args.get("limit") or 400), 1), 2000)
        chunk = lines[offset - 1 : offset - 1 + limit]
        body = "\n".join(f"{offset + i:>6}\t{line}" for i, line in enumerate(chunk))
        if offset - 1 + limit < len(lines):
            body += f"\n… ({len(lines) - (offset - 1 + limit)} more lines)"
        return {"ok": True, "path": self._rel(path), "lines": len(lines), "content": body}

    def list_files(self, args: dict[str, Any]) -> dict[str, Any]:
        base = self._resolve(args.get("path") or ".")
        depth = min(max(int(args.get("depth") or 2), 1), 6)
        entries: list[str] = []
        for dirpath, dirnames, filenames in os.walk(base):
            here = Path(dirpath)
            rel_depth = len(here.relative_to(base).parts)
            dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS)
            if rel_depth >= depth:
                dirnames[:] = []
            for name in sorted(filenames):
                entries.append(self._rel(here / name))
            if len(entries) > 2000:
                break
        return {"ok": True, "count": len(entries), "files": entries[:2000]}

    def edit_file(self, args: dict[str, Any]) -> dict[str, Any]:
        path = self._resolve(args["path"])
        if not path.is_file():
            raise ValueError(f"not a file: {args['path']}")
        text = path.read_text(encoding="utf-8")
        old = args["old"]
        new = args["new"]
        count = text.count(old)
        if count == 0:
            raise ValueError("old text not found")
        if count > 1 and not args.get("replace_all"):
            raise ValueError(f"old text matches {count} times; add context or set replace_all")
        updated = text.replace(old, new) if args.get("replace_all") else text.replace(old, new, 1)
        path.write_text(updated, encoding="utf-8")
        return {"ok": True, "path": self._rel(path), "replacements": count if args.get("replace_all") else 1}

    def rg_search(self, args: dict[str, Any]) -> dict[str, Any]:
        pattern = args["pattern"]
        max_results = min(max(int(args.get("max_results") or 50), 1), 400)
        argv = ["rg", "-n", "--no-heading", "--color=never", "-m", str(max_results)]
        if args.get("glob"):
            argv += ["-g", str(args["glob"])]
        argv += [pattern, "."]
        res = sh(argv, cwd=self.worktree, env=self.env, timeout=self.tool_timeout_s)
        if res["rc"] == 127:
            return self._py_search(pattern, args.get("glob"), max_results)
        lines = decode(res["out"]).splitlines()
        trimmed = [line for line in lines if not any(f"/{d}/" in line for d in SKIP_DIRS)][:max_results]
        return {"ok": res["rc"] in (0, 1), "rc": res["rc"], "matches": trimmed, "truncated": len(trimmed) >= max_results}

    def _py_search(self, pattern: str, glob: str | None, max_results: int) -> dict[str, Any]:
        rx = re.compile(pattern)
        import fnmatch as _fn

        hits: list[str] = []
        for dirpath, dirnames, filenames in os.walk(self.worktree):
            dirnames[:] = [d for d in dirnames if d not in SKIP_DIRS]
            for name in sorted(filenames):
                rel = Path(dirpath, name).relative_to(self.worktree).as_posix()
                if glob and not _fn.fnmatch(rel, glob):
                    continue
                try:
                    text = Path(dirpath, name).read_text(encoding="utf-8", errors="replace")
                except OSError:
                    continue
                for lineno, line in enumerate(text.splitlines(), start=1):
                    if rx.search(line):
                        hits.append(f"{rel}:{lineno}:{line.strip()[:200]}")
                        if len(hits) >= max_results:
                            return {"ok": True, "rc": 0, "matches": hits, "truncated": True}
        return {"ok": True, "rc": 1, "matches": hits, "truncated": False}

    def run_verify(self, args: dict[str, Any]) -> dict[str, Any]:
        commands = ((self.task.get("verifier") or {}).get("commands")) or []
        if "index" in args:
            idx = int(args["index"])
            if idx < 0 or idx >= len(commands):
                raise ValueError(f"index out of range (0..{len(commands) - 1})")
            commands = [commands[idx]]
        results = []
        for spec in commands:
            cwd = self.worktree / str(spec.get("cwd") or ".")
            res = sh(
                list(spec["argv"]),
                cwd=cwd,
                env=self.env,
                timeout=float(spec.get("timeout_s", 900)),
            )
            results.append(
                {
                    "id": spec.get("id"),
                    "argv": spec["argv"],
                    "rc": res["rc"],
                    "timed_out": res["timed_out"],
                    "ms": res["ms"],
                    "tail": decode(res["out"] + res["err"])[-1500:],
                }
            )
        return {"ok": all(r["rc"] == 0 and not r["timed_out"] for r in results), "results": results}

    # ---- phantom tools ------------------------------------------------
    def _phantom_env(self) -> dict[str, str]:
        env = dict(self.env)
        env["PHANTOM_FRACTAL_DATA"] = str(self.phantom_data)
        return env

    def _fract(self, argv: list[str]) -> dict[str, Any]:
        res = sh(argv, cwd=self.worktree, env=self._phantom_env(), timeout=self.tool_timeout_s)
        text = decode(res["out"] or res["err"])
        try:
            payload = json.loads(text)
        except Exception:
            payload = {"ok": False, "raw": text[:4000]}
        payload.setdefault("ok", res["rc"] == 0)
        payload["_rc"] = res["rc"]
        payload["_ms"] = res["ms"]
        return payload

    def phantom_index(self) -> None:
        res = self._fract(["fract", "index", str(self.worktree), "--json"])
        self.phantom_index_ms = res.get("_ms")
        self.trace({"kind": "phantom_index", "ok": res.get("ok"), "ms": res.get("_ms")})

    def phantom_where(self, args: dict[str, Any]) -> dict[str, Any]:
        return self._fract(
            ["fract", "find", str(args["symbol"]), "--repo", str(self.worktree), "--json", "--max-tokens", str(self.budget)]
        )

    def phantom_impact(self, args: dict[str, Any]) -> dict[str, Any]:
        depth = min(max(int(args.get("depth") or 1), 1), 5)
        return self._fract(
            [
                "fract", "impact", str(args["symbol"]), "--repo", str(self.worktree),
                "--depth", str(depth), "--json",
            ]
        )

    def phantom_callers(self, args: dict[str, Any]) -> dict[str, Any]:
        return self._fract(
            [
                "fract", "callers", str(args["symbol"]), "--repo", str(self.worktree),
                "--max-tokens", str(self.budget), "--json",
            ]
        )

    # ---- sirius tools -------------------------------------------------
    def _sirius(self, argv: list[str], timeout: float | None = None) -> dict[str, Any]:
        res = sh(
            argv,
            cwd=self.worktree,
            env=self.env,
            timeout=timeout or self.tool_timeout_s,
        )
        text = decode(res["out"] or res["err"])
        try:
            payload = json.loads(text)
        except Exception:
            payload = {"ok": False, "raw": text[:4000]}
        payload.setdefault("ok", res["rc"] == 0)
        payload["_rc"] = res["rc"]
        payload["_ms"] = res["ms"]
        return payload

    def _sirius_base(self, argv: list[str]) -> list[str]:
        return [
            *argv,
            "-r", str(self.worktree),
            "--lang", str(self.task["symbols"]["lang"]),
            "--budget", str(self.budget),
        ]

    def sirius_impact(self, args: dict[str, Any]) -> dict[str, Any]:
        return self._sirius(
            ["sirius", "impact", str(args["symbol"]), "-r", str(self.worktree),
             "--lang", str(self.task["symbols"]["lang"]), "--strict-provenance",
             "--budget", str(self.budget)]
        )

    def sirius_sigs(self, args: dict[str, Any]) -> dict[str, Any]:
        scope = str(args.get("scope") or ".")
        return self._sirius(self._sirius_base(["sirius", "sigs", scope]))

    def sirius_lookup(self, args: dict[str, Any]) -> dict[str, Any]:
        return self._sirius(
            self._sirius_base(["sirius", "explain", str(args["symbol"]), "--with-impact"])
        )

    def sirius_check(self, args: dict[str, Any]) -> dict[str, Any]:
        scope = args.get("scope")
        argv = ["sirius", "check", "-r", str(self.worktree), "--budget", str(self.budget)]
        if scope:
            argv += ["--scope", str(scope)]
        return self._sirius(argv, timeout=max(self.tool_timeout_s, 600))

    @staticmethod
    def _sirius_symbol(requested: str, phase1: dict[str, Any] | None) -> str:
        """Translate a Phantom-resolved symbol into a form Sirius accepts.

        Sirius takes a bare name, a qualified name, or ``path:line`` — never
        ``file.ts::Name``. Phantom's impact payload resolves the definition to
        ``{path, line}``; when that resolution is missing we strip a
        ``file.ts::`` prefix back to the bare name.
        """
        data = (phase1 or {}).get("data") or {}
        resolved = data.get("symbol") or {}
        path = resolved.get("path")
        line = resolved.get("line")
        if path and line:
            text = str(path)
            if text.startswith("/"):
                try:
                    text = str(Path(text).resolve().relative_to(Path.cwd()))
                except Exception:
                    pass
            return f"{text}:{line}"
        if "::" in requested:
            head, tail = requested.split("::", 1)
            if head.endswith((".ts", ".tsx", ".mts", ".cts", ".js", ".jsx", ".mjs", ".cjs")):
                return tail
        return requested

    def hybrid_impact(self, args: dict[str, Any]) -> dict[str, Any]:
        symbol = str(args["symbol"])
        phase1 = self.phantom_impact({"symbol": symbol, "depth": 1})
        callers = self.phantom_callers({"symbol": symbol})
        data = phase1.get("data") or {}
        reasons: list[str] = []
        intra = data.get("intra_repo_exact", data.get("exact"))
        if not intra:
            reasons.append("intra_repo_inexact")
        skipped = data.get("parse_skipped_files") or 0
        if skipped:
            reasons.append("parse_skipped_files")
        if (callers.get("data") or {}).get("truncated"):
            reasons.append("callers_truncated")
        if not phase1.get("ok") or not callers.get("ok"):
            reasons.append("phantom_error")
        if not reasons:
            return {"ok": True, "escalated": False, "phase1": phase1, "callers": callers}
        sirius_symbol = self._sirius_symbol(symbol, phase1)
        phase2 = self.sirius_impact({"symbol": sirius_symbol})
        self.escalated = True
        self.escalation_reasons = sorted(set(reasons))
        return {
            "ok": bool(phase2.get("ok")),
            "escalated": True,
            "escalation_reasons": self.escalation_reasons,
            "sirius_symbol": sirius_symbol,
            "phase1": phase1,
            "callers": callers,
            "phase2": phase2,
        }

    # ---- dispatch -----------------------------------------------------
    def dispatch(self, name: str, args: dict[str, Any]) -> dict[str, Any]:
        allowed = ARM_TOOLS[self.arm]
        if name not in allowed:
            self.cross_arm_violations += 1
            self.violations.append({"tool": name, "args_keys": sorted(args)})
            self.trace({"kind": "cross_arm_violation", "tool": name})
            return {
                "ok": False,
                "error": f"tool '{name}' is not allowed for the {self.arm} arm",
            }
        fn = getattr(self, name, None)
        if fn is None:
            return {"ok": False, "error": f"unknown tool '{name}'"}
        t0 = time.perf_counter()
        try:
            result = fn(args)
        except Exception as exc:  # noqa: BLE001 - tool boundary
            result = {"ok": False, "error": f"{type(exc).__name__}: {exc}"}
        ms = int(round((time.perf_counter() - t0) * 1000))
        self.tool_ms += ms
        self.tool_calls += 1
        self.by_name[name] = self.by_name.get(name, 0) + 1
        self.trace(
            {
                "kind": "tool",
                "tool": name,
                "ok": bool(result.get("ok")),
                "ms": ms,
                "args_keys": sorted(args),
            }
        )
        return result


# --------------------------------------------------------------------------
# session plumbing
# --------------------------------------------------------------------------


def make_session_bin(arm: str, dest: Path, extra_path: str | None) -> Path:
    dest.mkdir(parents=True, exist_ok=True)
    search = os.pathsep.join(
        [p for p in ([extra_path] if extra_path else []) + [os.environ.get("PATH", ""),
         str(Path.home() / ".cargo" / "bin"), "/opt/homebrew/bin", str(Path.home() / ".local" / "bin"),
         *SYSTEM_PATH] if p]
    )
    wanted = list(COMMON_BINS)
    if arm in ("phantom", "hybrid"):
        wanted += list(PHANTOM_BINS)
    if arm in ("sirius", "hybrid"):
        wanted += list(SIRIUS_BINS)

    def which(name: str) -> str | None:
        for directory in search.split(os.pathsep):
            if not directory:
                continue
            candidate = Path(directory) / name
            if candidate.is_file() and os.access(candidate, os.X_OK):
                return str(candidate)
        return None

    for name in wanted:
        target = which(name)
        if not target:
            continue
        link = dest / name
        if link.exists() or link.is_symlink():
            continue
        try:
            link.symlink_to(target)
        except OSError:
            pass
    return dest


def clone_worktree(src: Path, dst: Path) -> int:
    dst.parent.mkdir(parents=True, exist_ok=True)
    t0 = time.perf_counter()
    res = sh(["cp", "-cR", str(src), str(dst)], timeout=600)
    if res["rc"] != 0:
        if dst.exists():
            shutil.rmtree(dst, ignore_errors=True)
        shutil.copytree(src, dst, symlinks=True)
    return int(round((time.perf_counter() - t0) * 1000))


def broker_preflight(task: dict[str, Any], worktree: Path, env: dict[str, str], budget: int) -> dict[str, Any]:
    """Warm the sirius broker for this worktree and prove it is attached."""
    stop = sh(["sirius", "daemon", "stop"], cwd=worktree, env=env, timeout=60)
    warm = sh(
        [
            "sirius", "impact", str(task["symbols"]["sirius"]),
            "-r", str(worktree), "--lang", str(task["symbols"]["lang"]),
            "--strict-provenance", "--budget", str(budget),
        ],
        cwd=worktree,
        env=env,
        timeout=300,
    )
    status = sh(["sirius", "daemon", "status"], cwd=worktree, env=env, timeout=60)
    payload: dict[str, Any] = {}
    try:
        payload = json.loads(decode(status["out"]) or "{}")
    except Exception:
        payload = {}
    lang = str(task["symbols"]["lang"])
    ts = payload.get("ts_daemon") or {}
    if lang == "typescript":
        running = bool(ts.get("running"))
        active = [real(p) for p in (ts.get("active_workspaces") or [])]
    else:
        running = bool(payload.get("running"))
        active = [real(p) for p in (payload.get("active_workspaces") or [])]
    attached = real(worktree) in active
    toolchain = env.get("RUSTUP_TOOLCHAIN")
    toolchain_ok = toolchain == "1.99.1" if lang == "rust" else True
    ok = bool(running and attached and toolchain_ok and warm["rc"] == 0 and not warm["timed_out"])
    return {
        "ok": ok,
        "running": running,
        "attached": attached,
        "toolchain": toolchain,
        "toolchain_ok": toolchain_ok,
        "active_workspaces": active,
        "warm_rc": warm["rc"],
        "warm_ms": warm["ms"],
        "cold_start_ms": _json_field(warm, "cold_start_ms"),
        "tokio_stop_rc": stop["rc"],
        "provenance": _json_field(warm, "provenance"),
    }


def _json_field(res: dict[str, Any], key: str) -> Any:
    try:
        return json.loads(decode(res["out"])).get(key)
    except Exception:
        return None


def stop_daemons(env: dict[str, str], cwd: Path) -> None:
    sh(["sirius", "daemon", "stop"], cwd=cwd, env=env, timeout=60)


# --------------------------------------------------------------------------
# agent loop
# --------------------------------------------------------------------------


def randomized_arm_order(arms: list[str], task_id: str, replicate: int, seed: int) -> list[str]:
    """Deterministic per-(task, replicate) arm shuffle; index is the slot."""
    order = list(arms)
    random.Random(f"{task_id}|{replicate}|{seed}").shuffle(order)
    return order


def user_prompt(task: dict[str, Any]) -> str:
    callers = task.get("expected_callers") or []
    shadowed = task.get("shadowed_symbols") or []
    definition = task.get("definition") or {}
    symbol = definition.get("symbol") or task["symbols"]["phantom"]
    location = f"{definition['file']}:{definition['line']}" if definition.get("file") else None
    parts = [
        f"Repository: {task['repo']} @ {task['commit'][:12]}",
        f"Language: {task['lang']}",
        f"Target symbol: `{symbol}`" + (f" defined at `{location}`" if location else ""),
        "",
        "Task:",
        task["task_statement"].strip(),
        "",
        "Constraints:",
        "- Edit only the files the rename actually requires.",
        "- Do not modify documentation, build outputs, or tests beyond the rename itself.",
        "- Verify your work with the provided verification tool before you finish.",
        "- When you query a tool for this symbol, pass the bare name or the `path:line`",
        "  location shown above; `file.ts::Name` is not a portable symbol form.",
    ]
    if shadowed:
        parts.append("- Several symbols share this name. Rename only the one described; shadowed")
        parts.append("  declarations and their call sites must stay byte-identical.")
    if callers:
        parts.append("")
        parts.append(f"The audited caller set contains {len(callers)} site(s). Make sure each is updated.")
    return "\n".join(parts)


def run_agent(
    *,
    session: Session,
    task: dict[str, Any],
    api: dict[str, Any],
    max_turns: int,
    max_wall_s: int,
    seed: int,
) -> dict[str, Any]:
    allowed = ARM_TOOLS[session.arm]
    tools = tool_specs(allowed)
    messages: list[dict[str, Any]] = [
        {"role": "system", "content": MYSTERY_SYSTEM},
        {"role": "user", "content": user_prompt(task)},
    ]
    usage = {
        "prompt_tokens": 0,
        "cached_input_tokens": 0,
        "completion_tokens": 0,
        "reasoning_tokens": 0,
    }
    turns = 0
    final_text = ""
    termination = "max_turns"
    started = time.monotonic()
    while turns < max_turns:
        elapsed = time.monotonic() - started
        remaining = max_wall_s - elapsed
        if remaining <= 1:
            termination = "max_wall_s"
            break
        request_budget = min(remaining, 120.0)
        try:
            resp = post_chat(
                base_url=api["base_url"],
                model=api["model"],
                api_key=api["api_key"],
                messages=messages,
                tools=tools,
                extra_headers=api["extra_headers"],
                timeout_s=request_budget,
                seed=seed,
                user_agent=api.get("user_agent") or DEFAULT_USER_AGENT,
            )
        except ApiError as exc:
            termination = "api_error"
            session.trace({"kind": "api_error", "detail": str(exc)[:300]})
            break
        turns += 1
        u = resp.get("usage") or {}
        usage["prompt_tokens"] += int(u.get("prompt_tokens") or 0)
        usage["completion_tokens"] += int(u.get("completion_tokens") or 0)
        usage["cached_input_tokens"] += int((u.get("prompt_tokens_details") or {}).get("cached_tokens") or 0)
        usage["reasoning_tokens"] += int((u.get("completion_tokens_details") or {}).get("reasoning_tokens") or 0)
        choices = resp.get("choices") or []
        if not choices:
            termination = "model_error"
            session.trace({"kind": "model_error", "detail": "no choices"})
            break
        message = choices[0].get("message") or {}
        tool_calls = message.get("tool_calls") or []
        content = message.get("content") or ""
        assistant: dict[str, Any] = {"role": "assistant", "content": content}
        if tool_calls:
            assistant["tool_calls"] = tool_calls
        messages.append(assistant)
        session.trace(
            {
                "kind": "assistant",
                "turn": turns,
                "tool_calls": [tc.get("function", {}).get("name") for tc in tool_calls],
                "content_chars": len(content),
            }
        )
        if not tool_calls:
            final_text = content
            termination = "final_answer"
            break
        for call in tool_calls:
            fn = call.get("function") or {}
            name = str(fn.get("name") or "")
            raw_args = fn.get("arguments") or "{}"
            try:
                args = json.loads(raw_args) if isinstance(raw_args, str) else dict(raw_args)
            except Exception:
                args = {}
                result = {"ok": False, "error": "tool arguments were not valid JSON"}
                messages.append(
                    {"role": "tool", "tool_call_id": call.get("id"), "content": json.dumps(result)}
                )
                continue
            result = session.dispatch(name, args)
            text = json.dumps(result, ensure_ascii=False)
            if len(text) > TOOL_RESULT_LIMIT:
                text = text[:TOOL_RESULT_LIMIT] + "…<truncated>"
            session.tool_stdout_bytes += len(text.encode("utf-8"))
            messages.append(
                {"role": "tool", "tool_call_id": call.get("id"), "content": text}
            )
    wall_ms = int(round((time.monotonic() - started) * 1000))
    return {
        "turns": turns,
        "termination_reason": termination,
        "final_text": final_text[:2000],
        "usage": usage,
        "wall_ms": wall_ms,
    }


# --------------------------------------------------------------------------
# one session
# --------------------------------------------------------------------------


def run_session(
    *,
    task: dict[str, Any],
    arm: str,
    replicate: int,
    seed: int,
    arm_order_index: int,
    args: argparse.Namespace,
    api: dict[str, Any],
    repos_dir: Path,
    work_root: Path,
    traces_dir: Path,
) -> dict[str, Any]:
    tag = f"{task['task_id']}.{arm}.r{replicate}"
    trace_path = traces_dir / f"{tag}.jsonl"
    traces_dir.mkdir(parents=True, exist_ok=True)

    def trace(event: dict[str, Any]) -> None:
        record = {"ts": now_iso(), **event}
        with trace_path.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(record, ensure_ascii=False) + "\n")

    base_repo = (repos_dir / task["checkout"]).resolve()
    worktree = (work_root / tag).resolve()
    phantom_data = Path(tempfile.mkdtemp(prefix=f"phantom-stage-b-{tag}-"))
    session_bin = work_root / f"bin.{tag}"
    clone_ms = 0
    broker: dict[str, Any] = {"ok": True, "skipped": True}
    loop: dict[str, Any] = {}
    verify: dict[str, Any] = {}
    env: dict[str, str] = {}
    error: str | None = None
    changed: list[str] = []
    verify_ms: int | None = None

    trace({"kind": "session_start", "task": task["task_id"], "arm": arm, "replicate": replicate, "seed": seed})
    try:
        clone_ms = clone_worktree(base_repo, worktree)
        trace({"kind": "worktree", "path": str(worktree), "clone_ms": clone_ms})
        make_session_bin(arm, session_bin, args.bin_dir if hasattr(args, "bin_dir") else None)
        env = verifier.make_env(
            task,
            bin_dir=session_bin,
            restrict=True,
            extra={
                "PATH": os.pathsep.join([str(session_bin), str(Path.home() / ".cargo" / "bin"),
                                         "/opt/homebrew/bin", *SYSTEM_PATH]),
            },
        )
        session = Session(
            task=task,
            arm=arm,
            worktree=worktree,
            env=env,
            phantom_data=phantom_data,
            budget=args.budget,
            tool_timeout_s=float(task.get("defaults", {}).get("tool_timeout_s") or 180),
            bin_dir=session_bin,
            trace=trace,
        )
        if arm in ("phantom", "hybrid") and task.get("phantom_index", True):
            session.phantom_index()
        if arm in ("sirius", "hybrid") and task.get("broker", "sirius") != "none":
            broker = broker_preflight(task, worktree, env, args.budget)
            trace({"kind": "broker_preflight", **{k: broker[k] for k in ("ok", "running", "attached", "warm_ms")}})
            if not broker["ok"]:
                raise RuntimeError("broker_preflight_failed")
        if args.dry_run:
            loop = {"turns": 0, "termination_reason": "dry_run", "final_text": "", "wall_ms": 0, "usage": {}}
        else:
            loop = run_agent(
                session=session,
                task=task,
                api=api,
                max_turns=args.max_turns,
                max_wall_s=args.max_wall_s,
                seed=seed,
            )
        verify_started = time.monotonic()
        verify = verifier.verify_task(task, worktree, run_commands=True, bin_dir=session_bin)
        verify_ms = int(round((time.monotonic() - verify_started) * 1000))
        changed = verifier.git_changed_files(worktree, env)
        trace({"kind": "verify", "ok": verify["ok"], "audit_ok": verify["audit_ok"], "changed": len(changed)})
        row_extra = {
            "tool_ms": session.tool_ms,
            "tool_calls": session.tool_calls,
            "tool_stdout_bytes": session.tool_stdout_bytes,
            "tool_calls_by_name": session.by_name,
            "cross_arm_violations": session.cross_arm_violations,
            "violations": session.violations,
            "escalated": session.escalated,
            "escalation_reasons": session.escalation_reasons,
            "phantom_index_ms": session.phantom_index_ms,
        }
    except Exception as exc:  # noqa: BLE001 - session boundary
        error = str(exc)
        if error == "broker_preflight_failed":
            loop = {
                "turns": 0,
                "termination_reason": "broker_preflight_failed",
                "final_text": "",
                "wall_ms": 0,
                "usage": {},
            }
        else:
            loop = {
                "turns": 0,
                "termination_reason": "session_error",
                "final_text": "",
                "wall_ms": 0,
                "usage": {},
            }
        verify = {
            "task_id": task["task_id"],
            "ok": False,
            "audit_ok": False,
            "commands_ok": None,
            "checks": [],
            "commands": [],
            "missed_callers": 0,
            "unintended_edits": 0,
        }
        row_extra = {
            "tool_ms": 0,
            "tool_calls": 0,
            "tool_stdout_bytes": 0,
            "tool_calls_by_name": {},
            "cross_arm_violations": 0,
            "violations": [],
            "escalated": False,
            "escalation_reasons": [],
            "phantom_index_ms": None,
        }
        trace({"kind": "session_error", "detail": error[:500]})
    finally:
        if env:
            stop_daemons(env, worktree if worktree.exists() else base_repo)
        shutil.rmtree(worktree, ignore_errors=True)
        shutil.rmtree(phantom_data, ignore_errors=True)
        shutil.rmtree(session_bin, ignore_errors=True)

    changed = list(changed)
    changed = [p for p in changed if not verifier.ignored(p, [])]
    usage = loop.get("usage") or {}
    termination = loop.get("termination_reason", "session_error")
    claimed_exact = termination == "final_answer" and bool(changed)
    # SPEC Stage B: a session passes iff the verifier exits 0, no caller is
    # missed, no unintended edit lands, and there is no cross-arm violation.
    # Termination reason is reported separately, not folded into the verdict.
    passed = bool(verify.get("ok")) and row_extra["cross_arm_violations"] == 0
    row = {
        "stage": "B",
        "schema_version": 1,
        "run_id": args.run_id,
        "task_id": task["task_id"],
        "lang": task["lang"],
        "bucket": task.get("bucket"),
        "repo": task["repo"],
        "commit": task["commit"],
        "arm": arm,
        "replicate": replicate,
        "arm_order_index": arm_order_index,
        "seed": seed,
        "backend": "openai-compat",
        "model": args.model,
        "broker_preflight_ok": bool(broker.get("ok")),
        "broker_attached": bool(broker.get("attached")),
        "worktree_clone_ms": clone_ms,
        "phantom_index_ms": row_extra["phantom_index_ms"],
        "wall_ms": loop.get("wall_ms", 0),
        "tool_ms": row_extra["tool_ms"],
        "tool_stdout_bytes": row_extra["tool_stdout_bytes"],
        "verify_ms": verify_ms,
        "turns": loop.get("turns", 0),
        "tool_calls": row_extra["tool_calls"],
        "tool_calls_by_name": row_extra["tool_calls_by_name"],
        "prompt_tokens": usage.get("prompt_tokens", 0),
        "cached_input_tokens": usage.get("cached_input_tokens", 0),
        "completion_tokens": usage.get("completion_tokens", 0),
        "reasoning_tokens": usage.get("reasoning_tokens", 0),
        "escalated": row_extra["escalated"],
        "escalation_reasons": row_extra["escalation_reasons"],
        "termination_reason": termination,
        "claimed_exact": claimed_exact,
        "pass": passed,
        "verifier_ok": bool(verify.get("ok")),
        "audit_ok": bool(verify.get("audit_ok")),
        "commands_ok": verify.get("commands_ok"),
        "missed_callers": verify.get("missed_callers", 0),
        "unintended_edits": verify.get("unintended_edits", 0),
        "cross_arm_violations": row_extra["cross_arm_violations"],
        "false_confidence": bool(claimed_exact and not passed),
        "changed_files": changed,
        "failed_checks": [c["label"] for c in verify.get("checks", []) if not c["ok"]],
        "failed_check_details": [
            f"{c['label']}: {c.get('detail')}" for c in verify.get("checks", []) if not c["ok"]
        ],
        "failed_commands": [c["id"] for c in verify.get("commands", []) if not c["ok"]],
        "trace_path": str(trace_path),
        "error": error,
    }
    trace({"kind": "result", "pass": passed, "claimed_exact": claimed_exact, "termination": termination})
    return row


# --------------------------------------------------------------------------
# CLI
# --------------------------------------------------------------------------


def resolve_api_key(args: argparse.Namespace) -> str:
    if args.api_key_stdin and args.api_key_env:
        raise SystemExit("error: pass only one of --api-key-env / --api-key-stdin")
    if args.api_key_stdin:
        key = sys.stdin.readline().strip()
        if not key:
            raise SystemExit("error: --api-key-stdin received an empty line")
        return key
    if args.api_key_env:
        key = os.environ.get(args.api_key_env, "")
        if not key:
            raise SystemExit(f"error: environment variable {args.api_key_env} is empty")
        return key
    raise SystemExit("error: one of --api-key-env / --api-key-stdin is required")


def parse_extra_headers(items: list[str]) -> dict[str, str]:
    headers: dict[str, str] = {}
    for item in items:
        if ":" not in item:
            raise SystemExit(f"error: --extra-header needs 'name: value', got {item!r}")
        name, value = item.split(":", 1)
        headers[name.strip()] = value.strip()
    return headers


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="Stage B live-agent pilot runner")
    ap.add_argument("--tasks", type=Path, required=True)
    ap.add_argument("--repos-dir", type=Path, required=True)
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--traces", "--traces-dir", dest="traces", type=Path, default=None)
    ap.add_argument("--backend", choices=["openai-compat"], default="openai-compat")
    ap.add_argument("--base-url", default="")
    ap.add_argument("--model", default="")
    ap.add_argument("--api-key-env", default="")
    ap.add_argument("--api-key-stdin", action="store_true")
    ap.add_argument("--extra-header", action="append", default=[])
    ap.add_argument("--user-agent", default=DEFAULT_USER_AGENT)
    ap.add_argument("--max-turns", type=int, default=25)
    ap.add_argument("--max-wall-s", type=int, default=300)
    ap.add_argument("--replicates", type=int, default=3)
    ap.add_argument("--seed", type=int, default=42)
    ap.add_argument("--arms", default="rg,phantom,sirius,hybrid")
    ap.add_argument("--only", default="", help="comma-separated task_ids")
    ap.add_argument("--budget", type=int, default=20000)
    ap.add_argument("--work-dir", type=Path, default=None)
    ap.add_argument("--bin-dir", default=None, help="extra bin dir prepended when resolving arm binaries")
    ap.add_argument("--dry-run", action="store_true", help="preflight only; no model calls")
    args = ap.parse_args(argv)

    doc = json.loads(args.tasks.read_text(encoding="utf-8"))
    tasks = doc.get("tasks") or []
    if not tasks:
        print("error: no tasks", file=sys.stderr)
        return 2
    only = {t.strip() for t in args.only.split(",") if t.strip()}
    if only:
        tasks = [t for t in tasks if t["task_id"] in only]
    arms = [a.strip() for a in args.arms.split(",") if a.strip()]
    for arm in arms:
        if arm not in ARM_TOOLS:
            print(f"error: unknown arm {arm}", file=sys.stderr)
            return 2

    api: dict[str, Any] = {"base_url": "", "model": "", "api_key": "", "extra_headers": {}}
    if not args.dry_run:
        if not args.base_url or not args.model:
            print("error: --base-url and --model are required", file=sys.stderr)
            return 2
        api = {
            "base_url": args.base_url,
            "model": args.model,
            "api_key": resolve_api_key(args),
            "extra_headers": parse_extra_headers(args.extra_header),
            "user_agent": args.user_agent,
        }

    args.run_id = now_iso()
    work_root = args.work_dir or Path(tempfile.gettempdir()) / f"sirius-stage-b.{os.getpid()}"
    traces_dir = args.traces or args.out.parent / "traces_stage_b"
    work_root.mkdir(parents=True, exist_ok=True)
    traces_dir.mkdir(parents=True, exist_ok=True)
    args.out.parent.mkdir(parents=True, exist_ok=True)

    rows: list[dict[str, Any]] = []
    if args.out.exists():
        args.out.write_text("", encoding="utf-8")
    try:
        for task in tasks:
            base = (args.repos_dir / task["checkout"]).resolve()
            if not base.is_dir():
                print(f"error: missing checkout {base}", file=sys.stderr)
                return 2
            for replicate in range(args.replicates):
                order = randomized_arm_order(arms, task["task_id"], replicate, args.seed)
                for arm_order_index, arm in enumerate(order):
                    print(
                        f"[stage-b] {task['task_id']} arm={arm} r={replicate} slot={arm_order_index}",
                        flush=True,
                    )
                    row = run_session(
                        task=task,
                        arm=arm,
                        replicate=replicate,
                        seed=args.seed + replicate,
                        arm_order_index=arm_order_index,
                        args=args,
                        api=api,
                        repos_dir=args.repos_dir,
                        work_root=work_root,
                        traces_dir=traces_dir,
                    )
                    rows.append(row)
                    with args.out.open("a", encoding="utf-8") as fh:
                        fh.write(json.dumps(row, ensure_ascii=False) + "\n")
                    print(
                        f"  pass={row['pass']} fcr={row['false_confidence']} "
                        f"turns={row['turns']} tools={row['tool_calls']} "
                        f"missed={row['missed_callers']} unintended={row['unintended_edits']} "
                        f"viol={row['cross_arm_violations']} wall={row['wall_ms']}ms",
                        flush=True,
                    )
    finally:
        shutil.rmtree(work_root, ignore_errors=True)

    print(f"[stage-b] wrote {len(rows)} rows to {args.out}", flush=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
