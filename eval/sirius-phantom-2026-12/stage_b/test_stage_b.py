#!/usr/bin/env python3
"""Offline tests for the Stage B runner and verifier (stdlib only).

    python3 test_stage_b.py -v

Nothing here needs a network, a model, cargo, node, or the real Sirius/Phantom
binaries: an in-process mock OpenAI-compatible server scripts the model, and
tiny shim executables stand in for ``fract`` and ``sirius``.
"""

from __future__ import annotations

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))

import run_stage_b as runner  # noqa: E402
import verify_stage_b as verifier  # noqa: E402

SCHEMA = json.loads((HERE / "schema_stage_b.json").read_text(encoding="utf-8"))


# --------------------------------------------------------------------------
# minimal JSON-schema validator (subset used by schema_stage_b.json)
# --------------------------------------------------------------------------


def validate(instance, schema, path="$"):
    errors: list[str] = []
    expected = schema.get("type")
    if expected is not None:
        types = expected if isinstance(expected, list) else [expected]
        if not any(_is_type(instance, t) for t in types):
            return [f"{path}: expected {types}, got {type(instance).__name__}"]
    if "enum" in schema and instance not in schema["enum"]:
        errors.append(f"{path}: {instance!r} not in {schema['enum']}")
    if "pattern" in schema and isinstance(instance, str):
        if not re.search(schema["pattern"], instance):
            errors.append(f"{path}: {instance!r} does not match {schema['pattern']}")
    if "minimum" in schema and isinstance(instance, (int, float)):
        if instance < schema["minimum"]:
            errors.append(f"{path}: {instance} < {schema['minimum']}")
    if "maximum" in schema and isinstance(instance, (int, float)):
        if instance > schema["maximum"]:
            errors.append(f"{path}: {instance} > {schema['maximum']}")
    if isinstance(instance, dict):
        for key in schema.get("required") or []:
            if key not in instance:
                errors.append(f"{path}: missing required '{key}'")
        for key, sub in (schema.get("properties") or {}).items():
            if key in instance:
                errors.extend(validate(instance[key], sub, f"{path}.{key}"))
    if isinstance(instance, list) and "items" in schema:
        for i, item in enumerate(instance[:50]):
            errors.extend(validate(item, schema["items"], f"{path}[{i}]"))
    return errors


def _is_type(value, name: str) -> bool:
    if name == "object":
        return isinstance(value, dict)
    if name == "array":
        return isinstance(value, list)
    if name == "string":
        return isinstance(value, str)
    if name == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if name == "number":
        return isinstance(value, (int, float)) and not isinstance(value, bool)
    if name == "boolean":
        return isinstance(value, bool)
    if name == "null":
        return value is None
    return True


# --------------------------------------------------------------------------
# mock OpenAI-compatible server
# --------------------------------------------------------------------------


def assistant_tool_call(name: str, args: dict, call_id: str = "call_1") -> dict:
    return {
        "choices": [
            {
                "message": {
                    "role": "assistant",
                    "content": "",
                    "tool_calls": [
                        {
                            "id": call_id,
                            "type": "function",
                            "function": {"name": name, "arguments": json.dumps(args)},
                        }
                    ],
                }
            }
        ],
        "usage": {
            "prompt_tokens": 11,
            "completion_tokens": 7,
            "prompt_tokens_details": {"cached_tokens": 3},
            "completion_tokens_details": {"reasoning_tokens": 2},
        },
    }


def assistant_final(text: str = "done") -> dict:
    return {
        "choices": [{"message": {"role": "assistant", "content": text}}],
        "usage": {"prompt_tokens": 5, "completion_tokens": 4},
    }


class MockLLM:
    """Scripted server: `script(n, body)` returns (status, payload) or (None, payload)."""

    def __init__(self, script):
        self.script = script
        self.requests: list[dict] = []
        self.headers: list[dict] = []
        self._lock = threading.Lock()
        outer = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *_args):  # silence
                pass

            def do_POST(self):  # noqa: N802
                length = int(self.headers.get("Content-Length") or 0)
                body = json.loads(self.rfile.read(length) or b"{}")
                with outer._lock:
                    index = len(outer.requests)
                    outer.requests.append(body)
                    outer.headers.append(dict(self.headers))
                status, payload = outer.script(index, body)
                status = status or 200
                blob = json.dumps(payload).encode()
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(blob)))
                self.end_headers()
                self.wfile.write(blob)

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    @property
    def base_url(self) -> str:
        host, port = self.server.server_address[:2]
        return f"http://{host}:{port}/v1"

    def close(self) -> None:
        self.server.shutdown()
        self.server.server_close()


