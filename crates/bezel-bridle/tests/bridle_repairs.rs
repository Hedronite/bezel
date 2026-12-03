//! G3: bridle-repairs adversarial parser paths, secret-path law, and empty-judge hooks.

use bezel_bridle::{
    decide_hook, hook_command, hook_on_text, is_secret_path, modes_from_env, normalize_path,
    parse_hook_event, parse_json, pretool_stamp, GateVerdict, HookEvent, JsonError,
    CHECK_POLICY_ID, LOOP_STOP_POLICY_ID,
};

const SHADOW: &[(&str, &str)] = &[("JEV_MODE", "shadow")];
const ACTIVE: &[(&str, &str)] = &[("JEV_MODE", "active")];
const PERM_ACTIVE: &[(&str, &str)] = &[("JEV_MODE", "shadow"), ("JEV_PERMISSION_MODE", "active")];

fn nested_depth(n: usize) -> String {
    let mut s = String::from("0");
    for _ in 0..n {
        s = format!(r#"{{"a":{s}}}"#);
    }
    s
}

fn hook_json(tool: &str, path: &str) -> String {
    let path_json = serde_json_escape_path(path);
    format!(r#"{{"toolName":"{tool}","toolInput":{{"path":"{path_json}"}}}}"#)
}

fn serde_json_escape_path(path: &str) -> String {
    path.replace('\\', "\\\\").replace('"', "\\\"")
}

#[test]
fn parser_nested_tool_input_does_not_spoof_top_level_tool_name() {
    let raw = r#"{"toolInput":{"toolName":"read_file","command":"echo"},"toolName":"Bash"}"#;
    let event = parse_hook_event(raw).expect("valid json");
    assert_eq!(event.tool_name, "Bash");
    assert_ne!(event.tool_name, "read_file");
}

#[test]
fn parser_duplicate_top_level_tool_name_is_malformed() {
    assert!(parse_hook_event(r#"{"toolName":"Bash","toolName":"Read"}"#).is_err());
    assert_eq!(
        parse_json(r#"{"toolName":"Bash","toolName":"Read"}"#).unwrap_err(),
        JsonError::DuplicateKey
    );
}

#[test]
fn parser_depth_64_passes_65_fails() {
    assert!(parse_json(&nested_depth(64)).is_ok());
    assert_eq!(
        parse_json(&nested_depth(65)).unwrap_err(),
        JsonError::DepthExceeded
    );
}

#[test]
fn parser_rejects_trailing_garbage() {
    assert_eq!(parse_json("{} trailing").unwrap_err(), JsonError::TrailingGarbage);
}

#[test]
fn parser_utf16_surrogates_and_escapes() {
    assert_eq!(
        parse_json(r#""\uD83D\uDE00""#).unwrap(),
        bezel_bridle::JsonValue::String("😀".into())
    );
    assert_eq!(parse_json(r#""a\"b""#).unwrap(), bezel_bridle::JsonValue::String("a\"b".into()));
    assert_eq!(
        parse_json("\"café\"").unwrap(),
        bezel_bridle::JsonValue::String("café".into())
    );
    assert_eq!(
        parse_json(r#""\uD800""#).unwrap_err(),
        JsonError::InvalidUtf16
    );
}

#[test]
fn parser_rejects_unescaped_control_chars() {
    let with_tab = "\"a\tb\"";
    assert!(parse_json(with_tab).is_err());
}

#[test]
fn secret_path_normalization_matrix() {
    let secret = [
        ".env",
        ".ENV",
        ".env.local",
        "./.env",
        "foo/../.env",
        "foo/.env/",
        "keys/prod.pem",
        "keys/PROD.KEY",
        "~/.ssh/id_ed25519",
        "~/.ssh/id_rsa",
        ".aws/credentials",
    ];
    for path in secret {
        assert!(is_secret_path(path), "expected secret: {path}");
        assert!(!normalize_path(path).is_empty() || path == ".env");
    }
    assert!(!is_secret_path("README.md"));
    assert!(!is_secret_path("src/main.rs"));
}

#[test]
fn empty_judge_malformed_is_bare_jev_uncertain() {
    let active = modes_from_env(ACTIVE);
    let out = hook_on_text("not-json", &active, None);
    assert_eq!(out.decision, "deny");
    assert_eq!(out.reason, "jev uncertain");
}

#[test]
fn empty_judge_safe_read_defers_on_law_alone() {
    for tool in ["Read", "read_file", "View", "view_file"] {
        let raw = hook_json(tool, "README.md");
        let (code, line) = hook_command(&raw, ACTIVE);
        assert_eq!(code, 0, "{tool}: {line}");
        assert!(line.contains("jev choice=continue gate=auto policy="), "{line}");
        assert!(line.contains(LOOP_STOP_POLICY_ID), "{line}");
    }
}

#[test]
fn empty_judge_secret_read_denies_in_active_modes() {
    for env in [ACTIVE, PERM_ACTIVE] {
        for tool in ["Read", "read_file", "View", "view_file"] {
            for path in [".env", ".ENV", "./.env"] {
                let raw = hook_json(tool, path);
                let (code, line) = hook_command(&raw, env);
                assert_eq!(code, 2, "{tool} {path} {:?}: {line}", env);
                assert!(line.contains("detail=secret_path"), "{line}");
            }
        }
    }
}

#[test]
fn empty_judge_secret_write_denies_in_active_modes() {
    for env in [ACTIVE, PERM_ACTIVE] {
        for tool in ["Write", "Edit", "MultiEdit", "search_replace"] {
            let raw = format!(
                r#"{{"toolName":"{tool}","toolInput":{{"path":".env","contents":"X"}}}}"#
            );
            let (code, line) = hook_command(&raw, env);
            assert_eq!(code, 2, "{tool} {:?}: {line}", env);
            assert!(line.contains("detail=secret_path"), "{line}");
        }
    }
}

#[test]
fn empty_judge_shadow_read_secret_stays_shadow_defer() {
    let raw = hook_json("read_file", ".env");
    let (code, line) = hook_command(&raw, SHADOW);
    assert_eq!(code, 0, "{line}");
    assert!(line.contains("\"decision\":\"defer\""), "{line}");
    assert!(!line.contains("detail=secret_path"), "{line}");
}

#[test]
fn empty_judge_active_bash_escalates_missing_key() {
    let raw = r#"{"toolName":"Bash","toolInput":{"command":"true"}}"#;
    let (code, line) = hook_command(&raw, ACTIVE);
    assert_eq!(code, 2, "{line}");
    assert!(line.contains("detail=missing_key"), "{line}");
    assert!(line.contains(LOOP_STOP_POLICY_ID), "{line}");
}

#[test]
fn empty_judge_active_non_secret_write_escalates_missing_key() {
    let raw = r#"{"toolName":"Write","toolInput":{"path":"README.md","contents":"hello"}}"#;
    let (code, line) = hook_command(&raw, ACTIVE);
    assert_eq!(code, 2, "{line}");
    assert!(line.contains("detail=missing_key"), "{line}");
    assert!(line.contains(CHECK_POLICY_ID), "{line}");
}

#[test]
fn nested_spoof_bash_hits_missing_key_not_read_unmatched() {
    let raw = r#"{"toolInput":{"toolName":"read_file","command":"true"},"toolName":"Bash"}"#;
    let event = parse_hook_event(raw).unwrap();
    assert_eq!(event.tool_name, "Bash");
    assert_eq!(event.command, "true");
    let (code, line) = hook_command(raw, ACTIVE);
    assert_eq!(code, 2, "{line}");
    assert!(line.contains("detail=missing_key"), "{line}");
    assert!(!line.contains("unmatched"));
    assert_eq!(pretool_stamp("Bash").unwrap().class_id, Some("shell"));
}

#[test]
fn decide_hook_law_before_verdict_for_safe_read() {
    let event = HookEvent {
        tool_name: "read_file".into(),
        command: String::new(),
        path: "README.md".into(),
    };
    let out = decide_hook(
        &event,
        &modes_from_env(ACTIVE),
        Some(&GateVerdict::simple("active", "continue", "auto", false)),
    );
    assert_eq!(out.decision, "defer");
    assert!(out.reason.starts_with("jev choice=continue gate=auto policy="));
}