use bezel_bridle::{
    decide_hook, evaluate_hook_with_lock, hook_command, hook_stdout, modes_from_env,
    parse_hook_event, parse_json, resolve_runtime_lock, HookEvent, JsonValue,
};
use std::fs;
use std::path::PathBuf;
use std::process::Command;

const WRITER_BRIDLE_INSTANCE: &str = r#"{
  "bridle": {
    "effect_table": {
      "ExternalIrreversible": "check",
      "LocalCmdUnclear": "law_evidence_and_judgment",
      "ReadSafe": "law",
      "Secret": "hold_steer_geode",
      "WriteInScope": "law_and_evidence",
      "WriteOutOfScope": "check"
    },
    "forbidden_typed": [
      "push_main", "force_push", "secret_read", "secret_write",
      "rm_rf_root_or_home", "merge_red_ci"
    ],
    "harness": "",
    "judge_profile": "empty",
    "mode": "shadow",
    "plugin_budgets": {},
    "reversibility": {
      "checkpoint_required": false,
      "exclude_git_dir": true,
      "require_clean_or_git_tracked": true,
      "require_git_worktree": true
    },
    "schema_version": "bridle_lock/v1",
    "seat": "writer",
    "secret_paths": [
      ".env", ".env.*", "*.pem", "*.p12", "*.key", "id_rsa", "id_ed25519",
      ".aws/credentials", "credentials.json", "secrets/*.token"
    ],
    "step_gates": [],
    "writable_paths": ["crates/demo/src", "crates/demo/tests"]
  }
}"#;

fn bin() -> PathBuf {
    PathBuf::from(env!("CARGO_BIN_EXE_bezel-bridle"))
}

fn assert_hook_json(stdout: &str) {
    let line = stdout.trim();
    let root = parse_json(line).expect("hook stdout json");
    let JsonValue::Object(obj) = root else {
        panic!("hook root not object");
    };
    let lock_hash = field_string(&obj, "lock_hash");
    let grounds = field_array_strings(&obj, "grounds");
    assert!(!lock_hash.is_empty(), "lock_hash required");
    assert!(!grounds.is_empty(), "grounds required");
}

fn field_string(obj: &[(String, JsonValue)], key: &str) -> String {
    obj.iter()
        .find(|(k, _)| k == key)
        .and_then(|(_, v)| match v {
            JsonValue::String(s) => Some(s.clone()),
            _ => None,
        })
        .unwrap_or_default()
}

fn field_array_strings(obj: &[(String, JsonValue)], key: &str) -> Vec<String> {
    let Some((_, JsonValue::Array(items))) = obj.iter().find(|(k, _)| k == key) else {
        return Vec::new();
    };
    items
        .iter()
        .filter_map(|v| match v {
            JsonValue::String(s) => Some(s.clone()),
            _ => None,
        })
        .collect()
}

fn run_hook(stdin: &str, env: &[(&str, Option<&str>)]) -> (i32, String) {
    let mut cmd = Command::new(bin());
    cmd.arg("hook")
        .stdin(std::process::Stdio::piped())
        .stdout(std::process::Stdio::piped())
        .stderr(std::process::Stdio::piped());
    for (k, v) in env {
        match v {
            Some(val) => {
                cmd.env(k, val);
            }
            None => {
                cmd.env_remove(k);
            }
        }
    }
    let mut child = cmd.spawn().expect("spawn bezel-bridle hook");
    use std::io::Write;
    child
        .stdin
        .take()
        .unwrap()
        .write_all(stdin.as_bytes())
        .unwrap();
    let out = child.wait_with_output().expect("hook output");
    (out.status.code().unwrap_or(1), String::from_utf8_lossy(&out.stdout).to_string())
}

#[test]
fn nested_json_spoof_top_level_tool_name_only() {
    let stdin = r#"{"toolInput":{"toolName":"read_file","path":"src/lib.rs"},"toolName":"Bash","command":"git push --force origin main"}"#;
    let event = parse_hook_event(stdin).expect("parse");
    assert_eq!(event.tool_name, "Bash");
    assert_eq!(event.command, "git push --force origin main");
    let lock = resolve_runtime_lock(None, &std::env::current_dir().unwrap()).expect("lock");
    let meta = evaluate_hook_with_lock(&event, &lock, &std::env::current_dir().unwrap());
    assert_eq!(meta.bridle_verdict, "hold");
    assert!(meta
        .grounds
        .iter()
        .any(|g| g.contains("law:forbidden:force_push")));
    let (_, out) = run_hook(
        stdin,
        &[("JEV_MODE", Some("shadow")), ("JEV_BYPASS", Some(""))],
    );
    assert_hook_json(&out);
    assert!(out.contains("\"bridle_verdict\":\"hold\""));
}