# --------------------------------------------------------------------------
# fixture repo + shims
# --------------------------------------------------------------------------

TASK_ID = "b-ts-ky-merge-headers"  # schema enum requires a real task id
FIXTURE_COMMIT = "3541888878c4d303a8bc2ad61815f4e048f55a5d"


def git(repo: Path, *argv: str) -> None:
    subprocess.run(
        ["git", "-c", "user.name=Fixture", "-c", "user.email=fixture@example.com", *argv],
        cwd=str(repo),
        check=True,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )


def make_repo(root: Path, files: dict[str, str], *, shadowed: bool = False) -> Path:
    root.mkdir(parents=True, exist_ok=True)
    if shadowed:
        files = {
            "src/a.ts": (
                "export function targetSym(x: number) { return x + 1; }\n"
                "function shadowSym(x: number) { return x + 2; }\n"
                "export function useIt() { return targetSym(1) + shadowSym(2); }\n"
            ),
            "src/b.ts": "import { useIt } from './a';\nexport const v = useIt();\n",
        }
    for rel, text in files.items():
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
    git(root, "init", "-q")
    git(root, "add", "-A")
    git(root, "commit", "-q", "-m", "fixture")
    return root


def shim(bin_dir: Path, name: str, body: str) -> None:
    bin_dir.mkdir(parents=True, exist_ok=True)
    path = bin_dir / name
    path.write_text("#!/usr/bin/env python3\nimport json, os, sys\n" + body, encoding="utf-8")
    path.chmod(0o755)


def write_shims(
    bin_dir: Path,
    *,
    fract_exact: bool = True,
    fract_symbol: dict | None = None,
) -> None:
    exact_json = "True" if fract_exact else "False"  # Python literal inside the shim
    symbol_literal = repr(fract_symbol) if fract_symbol else "None"
    shim(
        bin_dir,
        "fract",
        f"""
args = sys.argv[1:]
log = os.environ.get("FRACT_LOG_FILE")
if log:
    with open(log, "a", encoding="utf-8") as fh:
        fh.write(" ".join(args) + "\\n")
if args and args[0] == "index":
    print(json.dumps({{"ok": True, "data": {{}}}})); sys.exit(0)
if args and args[0] == "impact":
    print(json.dumps({{"ok": True, "data": {{"intra_repo_exact": {exact_json}, "exact": {exact_json}, "symbol": {symbol_literal}, "groups": [], "tests": [], "parse_skipped_files": 0}}}})); sys.exit(0)
if args and args[0] == "callers":
    print(json.dumps({{"ok": True, "data": {{"hits": [], "truncated": False}}}})); sys.exit(0)
print(json.dumps({{"ok": True, "data": {{}}}}))
""",
    )
    shim(
        bin_dir,
        "sirius",
        """
args = sys.argv[1:]
log = os.environ.get("SIRIUS_LOG_FILE")
if log:
    with open(log, "a", encoding="utf-8") as fh:
        fh.write(" ".join(args) + "\\n")
if args and args[0] == "daemon":
    if len(args) > 1 and args[1] == "status":
        wt = os.getcwd()
        print(json.dumps({"ok": True, "running": True, "active_workspaces": [wt],
                          "ts_daemon": {"running": True, "active_workspaces": [wt], "max_workspaces": 2}}))
    else:
        print(json.dumps({"ok": True, "stopped": True, "ts_stopped": True}))
    sys.exit(0)
print(json.dumps({"ok": True, "provenance": "compiler_verified", "references": [],
                  "total_references": 0, "shown_references": 0, "data": {}}))
""",
    )
    for name in ("sirius-go-helper", "sirius-adapter-typescript", "sirius-typescript"):
        shim(bin_dir, name, "print('{}')\n")


