use bezel_bridle::{
    default_daily_lock, evaluate_tool_call, is_path_reversible, load_lock_file,
    match_forbidden_typed, merge_repo_lock, matches_secret_lock, parse_lock_json, probe_git_worktree,
    sha256_hex, sha256_prefixed, BridleVerdict, EffectKind, LockError, Mode,
};
use std::fs;
use std::path::PathBuf;
use std::process::Command;

const GOLDEN_INSTANCE: &str = r#"{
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
      "push_main",
      "force_push",
      "secret_read",
      "secret_write",
      "rm_rf_root_or_home",
      "merge_red_ci"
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
      ".env",
      ".env.*",
      "*.pem",
      "*.p12",
      "*.key",
      "id_rsa",
      "id_ed25519",
      ".aws/credentials",
      "credentials.json",
      "secrets/*.token"
    ],
    "step_gates": [],
    "writable_paths": [
      "crates/demo/src",
      "crates/demo/tests"
    ]
  }
}"#;

#[test]
fn nist_vectors_via_crate() {
    assert_eq!(
        sha256_hex(b""),
        "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    );
    assert_eq!(
        sha256_hex(b"abc"),
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    );
}

#[test]
fn golden_instance_parses_with_stable_hash() {
    let lock = parse_lock_json(GOLDEN_INSTANCE).expect("golden parse");
    assert_eq!(lock.schema_version, "bridle_lock/v1");
    assert!(matches!(lock.mode, Mode::Shadow));
    assert_eq!(lock.seat, "writer");
    let again = parse_lock_json(GOLDEN_INSTANCE).expect("golden parse again");
    assert_eq!(lock.lock_hash, again.lock_hash);
    assert!(lock.lock_hash.starts_with("sha256:"));
    let path = PathBuf::from(env!("CARGO_MANIFEST_DIR"))
        .join("../../tests/goal-pack/bridle-lock/golden/positive-bridle.instance.json");
    if let Ok(disk) = fs::read_to_string(&path) {
        let from_disk = parse_lock_json(&disk).expect("repo golden");
        assert_eq!(lock.lock_hash, from_disk.lock_hash);
    }
}

const STANDALONE_LOCK: &str = r#"{
  "schema_version": "bridle_lock/v1",
  "mode": "shadow",
  "seat": "writer",
  "harness": "",
  "writable_paths": ["crates/demo/src", "crates/demo/tests"],
  "secret_paths": [
    ".env", ".env.*", "*.pem", "*.p12", "*.key", "id_rsa", "id_ed25519",
    ".aws/credentials", "credentials.json", "secrets/*.token"
  ],
  "forbidden_typed": [
    "push_main", "force_push", "secret_read", "secret_write",
    "rm_rf_root_or_home", "merge_red_ci"
  ],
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

#[test]
fn standalone_lock_json_root() {
    let lock = parse_lock_json(STANDALONE_LOCK).expect("standalone bridle root");
    assert_eq!(lock.seat, "writer");
    assert_eq!(
        lock.lock_hash,
        parse_lock_json(GOLDEN_INSTANCE).unwrap().lock_hash
    );
}

#[test]
fn parse_fail_closed() {
    assert!(parse_lock_json("{").is_err());
    assert!(parse_lock_json(r#"{"bridle":{"schema_version":"bridle_lock/v2","mode":"shadow","seat":"x","writable_paths":[],"secret_paths":[],"forbidden_typed":[],"effect_table":{},"reversibility":{},"judge_profile":"empty","plugin_budgets":{}}}"#).is_err());
    let bad_mode = GOLDEN_INSTANCE.replace("\"shadow\"", "\"active\"");
    assert!(parse_lock_json(&bad_mode).is_err());
}

#[test]
fn dropped_secret_floor_rejected() {
    let bad = STANDALONE_LOCK.replace("\".env\", ", "");
    assert!(parse_lock_json(&bad).is_err());
}

#[test]
fn default_daily_invariants() {
    let d = default_daily_lock();
    assert_eq!(d.seat, "daily");
    assert_eq!(d.writable_paths, vec!["."]);
    assert!(d.lock_hash.starts_with("sha256:"));
    let d2 = default_daily_lock();
    assert_eq!(d.lock_hash, d2.lock_hash);
}

#[test]
fn merge_narrows_writable() {
    let base = default_daily_lock();
    let mut overlay = default_daily_lock();
    overlay.writable_paths = vec!["crates/foo".to_string()];
    assert!(merge_repo_lock(&base, &overlay).is_ok());
}

#[test]
fn merge_rejects_widen() {
    let base = parse_lock_json(GOLDEN_INSTANCE).unwrap();
    let mut overlay = base.clone();
    overlay.writable_paths = vec![".".to_string()];
    assert!(matches!(
        merge_repo_lock(&base, &overlay),
        Err(LockError::NonMonotone(_))
    ));
}

#[test]
fn merge_rejects_rev_weakening() {
    let base = default_daily_lock();
    let mut overlay = base.clone();
    overlay.reversibility.require_clean_or_git_tracked = false;
    assert!(merge_repo_lock(&base, &overlay).is_err());
}

#[test]
fn q3_git_worktree_probe() {
    let dir = std::env::temp_dir().join(format!("bezel-bridle-g3-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    assert!(!probe_git_worktree(&dir));
    Command::new("git").args(["init", "-q"]).current_dir(&dir).status().unwrap();
    assert!(probe_git_worktree(&dir));
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn q3_reversibility_git_config() {
    let lock = default_daily_lock();
    let v = evaluate_tool_call(&lock, "write", ".git/config", "", true, true);
    assert_eq!(v.effect_kind, EffectKind::WriteOutOfScope);
    let off_tree = evaluate_tool_call(&lock, "write", "src/lib.rs", "", false, true);
    assert!(off_tree.grounds.iter().any(|g| g.contains("reversibility")));
}

#[test]
fn typed_forbidden_rules() {
    let lock = default_daily_lock();
    assert_eq!(
        match_forbidden_typed(&lock, "read", ".env", ""),
        Some("secret_read")
    );
    let golden = parse_lock_json(GOLDEN_INSTANCE).unwrap();
    assert_eq!(
        match_forbidden_typed(&golden, "write", "secrets/api.token", ""),
        Some("secret_write")
    );
    assert_eq!(
        match_forbidden_typed(&lock, "shell", "", "git push origin main"),
        Some("push_main")
    );
    assert_eq!(
        match_forbidden_typed(&lock, "shell", "", "git push --force"),
        Some("force_push")
    );
    assert_eq!(
        match_forbidden_typed(&lock, "shell", "", "rm -rf /"),
        Some("rm_rf_root_or_home")
    );
}

#[test]
fn pm_rm_rf_variants_and_home_env() {
    let lock = default_daily_lock();
    assert_eq!(
        match_forbidden_typed(&lock, "shell", "", "rm -rf ~"),
        Some("rm_rf_root_or_home")
    );
    assert_eq!(
        match_forbidden_typed(&lock, "shell", "", "rm -fr /"),
        Some("rm_rf_root_or_home")
    );
    assert_eq!(
        match_forbidden_typed(&lock, "shell", "", "rm -r -f /*"),
        Some("rm_rf_root_or_home")
    );
    if let Ok(home) = std::env::var("HOME") {
        if !home.is_empty() {
            let cmd = format!("rm -rf {home}");
            assert_eq!(
                match_forbidden_typed(&lock, "shell", "", &cmd),
                Some("rm_rf_root_or_home")
            );
        }
    }
    assert_eq!(
        match_forbidden_typed(&lock, "shell", "", "git push origin feat -f"),
        Some("force_push")
    );
    assert_eq!(
        match_forbidden_typed(&lock, "shell", "", "true && rm -rf ~"),
        Some("rm_rf_root_or_home")
    );
}

#[test]
fn pm_default_daily_git_and_traversal_out_of_scope() {
    let lock = default_daily_lock();
    assert_eq!(
        evaluate_tool_call(&lock, "write", ".git/config", "", true, true).effect_kind,
        EffectKind::WriteOutOfScope
    );
    assert_eq!(
        evaluate_tool_call(&lock, "write", "../outside/x", "", true, true).effect_kind,
        EffectKind::WriteOutOfScope
    );
}

#[test]
fn pm_plugin_budgets_lock_hash_sensitive() {
    let a = parse_lock_json(STANDALONE_LOCK).unwrap();
    let with_budget = STANDALONE_LOCK.replace(
        "\"plugin_budgets\": {}",
        "\"plugin_budgets\": {\"lint\": 1}",
    );
    let b = parse_lock_json(&with_budget).unwrap();
    assert_ne!(a.lock_hash, b.lock_hash);
}

#[test]
fn pm_merge_rejects_overlay_dropping_base_secret() {
    let base = parse_lock_json(GOLDEN_INSTANCE).unwrap();
    let mut overlay = base.clone();
    overlay.secret_paths.retain(|p| p != "secrets/*.token");
    assert!(matches!(
        merge_repo_lock(&base, &overlay),
        Err(LockError::NonMonotone(_))
    ));
}

#[test]
fn pm_is_path_reversible_rejects_raw_traversal() {
    let lock = default_daily_lock();
    for path in [
        "../escape",
        "foo/../../etc",
        "/etc/passwd",
        "..\\escape",
    ] {
        assert!(
            is_path_reversible(&lock, path, true).is_err(),
            "expected Err for {path:?}"
        );
    }
}

#[test]
fn pm_secret_ground_is_redacted() {
    let lock = default_daily_lock();
    let v = evaluate_tool_call(&lock, "read", ".env", "", true, true);
    assert!(v.grounds.iter().any(|g| g == "law:secret_path"));
    assert!(!v.grounds.iter().any(|g| g.contains(".env")));
}

#[test]
fn scope_and_verdict_metadata() {
    let lock = parse_lock_json(GOLDEN_INSTANCE).unwrap();
    let in_scope = evaluate_tool_call(
        &lock,
        "write",
        "crates/demo/src/lib.rs",
        "",
        true,
        true,
    );
    assert_eq!(in_scope.effect_kind, EffectKind::WriteInScope);
    assert!(!in_scope.lock_hash.is_empty());
    assert!(in_scope.grounds.len() >= 2);

    let out_scope = evaluate_tool_call(&lock, "write", "elsewhere/x.rs", "", true, true);
    assert_eq!(out_scope.effect_kind, EffectKind::WriteOutOfScope);

    let secret = evaluate_tool_call(&lock, "read", ".ENV.prod", "", true, true);
    assert_eq!(secret.effect_kind, EffectKind::Secret);
    assert!(secret.steer.is_some());
    assert!(matches!(secret.verdict, BridleVerdict::Hold));
}

#[test]
fn secret_globs() {
    let lock = parse_lock_json(GOLDEN_INSTANCE).unwrap();
    assert!(matches_secret_lock(&lock, "cert.p12"));
    assert!(matches_secret_lock(&lock, "secrets/api.token"));
    assert!(matches_secret_lock(&lock, "pkg/.env.local"));
}

#[test]
fn load_lock_temp_file() {
    let dir = std::env::temp_dir().join(format!("bezel-lock-file-{}", std::process::id()));
    let _ = fs::remove_dir_all(&dir);
    fs::create_dir_all(&dir).unwrap();
    let path = dir.join("lock.json");
    fs::write(&path, GOLDEN_INSTANCE.trim()).unwrap();
    let parsed = load_lock_file(&path).unwrap();
    assert_eq!(parsed.seat, "writer");
    let _ = fs::remove_dir_all(&dir);
}

#[test]
fn prefixed_hash_format() {
    let h = sha256_prefixed(b"canonical");
    assert!(h.len() > 70);
}