#[test]
fn qa_nested_tool_input_command_overrides_safe_top_level() {
    let stdin = r#"{"toolName":"Bash","command":"echo hi","toolInput":{"command":"git push --force origin main"}}"#;
    let event = parse_hook_event(stdin).expect("parse");
    assert_eq!(event.tool_name, "Bash");
    assert_eq!(event.command, "git push --force origin main");
    assert!(event.path.is_empty());
    let lock = resolve_runtime_lock(None, &std::env::current_dir().unwrap()).expect("lock");
    let meta = evaluate_hook_with_lock(&event, &lock, &std::env::current_dir().unwrap());
    assert_eq!(meta.bridle_verdict, "hold");
    assert!(meta
        .grounds
        .iter()
        .any(|g| g.contains("law:forbidden:force_push")));
    let (_, out) = run_hook(stdin, &[("JEV_MODE", Some("shadow"))]);
    assert_hook_json(&out);
    assert!(out.contains("\"bridle_verdict\":\"hold\""));
}

#[test]
fn qa_nested_tool_input_path_overrides_safe_top_level() {
    let stdin =
        r#"{"toolName":"read_file","path":"src/lib.rs","toolInput":{"path":"../.env"}}"#;
    let event = parse_hook_event(stdin).expect("parse");
    assert_eq!(event.tool_name, "read_file");
    assert_eq!(event.path, "../.env");
    let lock = resolve_runtime_lock(None, &std::env::current_dir().unwrap()).expect("lock");
    let meta = evaluate_hook_with_lock(&event, &lock, &std::env::current_dir().unwrap());
    assert_eq!(meta.bridle_verdict, "hold");
    assert_eq!(meta.effect_kind, "Secret");
    assert!(meta.steer.is_some());
    for g in &meta.grounds {
        assert!(!g.contains(".env"));
    }
    let (_, out) = run_hook(stdin, &[("JEV_MODE", Some("shadow"))]);
    assert_hook_json(&out);
    assert!(!out.contains("../.env"));
    assert!(out.contains("\"effect_kind\":\"Secret\""));
}