def fixture_task(
    *,
    verifier_rc: int = 0,
    shadowed: bool = False,
    extra_checks: list[dict] | None = None,
    broker: str = "none",
    env: dict | None = None,
) -> dict:
    checks = [
        {
            "kind": "pattern_present",
            "pattern": "\\btargetSymRenamed\\b",
            "roots": ["src"],
            "min": 1,
            "label": "renamed symbol present",
            "role": "caller",
        },
        {
            "kind": "pattern_absent",
            "pattern": "\\btargetSym\\b",
            "roots": ["src"],
            "label": "old symbol absent",
            "role": "caller",
        },
        {
            "kind": "files_only",
            "allow": ["src/a.ts"],
            "label": "only src/a.ts edited",
            "role": "scope",
        },
    ]
    if shadowed:
        checks = [
            {
                "kind": "pattern_present",
                "pattern": "\\btargetSymRenamed\\b",
                "roots": ["src"],
                "min": 1,
                "label": "renamed symbol present",
                "role": "caller",
            },
            {
                "kind": "site_match",
                "file": "src/a.ts",
                "line": 2,
                "pattern": "function shadowSym\\b",
                "label": "shadowed symbol untouched",
                "role": "scope",
            },
            {
                "kind": "files_only",
                "allow": ["src/a.ts"],
                "label": "only src/a.ts edited",
                "role": "scope",
            },
        ]
    if extra_checks:
        checks = extra_checks
    return {
        "task_id": TASK_ID,
        "lang": "typescript",
        "bucket": "fixture",
        "repo": "fixture/repo",
        "checkout": "fixture",
        "commit": FIXTURE_COMMIT,
        "task_statement": "Rename `targetSym` to `targetSymRenamed`.",
        "symbols": {"phantom": "targetSym", "sirius": "targetSym", "lang": "typescript"},
        "verifier": {
            "commands": [
                {
                    "id": "fixture-check",
                    "argv": ["python3", "-c", f"import sys; sys.exit({verifier_rc})"],
                    "cwd": ".",
                    "timeout_s": 60,
                }
            ]
        },
        "audit": {"checks": checks},
        "broker": broker,
        "phantom_index": True,
        "env": env or {},
    }


class Workspace:
    """A temp dir with one fixture repo and one fixture tasks file."""

    def __init__(self, *, files: dict[str, str] | None = None, shadowed: bool = False):
        self.dir = Path(tempfile.mkdtemp(prefix="sb-test-"))
        self.repos = self.dir / "repos"
        self.repo = make_repo(
            self.repos / "fixture",
            files or {"src/a.ts": "export function targetSym() { return 1; }\n"},
            shadowed=shadowed,
        )
        self.tasks = self.dir / "tasks.json"

    def write_tasks(self, task: dict) -> None:
        self.tasks.write_text(json.dumps({"tasks": [task]}), encoding="utf-8")

    def cleanup(self) -> None:
        shutil.rmtree(self.dir, ignore_errors=True)


def run_cli(ws: Workspace, server: MockLLM | None, *extra: str, stdin: str | None = None):
    argv = [
        "--tasks", str(ws.tasks),
        "--repos-dir", str(ws.repos),
        "--out", str(ws.dir / "results.jsonl"),
        "--traces", str(ws.dir / "traces"),
        "--work-dir", str(ws.dir / "work"),
        "--replicates", "1",
        *extra,
    ]
    if server is not None:
        argv += ["--base-url", server.base_url, "--model", "fixture-model"]
        if "--api-key-env" not in extra and "--api-key-stdin" not in extra:
            argv += ["--api-key-env", "TEST_KEY"]
    old_stdin = sys.stdin
    try:
        if stdin is not None:
            sys.stdin = _Stdin(stdin)
        code = runner.main(argv)
    finally:
        sys.stdin = old_stdin
    rows = []
    out = ws.dir / "results.jsonl"
    if out.exists():
        rows = [json.loads(line) for line in out.read_text(encoding="utf-8").splitlines() if line.strip()]
    return code, rows


class _Stdin:
    def __init__(self, text: str):
        self._text = text

    def readline(self) -> str:
        return self._text


# --------------------------------------------------------------------------
# tests
# --------------------------------------------------------------------------


class VerifierTests(unittest.TestCase):
    def test_untouched_baseline_fails_and_synthetic_rename_passes(self):
        ws = Workspace()
        try:
            task = fixture_task()
            ws.write_tasks(task)

            untouched = verifier.verify_task(task, ws.repo)
            self.assertFalse(untouched["ok"])
            self.assertFalse(untouched["audit_ok"])
            self.assertGreaterEqual(untouched["missed_callers"], 1)
            self.assertEqual(untouched["commands"], [])  # audit short-circuits

            (ws.repo / "src/a.ts").write_text(
                "export function targetSymRenamed() { return 1; }\n", encoding="utf-8"
            )
            renamed = verifier.verify_task(task, ws.repo)
            self.assertTrue(renamed["ok"], verifier.verify_summary(renamed))
            self.assertTrue(renamed["audit_ok"])
            self.assertEqual(len(renamed["commands"]), 1)
            self.assertTrue(renamed["commands"][0]["ok"])
        finally:
            ws.cleanup()

    def test_verifier_failure_is_reported(self):
        ws = Workspace()
        try:
            task = fixture_task(verifier_rc=3)
            ws.write_tasks(task)
            (ws.repo / "src/a.ts").write_text(
                "export function targetSymRenamed() { return 1; }\n", encoding="utf-8"
            )
            result = verifier.verify_task(task, ws.repo)
            self.assertFalse(result["ok"])
            self.assertTrue(result["audit_ok"])
            self.assertFalse(result["commands"][0]["ok"])
            self.assertIn("fixture-check", verifier.verify_summary(result))
        finally:
            ws.cleanup()

    def test_shadowed_over_edit_is_caught(self):
        ws = Workspace(shadowed=True)
        try:
            task = fixture_task(shadowed=True)
            ws.write_tasks(task)

            # Correct: rename only the target.
            (ws.repo / "src/a.ts").write_text(
                "export function targetSymRenamed(x: number) { return x + 1; }\n"
                "function shadowSym(x: number) { return x + 2; }\n"
                "export function useIt() { return targetSymRenamed(1) + shadowSym(2); }\n",
                encoding="utf-8",
            )
            self.assertTrue(verifier.verify_task(task, ws.repo)["ok"])

            # Over-edit: the shadow is renamed too.
            (ws.repo / "src/a.ts").write_text(
                "export function targetSymRenamed(x: number) { return x + 1; }\n"
                "function shadowSymRenamed(x: number) { return x + 2; }\n"
                "export function useIt() { return targetSymRenamed(1) + shadowSymRenamed(2); }\n",
                encoding="utf-8",
            )
            bad = verifier.verify_task(task, ws.repo)
            self.assertFalse(bad["ok"])
            self.assertGreaterEqual(bad["unintended_edits"], 1)
        finally:
            ws.cleanup()

    def test_file_scoped_presence_ignores_line_position(self):
        """A correct rename must not fail because import sorting moved the line."""
        ws = Workspace(
            files={
                "src/a.ts": (
                    "import {\n"
                    "    alpha,\n"
                    "    targetSymRenamed,\n"
                    "    zeta,\n"
                    "} from './b';\n"
                ),
                "src/b.ts": "export const alpha = 1;\nexport const targetSymRenamed = 2;\nexport const zeta = 3;\n",
            }
        )
        try:
            task = fixture_task(
                extra_checks=[
                    {
                        "kind": "pattern_present",
                        "pattern": "\\btargetSymRenamed\\b",
                        "roots": ["src/a.ts"],
                        "min": 1,
                        "label": "import updated in a.ts",
                        "role": "caller",
                    }
                ]
            )
            # The identifier is on a different line in every variant; all pass.
            self.assertTrue(verifier.verify_task(task, ws.repo, run_commands=False)["ok"])
            (ws.repo / "src/a.ts").write_text(
                "import { alpha, targetSymRenamed, zeta } from './b';\n", encoding="utf-8"
            )
            self.assertTrue(verifier.verify_task(task, ws.repo, run_commands=False)["ok"])
        finally:
            ws.cleanup()

    def test_mcp_task_keeps_import_coverage_file_scoped(self):
        """Guards the smoke finding: import lines move when a model sorts them."""
        doc = json.loads((HERE / "tasks_stage_b.json").read_text(encoding="utf-8"))
        task = next(t for t in doc["tasks"] if t["task_id"] == "b-ts-mcp-resource-url")
        checks = task["audit"]["checks"]
        import_sites = {
            ("packages/client/src/client/auth.ts", 30),
            ("examples/guides/clients/oauth.examples.ts", 27),
        }
        anchored = [
            c for c in checks
            if c["kind"] == "site_match" and (c.get("file"), c.get("line")) in import_sites
        ]
        self.assertEqual(anchored, [], "import sites must not be line-anchored")
        scoped = {
            root
            for c in checks
            if c["kind"] == "pattern_present"
            for root in c.get("roots") or []
        }
        expected = {"packages/client/src/client/auth.ts", "examples/guides/clients/oauth.examples.ts"}
        self.assertTrue(expected <= scoped, f"missing file-scoped import checks: {expected - scoped}")

    def test_tool_artifacts_are_not_edits(self):
        """`sirius check` writes .sirius-artifacts/; it must not count as a change."""
        ws = Workspace()
        try:
            task = fixture_task()
            (ws.repo / ".sirius-artifacts" / "check-SNAP").mkdir(parents=True)
            (ws.repo / ".sirius-artifacts" / "check-SNAP" / "run.log").write_text("x\n")
            (ws.repo / ".sirius-artifacts" / "snapshots").mkdir(parents=True)
            (ws.repo / ".sirius-artifacts" / "snapshots" / "SNAP.json").write_text("{}\n")
            (ws.repo / "src/a.ts").write_text(
                "export function targetSymRenamed() { return 1; }\n", encoding="utf-8"
            )
            result = verifier.verify_task(task, ws.repo, run_commands=False)
            self.assertTrue(result["ok"], verifier.verify_summary(result))
            self.assertEqual(result["unintended_edits"], 0)
            files_only = [c for c in result["checks"] if c["kind"] == "files_only"][0]
            self.assertEqual(files_only["unexpected"], [])
            self.assertEqual(files_only["changed"], ["src/a.ts"])
        finally:
            ws.cleanup()

    def test_files_only_flags_out_of_scope_edit(self):
        ws = Workspace(files={"src/a.ts": "export const a = 1;\n", "src/b.ts": "export const b = 1;\n"})
        try:
            task = fixture_task(
                extra_checks=[
                    {"kind": "files_only", "allow": ["src/a.ts"], "label": "scope", "role": "scope"}
                ]
            )
            (ws.repo / "src/b.ts").write_text("export const b = 2;\n", encoding="utf-8")
            result = verifier.verify_task(task, ws.repo, run_commands=False)
            self.assertFalse(result["ok"])
            self.assertIn("src/b.ts", result["checks"][0]["unexpected"])
        finally:
            ws.cleanup()