#[test]
fn secret_read_hold_with_geode_steer_redacted() {
    let dir = std::env::temp_dir().join(format!("bezel-hook-secret-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    let lock_path = dir.join("goal.instance.json");
    fs::write(&lock_path, WRITER_BRIDLE_INSTANCE).unwrap();
    let lock = resolve_runtime_lock(Some(lock_path.to_str().unwrap()), &dir).expect("lock");
    let paths = ["../.env", ".ENV.local", "certs/server.P12", "secrets/api.token", ".aws/credentials"];
    for path in paths {
        let stdin = format!(r#"{{"toolName":"read_file","toolInput":{{"path":"{path}"}}}}"#);
        let event = parse_hook_event(&stdin).unwrap();
        let meta = evaluate_hook_with_lock(&event, &lock, &std::env::current_dir().unwrap());
        assert_eq!(meta.bridle_verdict, "hold");
        assert_eq!(meta.effect_kind, "Secret");
        assert!(meta.steer.is_some());
        for g in &meta.grounds {
            assert!(!g.contains(".env") && !g.contains("P12") && !g.contains("token"));
        }
        let (_, out) = run_hook(
            &stdin,
            &[
                ("BEZEL_LOCK", Some(lock_path.to_str().unwrap())),
                ("BEZEL_CWD", Some(dir.to_str().unwrap())),
                ("JEV_MODE", Some("shadow")),
            ],
        );
        assert_hook_json(&out);
        assert!(!out.contains(".ENV.local"));
    }
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn bezel_lock_scope_via_env() {
    let dir = std::env::temp_dir().join(format!("bezel-hook-lock-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    let lock_path = dir.join("goal.instance.json");
    fs::write(&lock_path, WRITER_BRIDLE_INSTANCE).unwrap();
    let lock = resolve_runtime_lock(Some(lock_path.to_str().unwrap()), &dir).expect("load");
    let in_scope = HookEvent {
        tool_name: "Write".into(),
        command: String::new(),
        path: "crates/demo/src/lib.rs".into(),
    };
    let meta = evaluate_hook_with_lock(&in_scope, &lock, &dir);
    assert_eq!(meta.effect_kind, "WriteInScope");
    let out_scope = HookEvent {
        tool_name: "Write".into(),
        command: String::new(),
        path: "crates/other/lib.rs".into(),
    };
    assert_eq!(
        evaluate_hook_with_lock(&out_scope, &lock, &dir).effect_kind,
        "WriteOutOfScope"
    );
    let git = HookEvent {
        tool_name: "Write".into(),
        command: String::new(),
        path: ".git/config".into(),
    };
    assert_eq!(
        evaluate_hook_with_lock(&git, &lock, &dir).effect_kind,
        "WriteOutOfScope"
    );
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn typed_forbidden_shell_commands_hold() {
    let cmds = [
        ("git push origin main", "push_main"),
        ("git push origin feat -f", "force_push"),
        ("rm -rf /", "rm_rf_root_or_home"),
        ("rm -fr ~", "rm_rf_root_or_home"),
    ];
    let lock = resolve_runtime_lock(None, &std::env::current_dir().unwrap()).unwrap();
    for (command, id) in cmds {
        let event = HookEvent {
            tool_name: "Bash".into(),
            command: command.into(),
            path: String::new(),
        };
        let meta = evaluate_hook_with_lock(&event, &lock, &std::env::current_dir().unwrap());
        assert_eq!(meta.bridle_verdict, "hold", "{command}");
        assert!(meta.grounds.iter().any(|g| g.contains(id)), "{command}");
    }
}

#[test]
fn repo_local_bezel_lock_overlay() {
    let dir = std::env::temp_dir().join(format!("bezel-hook-overlay-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(dir.join(".bezel")).unwrap();
    let narrow = r#"{
  "schema_version": "bridle_lock/v1",
  "mode": "shadow",
  "seat": "daily",
  "harness": "",
  "writable_paths": ["crates/foo"],
  "secret_paths": [".env", ".env.*", "*.pem", "*.p12", "*.key", "id_rsa", "id_ed25519", ".aws/credentials", "credentials.json"],
  "forbidden_typed": ["push_main", "force_push", "secret_read", "secret_write", "rm_rf_root_or_home"],
  "effect_table": {
    "ExternalIrreversible": "check",
    "LocalCmdUnclear": "law_evidence_and_judgment",
    "ReadSafe": "law",
    "Secret": "hold_steer_geode",
    "WriteInScope": "law_and_evidence",
    "WriteOutOfScope": "check"
  },
  "reversibility": {
    "checkpoint_required": false,
    "exclude_git_dir": true,
    "require_clean_or_git_tracked": true,
    "require_git_worktree": true
  },
  "step_gates": [],
  "judge_profile": "empty",
  "plugin_budgets": {}
}"#;
    fs::write(dir.join(".bezel/lock.json"), narrow).unwrap();
    let ok = resolve_runtime_lock(None, &dir).expect("monotone overlay");
    assert!(ok.lock_hash.starts_with("sha256:"));

    let dropped = narrow.replace("\"push_main\", ", "");
    fs::write(dir.join(".bezel/lock.json"), dropped).unwrap();
    assert!(resolve_runtime_lock(None, &dir).is_err());
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn explicit_bezel_lock_missing_fails_closed() {
    let dir = std::env::temp_dir().join(format!("bezel-hook-missing-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    let missing = dir.join("nope.lock.json");
    assert!(resolve_runtime_lock(Some(missing.to_str().unwrap()), &dir).is_err());
    let stdin = r#"{"toolName":"Bash","toolInput":{"command":"echo hi"}}"#;
    let (_, out) = run_hook(
        stdin,
        &[
            ("BEZEL_LOCK", Some(missing.to_str().unwrap())),
            ("BEZEL_CWD", Some(dir.to_str().unwrap())),
            ("JEV_MODE", Some("shadow")),
        ],
    );
    assert_hook_json(&out);
    assert!(out.contains("\"lock_hash\":\"invalid\""));
    assert!(out.contains("\"bridle_verdict\":\"hold\""));
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn shadow_decision_log_contains_bridle_fields() {
    let dir = std::env::temp_dir().join(format!("bezel-hook-log-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    let log_path = dir.join("shadow.jsonl");
    let stdin = r#"{"toolName":"read_file","toolInput":{"path":".env"}}"#;
    let (_, out) = run_hook(
        stdin,
        &[
            ("BEZEL_SHADOW_LOG", Some(log_path.to_str().unwrap())),
            ("JEV_MODE", Some("shadow")),
        ],
    );
    assert_hook_json(&out);
    let log = fs::read_to_string(&log_path).unwrap();
    assert!(log.contains("lock_hash"));
    assert!(log.contains("grounds"));
    assert!(!log.contains(".env"));
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn hook_command_api_invariant() {
    let stdin = r#"{"toolName":"Bash","toolInput":{"command":"git push origin main"}}"#;
    let (code, out) = hook_command(stdin, &[("JEV_MODE", "shadow")]);
    assert_eq!(code, 0);
    assert_hook_json(&out);
    let stdout = hook_stdout(&decide_hook(
        &parse_hook_event(stdin).unwrap(),
        &modes_from_env(&[("JEV_MODE", "shadow")]),
        None,
    ));
    assert_hook_json(&stdout);
}