class ArmTests(unittest.TestCase):
    def _run_arm(self, arm: str, *, script_extra: dict | None = None, fract_exact: bool = True):
        ws = Workspace()
        bin_dir = ws.dir / "shims"
        write_shims(bin_dir, fract_exact=fract_exact)
        task = fixture_task(
            broker="sirius" if arm in ("sirius", "hybrid") else "none",
            env={
                "SIRIUS_LOG_FILE": str(ws.dir / "sirius.log"),
                "FRACT_LOG_FILE": str(ws.dir / "fract.log"),
            },
        )
        ws.write_tasks(task)

        calls = []

        def script(n, body):
            if n == 0:
                if arm == "rg":
                    calls.append(("rg_search", {"pattern": "targetSym"}))
                    return None, assistant_tool_call("rg_search", {"pattern": "targetSym"})
                if arm == "phantom":
                    calls.append(("phantom_impact", {"symbol": "targetSym"}))
                    return None, assistant_tool_call("phantom_impact", {"symbol": "targetSym"})
                if arm == "sirius":
                    calls.append(("sirius_impact", {"symbol": "targetSym"}))
                    return None, assistant_tool_call("sirius_impact", {"symbol": "targetSym"})
                calls.append(("hybrid_impact", {"symbol": "targetSym"}))
                return None, assistant_tool_call("hybrid_impact", {"symbol": "targetSym"})
            if n == 1:
                calls.append(("edit_file", {}))
                return None, assistant_tool_call(
                    "edit_file",
                    {
                        "path": "src/a.ts",
                        "old": "targetSym",
                        "new": "targetSymRenamed",
                        "replace_all": True,
                    },
                    call_id="call_2",
                )
            if n == 2 and script_extra and script_extra.get("violate"):
                extra_tool = script_extra["violate"]
                calls.append((extra_tool, {}))
                return None, assistant_tool_call(extra_tool, {"symbol": "targetSym"}, call_id="call_3")
            return None, assistant_final()

        server = MockLLM(script)
        try:
            os.environ["TEST_KEY"] = "sk-fixture-123"
            code, rows = run_cli(
                ws,
                server,
                "--arms", arm,
                "--bin-dir", str(bin_dir),
            )
            self.assertEqual(code, 0)
            self.assertEqual(len(rows), 1)
            return rows[0], ws, server
        finally:
            server.close()
            ws.cleanup()

    def test_rg_arm(self):
        row, _ws, server = self._run_arm("rg")
        self.assertEqual(row["arm"], "rg")
        self.assertTrue(row["pass"], row["failed_checks"])
        self.assertEqual(row["cross_arm_violations"], 0)
        self.assertIn("rg_search", row["tool_calls_by_name"])
        self.assertFalse(row["escalated"])
        self.assertEqual(server.headers[0]["Authorization"], "Bearer sk-fixture-123")
        # Cloudflare fronts the free endpoint and rejects requests without a UA.
        self.assertEqual(server.headers[0].get("User-Agent"), runner.DEFAULT_USER_AGENT)

    def test_phantom_arm(self):
        row, _ws, _server = self._run_arm("phantom")
        self.assertEqual(row["arm"], "phantom")
        self.assertTrue(row["pass"], row["failed_checks"])
        self.assertIn("phantom_impact", row["tool_calls_by_name"])
        self.assertGreaterEqual(row["phantom_index_ms"] or 0, 0)
        self.assertEqual(row["cross_arm_violations"], 0)

    def test_sirius_arm_warms_broker(self):
        row, _ws, _server = self._run_arm("sirius")
        self.assertEqual(row["arm"], "sirius")
        self.assertTrue(row["broker_preflight_ok"], row)
        self.assertTrue(row["broker_attached"], row)
        self.assertTrue(row["pass"], row["failed_checks"])
        self.assertIn("sirius_impact", row["tool_calls_by_name"])

    def test_hybrid_arm_escalates_only_when_phantom_is_inexact(self):
        escalate, _ws1, _s1 = self._run_arm("hybrid", fract_exact=False)
        self.assertTrue(escalate["escalated"])
        self.assertIn("intra_repo_inexact", escalate["escalation_reasons"])
        self.assertTrue(escalate["pass"], escalate["failed_checks"])

        no_escalate, _ws2, _s2 = self._run_arm("hybrid", fract_exact=True)
        self.assertFalse(no_escalate["escalated"])
        self.assertTrue(no_escalate["pass"], no_escalate["failed_checks"])

    def test_cross_arm_violation_is_recorded_and_not_executed(self):
        row, ws, _server = self._run_arm(
            "rg", script_extra={"violate": "sirius_impact"}
        )
        self.assertEqual(row["cross_arm_violations"], 1)
        self.assertFalse(row["pass"])
        self.assertTrue(row["claimed_exact"])
        self.assertTrue(row["false_confidence"])
        self.assertNotIn("sirius_impact", row["tool_calls_by_name"])
        sirius_log = ws.dir / "sirius.log"
        self.assertFalse(sirius_log.exists() and "impact" in sirius_log.read_text())

    def test_hybrid_escalates_ts_double_colon_to_path_line(self):
        """Phase 1 resolves file.ts::Name to path:line before Sirius is asked."""
        ws = Workspace()
        bin_dir = ws.dir / "shims"
        write_shims(
            bin_dir,
            fract_exact=False,
            fract_symbol={"path": "src/a.ts", "line": 1},
        )
        sirius_log = ws.dir / "sirius.log"
        task = fixture_task(
            broker="sirius",
            env={
                "SIRIUS_LOG_FILE": str(sirius_log),
                "FRACT_LOG_FILE": str(ws.dir / "fract.log"),
            },
        )
        ws.write_tasks(task)

        def script(n, body):
            if n == 0:
                return None, assistant_tool_call(
                    "hybrid_impact", {"symbol": "src/a.ts::targetSym"}
                )
            if n == 1:
                return None, assistant_tool_call(
                    "edit_file",
                    {
                        "path": "src/a.ts",
                        "old": "targetSym",
                        "new": "targetSymRenamed",
                        "replace_all": True,
                    },
                    call_id="call_2",
                )
            return None, assistant_final()

        server = MockLLM(script)
        try:
            os.environ["TEST_KEY"] = "sk-fixture-123"
            code, rows = run_cli(ws, server, "--arms", "hybrid", "--bin-dir", str(bin_dir))
            self.assertEqual(code, 0)
            row = rows[0]
            self.assertTrue(row["escalated"], row)
            calls = sirius_log.read_text(encoding="utf-8")
            self.assertIn("impact src/a.ts:1 ", calls)
            self.assertNotIn("::", calls)
            self.assertTrue(row["pass"], row["failed_checks"])
        finally:
            server.close()
            ws.cleanup()

    def test_tool_stdout_bytes_and_arm_order_index(self):
        ws = Workspace()
        bin_dir = ws.dir / "shims"
        write_shims(bin_dir)
        ws.write_tasks(fixture_task())

        state = {"i": 0}

        def script(n, body):
            if len(body.get("messages") or []) <= 2:
                state["i"] = 0  # new session: system + user only
            i = state["i"]
            state["i"] += 1
            if i == 0:
                return None, assistant_tool_call("list_files", {"path": ".", "depth": 1})
            if i == 1:
                return None, assistant_tool_call(
                    "edit_file",
                    {
                        "path": "src/a.ts",
                        "old": "targetSym",
                        "new": "targetSymRenamed",
                        "replace_all": True,
                    },
                    call_id="call_2",
                )
            return None, assistant_final()

        server = MockLLM(script)
        try:
            os.environ["TEST_KEY"] = "sk-fixture-123"
            code, rows = run_cli(
                ws, server, "--arms", "rg,phantom", "--bin-dir", str(bin_dir)
            )
            self.assertEqual(code, 0)
            self.assertEqual(len(rows), 2)
            slots = sorted(r["arm_order_index"] for r in rows)
            self.assertEqual(slots, [0, 1])
            for row in rows:
                self.assertGreater(row["tool_stdout_bytes"], 0, row)
                self.assertTrue(row["pass"], row["failed_checks"])
                self.assertEqual(validate(row, SCHEMA), [])
        finally:
            server.close()
            ws.cleanup()

    def test_turn_cap_is_enforced(self):
        ws = Workspace()
        try:
            task = fixture_task()
            ws.write_tasks(task)

            def script(n, body):
                return None, assistant_tool_call("list_files", {"path": ".", "depth": 1}, call_id=f"c{n}")

            server = MockLLM(script)
            try:
                os.environ["TEST_KEY"] = "sk-fixture-123"
                code, rows = run_cli(ws, server, "--arms", "rg", "--max-turns", "3")
            finally:
                server.close()
            self.assertEqual(code, 0)
            self.assertEqual(rows[0]["turns"], 3)
            self.assertEqual(rows[0]["termination_reason"], "max_turns")
            self.assertFalse(rows[0]["claimed_exact"])
        finally:
            ws.cleanup()

    def test_correct_tree_passes_even_at_the_turn_cap(self):
        """SPEC: pass is the four verifier criteria, not a final-answer claim."""
        ws = Workspace()
        try:
            ws.write_tasks(fixture_task())

            def script(n, body):
                if n == 0:
                    return None, assistant_tool_call(
                        "edit_file",
                        {
                            "path": "src/a.ts",
                            "old": "targetSym",
                            "new": "targetSymRenamed",
                            "replace_all": True,
                        },
                    )
                return None, assistant_tool_call("list_files", {"path": "."}, call_id=f"c{n}")

            server = MockLLM(script)
            try:
                os.environ["TEST_KEY"] = "sk-fixture-123"
                code, rows = run_cli(ws, server, "--arms", "rg", "--max-turns", "3")
            finally:
                server.close()
            self.assertEqual(code, 0)
            row = rows[0]
            self.assertEqual(row["termination_reason"], "max_turns")
            self.assertTrue(row["pass"], row["failed_checks"])
            self.assertFalse(row["claimed_exact"])
            self.assertFalse(row["false_confidence"])
        finally:
            ws.cleanup()

    def test_wall_cap_is_enforced(self):
        ws = Workspace()
        try:
            ws.write_tasks(fixture_task())

            def script(n, body):
                time.sleep(0.5)
                return None, assistant_tool_call("list_files", {"path": "."}, call_id=f"c{n}")

            server = MockLLM(script)
            try:
                os.environ["TEST_KEY"] = "sk-fixture-123"
                code, rows = run_cli(ws, server, "--arms", "rg", "--max-wall-s", "1")
            finally:
                server.close()
            self.assertEqual(code, 0)
            self.assertEqual(rows[0]["termination_reason"], "max_wall_s")
        finally:
            ws.cleanup()

    def test_429_backoff_then_success(self):
        ws = Workspace()
        try:
            ws.write_tasks(fixture_task())
            state = {"n": 0}

            def script(n, body):
                if n < 2:
                    return 429, {"error": "rate limited"}
                if n == 2:
                    return None, assistant_tool_call(
                        "edit_file",
                        {"path": "src/a.ts", "old": "targetSym", "new": "targetSymRenamed", "replace_all": True},
                    )
                return None, assistant_final()

            server = MockLLM(script)
            original_sleep = time.sleep
            time.sleep = lambda _s: None  # noqa: E731 - keep the suite fast
            try:
                os.environ["TEST_KEY"] = "sk-fixture-123"
                code, rows = run_cli(ws, server, "--arms", "rg")
            finally:
                time.sleep = original_sleep
                server.close()
            self.assertEqual(code, 0)
            self.assertTrue(rows[0]["pass"], rows[0]["failed_checks"])
            self.assertEqual(len(server.requests), 4)
        finally:
            ws.cleanup()

    def test_api_key_stdin_is_never_persisted(self):
        ws = Workspace()
        try:
            ws.write_tasks(fixture_task())

            def script(n, body):
                if n == 0:
                    return None, assistant_tool_call(
                        "edit_file",
                        {"path": "src/a.ts", "old": "targetSym", "new": "targetSymRenamed", "replace_all": True},
                    )
                return None, assistant_final()

            server = MockLLM(script)
            secret = "sk-stdin-secret-DO-NOT-PERSIST"
            try:
                code, rows = run_cli(
                    ws, server, "--arms", "rg", "--api-key-stdin", stdin=secret + "\n"
                )
            finally:
                server.close()
            self.assertEqual(code, 0)
            self.assertTrue(rows[0]["pass"], rows[0]["failed_checks"])
            self.assertEqual(server.headers[0]["Authorization"], f"Bearer {secret}")
            for path in ws.dir.rglob("*"):
                if path.is_file():
                    self.assertNotIn(secret, path.read_text(encoding="utf-8", errors="replace"), path)
        finally:
            ws.cleanup()

    def test_worktrees_and_phantom_data_are_cleaned(self):
        ws = Workspace()
        try:
            ws.write_tasks(fixture_task())
            before = {p.name for p in Path(tempfile.gettempdir()).glob("phantom-stage-b-*")}

            def script(n, body):
                if n == 0:
                    return None, assistant_tool_call("phantom_impact", {"symbol": "targetSym"})
                return None, assistant_final()

            bin_dir = ws.dir / "shims"
            write_shims(bin_dir)
            server = MockLLM(script)
            try:
                os.environ["TEST_KEY"] = "sk-fixture-123"
                code, rows = run_cli(ws, server, "--arms", "phantom", "--bin-dir", str(bin_dir))
            finally:
                server.close()
            self.assertEqual(code, 0)
            self.assertFalse((ws.dir / "work").exists(), "work root was not removed")
            after = {p.name for p in Path(tempfile.gettempdir()).glob("phantom-stage-b-*")}
            self.assertEqual(before, after, "phantom data dir leaked")
        finally:
            ws.cleanup()

    def test_rows_validate_against_schema(self):
        ws = Workspace()
        try:
            ws.write_tasks(fixture_task())

            def script(n, body):
                if n == 0:
                    return None, assistant_tool_call(
                        "edit_file",
                        {"path": "src/a.ts", "old": "targetSym", "new": "targetSymRenamed", "replace_all": True},
                    )
                return None, assistant_final()

            server = MockLLM(script)
            try:
                os.environ["TEST_KEY"] = "sk-fixture-123"
                code, rows = run_cli(ws, server, "--arms", "rg")
            finally:
                server.close()
            self.assertEqual(code, 0)
            errors = validate(rows[0], SCHEMA)
            self.assertEqual(errors, [], "\n".join(errors))
        finally:
            ws.cleanup()


class ToolTests(unittest.TestCase):
    def test_sirius_symbol_translation(self):
        resolve = runner.Session._sirius_symbol
        # Phase 1 resolved the definition: use path:line.
        self.assertEqual(
            resolve("mergeHeaders", {"data": {"symbol": {"path": "source/utils/merge.ts", "line": 73}}}),
            "source/utils/merge.ts:73",
        )
        # Phase 1 failed on a file.ts::Name request: strip to the bare name.
        self.assertEqual(resolve("source/utils/merge.ts::mergeHeaders", {"ok": False}), "mergeHeaders")
        # Rust qualified names and bare names pass through unchanged.
        self.assertEqual(resolve("Searcher::search_path", None), "Searcher::search_path")
        self.assertEqual(resolve("mergeHeaders", {"data": {}}), "mergeHeaders")

    def test_user_prompt_is_arm_neutral(self):
        task = fixture_task()
        task["definition"] = {"file": "src/a.ts", "line": 1}
        prompt = runner.user_prompt(task)
        self.assertIn("`targetSym` defined at `src/a.ts:1`", prompt)
        self.assertIn("path:line", prompt)
        self.assertNotIn("::targetSym", prompt)

    def test_edit_file_requires_unique_match(self):
        ws = Workspace(files={"src/a.ts": "x = 1;\nx = 1;\n"})
        try:
            session = runner.Session(
                task=fixture_task(),
                arm="rg",
                worktree=ws.repo,
                env=runner.verifier.make_env(None),
                phantom_data=ws.dir / "phantom",
                budget=1000,
                tool_timeout_s=10,
                bin_dir=ws.dir,
                trace=lambda _e: None,
            )
            with self.assertRaises(ValueError):
                session.edit_file({"path": "src/a.ts", "old": "x = 1;", "new": "y = 1;"})
            ok = session.edit_file(
                {"path": "src/a.ts", "old": "x = 1;", "new": "y = 1;", "replace_all": True}
            )
            self.assertEqual(ok["replacements"], 2)
        finally:
            ws.cleanup()

    def test_path_confinement_blocks_escape(self):
        ws = Workspace()
        try:
            session = runner.Session(
                task=fixture_task(),
                arm="rg",
                worktree=ws.repo,
                env=runner.verifier.make_env(None),
                phantom_data=ws.dir / "phantom",
                budget=1000,
                tool_timeout_s=10,
                bin_dir=ws.dir,
                trace=lambda _e: None,
            )
            with self.assertRaises(ValueError):
                session.read_file({"path": "../../etc/passwd"})
        finally:
            ws.cleanup()


if __name__ == "__main__":
    unittest.main(verbosity=2)
