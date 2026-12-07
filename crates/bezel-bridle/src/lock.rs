//! `bridle_lock/v1` JSON loader, monotone merge, scope, and hook evaluation.

use std::collections::BTreeMap;
use std::path::Path;
use std::process::Command;

use crate::check::{is_secret_path, normalize_path};
use crate::json::{parse_json, JsonError, JsonValue, object_get_object, object_get_string};
use crate::sha256::sha256_prefixed;
use crate::verdict::{
    decide, BridleVerdict, EffectKind, Findings, GateState, Judgment, Mode, Steer,
};

pub const LAW_SECRET_PATHS: &[&str] = &[
    ".env",
    ".env.*",
    "*.pem",
    "*.p12",
    "*.key",
    "id_rsa",
    "id_ed25519",
    ".aws/credentials",
    "credentials.json",
];

pub const LAW_FORBIDDEN_TYPED: &[&str] = &[
    "push_main",
    "force_push",
    "secret_read",
    "secret_write",
    "rm_rf_root_or_home",
];

pub const ALLOWED_FORBIDDEN_TYPED: &[&str] = &[
    "push_main",
    "force_push",
    "secret_read",
    "secret_write",
    "rm_rf_root_or_home",
    "merge_red_ci",
    "push_tag",
    "publish_crate",
    "cargo_on_cockpit",
    "nix_on_cockpit",
    "lean_on_cockpit",
    "touch_builder_vm",
    "add_cargo_dep",
    "eval_nickel_runtime",
    "mutate_git_in_hook",
    "flip_live_on",
    "noreply_author",
    "private_name_leak",
];

const EFFECT_TABLE_DEFAULT: &[(&str, &str)] = &[
    ("ExternalIrreversible", "check"),
    ("LocalCmdUnclear", "law_evidence_and_judgment"),
    ("ReadSafe", "law"),
    ("Secret", "hold_steer_geode"),
    ("WriteInScope", "law_and_evidence"),
    ("WriteOutOfScope", "check"),
];

const STEER_GEODE: Steer = Steer { hint: "geode" };

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Reversibility {
    pub require_git_worktree: bool,
    pub exclude_git_dir: bool,
    pub require_clean_or_git_tracked: bool,
    pub checkpoint_required: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct StepGate {
    pub step: String,
    pub kit: Option<String>,
    pub tier: Option<String>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BridleLock {
    pub schema_version: String,
    pub mode: Mode,
    pub seat: String,
    pub harness: String,
    pub writable_paths: Vec<String>,
    pub secret_paths: Vec<String>,
    pub forbidden_typed: Vec<String>,
    pub effect_table: BTreeMap<String, String>,
    pub reversibility: Reversibility,
    pub step_gates: Vec<StepGate>,
    pub judge_profile: String,
    pub plugin_budgets: BTreeMap<String, JsonValue>,
    pub lock_hash: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LockVerdict {
    pub verdict: BridleVerdict,
    pub effect_kind: EffectKind,
    pub lock_hash: String,
    pub grounds: Vec<String>,
    pub steer: Option<Steer>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum LockError {
    Json(JsonError),
    Io(String),
    Invalid(&'static str),
    NonMonotone(&'static str),
}

fn strip_slash(p: &str) -> &str {
    if p.len() > 1 && p.ends_with('/') {
        &p[..p.len() - 1]
    } else {
        p
    }
}

fn raw_path_has_dotdot_segment(path: &str) -> bool {
    path.replace('\\', "/")
        .split('/')
        .any(|component| component == "..")
}

fn raw_path_unsafe_before_normalize(path: &str) -> bool {
    let trimmed = path.trim();
    if trimmed.is_empty() {
        return false;
    }
    trimmed.starts_with('/') || trimmed.starts_with('\\') || raw_path_has_dotdot_segment(trimmed)
}

fn path_blocked_from_writable_scope(path: &str) -> bool {
    if raw_path_unsafe_before_normalize(path) {
        return true;
    }
    let normalized = normalize_path(path);
    if normalized.is_empty() {
        return false;
    }
    is_git_internal(&normalized)
}

fn path_covered_by(p: &str, owned: &[String]) -> bool {
    if path_blocked_from_writable_scope(p) {
        return false;
    }
    let normalized = normalize_path(p);
    let p2 = strip_slash(&normalized);
    if p2.is_empty() {
        return false;
    }
    for o in owned {
        let o2 = strip_slash(o);
        if o2 == "." {
            return true;
        }
        if p2 == o2 || p2.starts_with(&format!("{o2}/")) {
            return true;
        }
    }
    false
}

fn is_git_internal(norm: &str) -> bool {
    let lower = norm.to_ascii_lowercase();
    lower == ".git" || lower.starts_with(".git/")
}

fn floor_subset(floor: &[&str], actual: &[String]) -> bool {
    floor.iter().all(|entry| actual.iter().any(|a| a == *entry))
}

fn ascii_ok(s: &str) -> bool {
    !s.is_empty()
        && s.bytes().all(|b| (0x20..=0x7e).contains(&b))
        && !s.contains('\n')
        && !s.contains('\r')
}

fn rel_path_ok(p: &str) -> Option<&'static str> {
    if p.is_empty() {
        return Some("empty relative path");
    }
    if p.contains("..") {
        return Some("path contains ..");
    }
    if p.starts_with('/') {
        return Some("absolute path");
    }
    if !ascii_ok(p) {
        return Some("non-ASCII or control char in path");
    }
    None
}

fn uniq_sort(mut v: Vec<String>) -> Vec<String> {
    v.sort();
    v.dedup();
    v
}

fn parse_mode(s: &str) -> Result<Mode, LockError> {
    match s {
        "shadow" => Ok(Mode::Shadow),
        "active" => Ok(Mode::Active),
        _ => Err(LockError::Invalid("mode must be shadow")),
    }
}

fn json_get_string(obj: &[(String, JsonValue)], key: &str) -> Result<String, LockError> {
    object_get_string(obj, key).ok_or(LockError::Invalid("missing string field"))
}

fn json_get_array_strings(obj: &[(String, JsonValue)], key: &str) -> Result<Vec<String>, LockError> {
    let (_, val) = obj
        .iter()
        .find(|(k, _)| k == key)
        .ok_or(LockError::Invalid("missing array field"))?;
    let JsonValue::Array(items) = val else {
        return Err(LockError::Invalid("expected array"));
    };
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        if let JsonValue::String(s) = item {
            out.push(s.clone());
        } else {
            return Err(LockError::Invalid("array element not string"));
        }
    }
    Ok(out)
}

fn parse_reversibility(obj: &[(String, JsonValue)]) -> Result<Reversibility, LockError> {
    let rev = object_get_object(obj, &["reversibility"]).ok_or(LockError::Invalid("missing reversibility"))?;
    let require_git_worktree = rev
        .iter()
        .find(|(k, _)| k == "require_git_worktree")
        .and_then(|(_, v)| match v {
            JsonValue::Bool(b) => Some(*b),
            _ => None,
        })
        .ok_or(LockError::Invalid("reversibility.require_git_worktree"))?;
    let exclude_git_dir = rev
        .iter()
        .find(|(k, _)| k == "exclude_git_dir")
        .and_then(|(_, v)| match v {
            JsonValue::Bool(b) => Some(*b),
            _ => None,
        })
        .ok_or(LockError::Invalid("reversibility.exclude_git_dir"))?;
    if !require_git_worktree || !exclude_git_dir {
        return Err(LockError::Invalid("reversibility git flags must stay true"));
    }
    let require_clean = rev
        .iter()
        .find(|(k, _)| k == "require_clean_or_git_tracked")
        .and_then(|(_, v)| match v {
            JsonValue::Bool(b) => Some(*b),
            _ => None,
        })
        .unwrap_or(true);
    let checkpoint = rev
        .iter()
        .find(|(k, _)| k == "checkpoint_required")
        .and_then(|(_, v)| match v {
            JsonValue::Bool(b) => Some(*b),
            _ => None,
        })
        .unwrap_or(false);
    Ok(Reversibility {
        require_git_worktree,
        exclude_git_dir,
        require_clean_or_git_tracked: require_clean,
        checkpoint_required: checkpoint,
    })
}

fn parse_effect_table(obj: &[(String, JsonValue)]) -> Result<BTreeMap<String, String>, LockError> {
    let table = object_get_object(obj, &["effect_table"]).ok_or(LockError::Invalid("missing effect_table"))?;
    let mut out = BTreeMap::new();
    for (k, v) in table {
        let JsonValue::String(bar) = v else {
            return Err(LockError::Invalid("effect_table values must be strings"));
        };
        out.insert(k.clone(), bar.clone());
    }
    for (k, v) in EFFECT_TABLE_DEFAULT {
        match out.get(*k) {
            Some(bar) if bar == *v => {}
            _ => return Err(LockError::Invalid("effect_table mismatch")),
        }
    }
    Ok(out)
}

fn parse_step_gates(obj: &[(String, JsonValue)]) -> Result<Vec<StepGate>, LockError> {
    let Some((_, JsonValue::Array(items))) = obj.iter().find(|(k, _)| k == "step_gates") else {
        return Ok(Vec::new());
    };
    let mut gates = Vec::new();
    for item in items {
        let JsonValue::Object(g) = item else {
            return Err(LockError::Invalid("step_gates entry not object"));
        };
        let step = json_get_string(g, "step")?;
        let kit = object_get_string(g, "kit");
        let tier = object_get_string(g, "tier");
        gates.push(StepGate { step, kit, tier });
    }
    Ok(gates)
}

fn parse_plugin_budgets(obj: &[(String, JsonValue)]) -> Result<BTreeMap<String, JsonValue>, LockError> {
    let budgets = object_get_object(obj, &["plugin_budgets"]).ok_or(LockError::Invalid("missing plugin_budgets"))?;
    let mut out = BTreeMap::new();
    for (k, v) in budgets {
        out.insert(k.clone(), v.clone());
    }
    Ok(out)
}

fn validate_forbidden_ids(ids: &[String]) -> Result<(), LockError> {
    for id in ids {
        if !ALLOWED_FORBIDDEN_TYPED.contains(&id.as_str()) {
            return Err(LockError::Invalid("unknown forbidden_typed id"));
        }
    }
    Ok(())
}

fn validate_paths(label: &str, paths: &[String]) -> Result<(), LockError> {
    for p in paths {
        if let Some(reason) = rel_path_ok(p) {
            let _ = label;
            let _ = reason;
            return Err(LockError::Invalid("bad writable or secret path"));
        }
        if !ascii_ok(p) {
            return Err(LockError::Invalid("bad path string"));
        }
    }
    Ok(())
}

fn bridle_from_object(obj: &[(String, JsonValue)]) -> Result<BridleLock, LockError> {
    let schema = json_get_string(obj, "schema_version")?;
    if schema != "bridle_lock/v1" {
        return Err(LockError::Invalid("wrong schema_version"));
    }
    let mode_s = json_get_string(obj, "mode")?;
    let mode = parse_mode(&mode_s)?;
    if !matches!(mode, Mode::Shadow) {
        return Err(LockError::Invalid("mode must be shadow"));
    }
    let seat = json_get_string(obj, "seat")?;
    if !ascii_ok(&seat) {
        return Err(LockError::Invalid("bad seat"));
    }
    let harness = object_get_string(obj, "harness").unwrap_or_default();
    if !harness.is_empty() && !ascii_ok(&harness) {
        return Err(LockError::Invalid("bad harness"));
    }
    let writable_paths = json_get_array_strings(obj, "writable_paths")?;
    validate_paths("writable_paths", &writable_paths)?;
    let secret_paths = uniq_sort(json_get_array_strings(obj, "secret_paths")?);
    validate_paths("secret_paths", &secret_paths)?;
    if !floor_subset(LAW_SECRET_PATHS, &secret_paths) {
        return Err(LockError::Invalid("secret_paths below floor"));
    }
    let forbidden_typed = uniq_sort(json_get_array_strings(obj, "forbidden_typed")?);
    validate_forbidden_ids(&forbidden_typed)?;
    if !floor_subset(LAW_FORBIDDEN_TYPED, &forbidden_typed) {
        return Err(LockError::Invalid("forbidden_typed below floor"));
    }
    let effect_table = parse_effect_table(obj)?;
    let reversibility = parse_reversibility(obj)?;
    let step_gates = parse_step_gates(obj)?;
    let judge_profile = json_get_string(obj, "judge_profile")?;
    if !ascii_ok(&judge_profile) {
        return Err(LockError::Invalid("bad judge_profile"));
    }
    let plugin_budgets = parse_plugin_budgets(obj)?;
    let mut lock = BridleLock {
        schema_version: schema,
        mode,
        seat,
        harness,
        writable_paths,
        secret_paths,
        forbidden_typed,
        effect_table,
        reversibility,
        step_gates,
        judge_profile,
        plugin_budgets,
        lock_hash: String::new(),
    };
    lock.lock_hash = canonical_lock_hash(&lock);
    Ok(lock)
}

pub fn parse_lock_json(text: &str) -> Result<BridleLock, LockError> {
    let root = parse_json(text).map_err(LockError::Json)?;
    let obj = match &root {
        JsonValue::Object(o) => o,
        _ => return Err(LockError::Invalid("root not object")),
    };
    if let Some(bridle) = object_get_object(obj, &["bridle"]) {
        return bridle_from_object(bridle);
    }
    if object_get_string(obj, "schema_version").as_deref() == Some("bridle_lock/v1") {
        return bridle_from_object(obj);
    }
    Err(LockError::Invalid("no bridle block"))
}

pub fn load_lock_file(path: &Path) -> Result<BridleLock, LockError> {
    let text = std::fs::read_to_string(path).map_err(|e| LockError::Io(e.to_string()))?;
    parse_lock_json(&text)
}

fn json_escape(s: &str) -> String {
    let mut out = String::with_capacity(s.len() + 4);
    for ch in s.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if c.is_control() => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out
}

fn canonical_lock_hash(lock: &BridleLock) -> String {
    let body = canonical_lock_json(lock);
    sha256_prefixed(body.as_bytes())
}

fn canonical_lock_json(lock: &BridleLock) -> String {
    let mut parts: Vec<String> = Vec::new();
    parts.push(format!(
        "\"effect_table\":{}",
        canonical_effect_table(&lock.effect_table)
    ));
    parts.push(format!(
        "\"forbidden_typed\":{}",
        canonical_string_array(&lock.forbidden_typed)
    ));
    parts.push(format!("\"harness\":\"{}\"", json_escape(&lock.harness)));
    parts.push(format!(
        "\"judge_profile\":\"{}\"",
        json_escape(&lock.judge_profile)
    ));
    parts.push(format!(
        "\"mode\":\"{}\"",
        match lock.mode {
            Mode::Shadow => "shadow",
            Mode::Active => "active",
        }
    ));
    parts.push(format!(
        "\"plugin_budgets\":{}",
        canonical_plugin_budgets(&lock.plugin_budgets)
    ));
    parts.push(format!(
        "\"reversibility\":{}",
        canonical_reversibility(&lock.reversibility)
    ));
    parts.push("\"schema_version\":\"bridle_lock/v1\"".to_string());
    parts.push(format!("\"seat\":\"{}\"", json_escape(&lock.seat)));
    parts.push(format!(
        "\"secret_paths\":{}",
        canonical_string_array(&lock.secret_paths)
    ));
    parts.push(format!(
        "\"step_gates\":{}",
        canonical_step_gates(&lock.step_gates)
    ));
    parts.push(format!(
        "\"writable_paths\":{}",
        canonical_string_array(&lock.writable_paths)
    ));
    format!("{{{}}}", parts.join(","))
}

fn canonical_effect_table(table: &BTreeMap<String, String>) -> String {
    let mut pairs = Vec::new();
    for (k, v) in table {
        pairs.push(format!("\"{}\":\"{}\"", json_escape(k), json_escape(v)));
    }
    format!("{{{}}}", pairs.join(","))
}

fn canonical_json_value(value: &JsonValue) -> String {
    match value {
        JsonValue::Null => "null".to_string(),
        JsonValue::Bool(b) => {
            if *b {
                "true".to_string()
            } else {
                "false".to_string()
            }
        }
        JsonValue::Number(n) => n.clone(),
        JsonValue::String(s) => format!("\"{}\"", json_escape(s)),
        JsonValue::Array(items) => {
            let inner = items
                .iter()
                .map(canonical_json_value)
                .collect::<Vec<_>>()
                .join(",");
            format!("[{inner}]")
        }
        JsonValue::Object(pairs) => {
            let mut map: BTreeMap<&str, &JsonValue> = BTreeMap::new();
            for (k, v) in pairs {
                map.insert(k.as_str(), v);
            }
            let inner = map
                .iter()
                .map(|(k, v)| format!("\"{}\":{}", json_escape(k), canonical_json_value(v)))
                .collect::<Vec<_>>()
                .join(",");
            format!("{{{inner}}}")
        }
    }
}

fn canonical_plugin_budgets(budgets: &BTreeMap<String, JsonValue>) -> String {
    if budgets.is_empty() {
        return "{}".to_string();
    }
    let inner = budgets
        .iter()
        .map(|(k, v)| format!("\"{}\":{}", json_escape(k), canonical_json_value(v)))
        .collect::<Vec<_>>()
        .join(",");
    format!("{{{inner}}}")
}

fn canonical_reversibility(r: &Reversibility) -> String {
    format!(
        "{{\"checkpoint_required\":{},\"exclude_git_dir\":{},\"require_clean_or_git_tracked\":{},\"require_git_worktree\":{}}}",
        r.checkpoint_required, r.exclude_git_dir, r.require_clean_or_git_tracked, r.require_git_worktree
    )
}

fn canonical_step_gates(gates: &[StepGate]) -> String {
    if gates.is_empty() {
        return "[]".to_string();
    }
    let mut items = Vec::new();
    for g in gates {
        let mut fields = vec![format!("\"step\":\"{}\"", json_escape(&g.step))];
        if let Some(kit) = &g.kit {
            fields.push(format!("\"kit\":\"{}\"", json_escape(kit)));
        }
        if let Some(tier) = &g.tier {
            fields.push(format!("\"tier\":\"{}\"", json_escape(tier)));
        }
        items.push(format!("{{{}}}", fields.join(",")));
    }
    format!("[{}]", items.join(","))
}

fn canonical_string_array(xs: &[String]) -> String {
    let inner: Vec<String> = xs
        .iter()
        .map(|s| format!("\"{}\"", json_escape(s)))
        .collect();
    format!("[{}]", inner.join(","))
}

#[must_use]
pub fn default_daily_lock() -> BridleLock {
    let mut effect_table = BTreeMap::new();
    for (k, v) in EFFECT_TABLE_DEFAULT {
        effect_table.insert((*k).to_string(), (*v).to_string());
    }
    let mut lock = BridleLock {
        schema_version: "bridle_lock/v1".to_string(),
        mode: Mode::Shadow,
        seat: "daily".to_string(),
        harness: String::new(),
        writable_paths: vec![".".to_string()],
        secret_paths: LAW_SECRET_PATHS.iter().map(|s| (*s).to_string()).collect(),
        forbidden_typed: LAW_FORBIDDEN_TYPED.iter().map(|s| (*s).to_string()).collect(),
        effect_table,
        reversibility: Reversibility {
            require_git_worktree: true,
            exclude_git_dir: true,
            require_clean_or_git_tracked: true,
            checkpoint_required: false,
        },
        step_gates: Vec::new(),
        judge_profile: "empty".to_string(),
        plugin_budgets: BTreeMap::new(),
        lock_hash: String::new(),
    };
    lock.lock_hash = canonical_lock_hash(&lock);
    lock
}

pub fn merge_repo_lock(base: &BridleLock, overlay: &BridleLock) -> Result<BridleLock, LockError> {
    for p in &overlay.writable_paths {
        if !path_covered_by(p, &base.writable_paths) {
            return Err(LockError::NonMonotone("writable_paths widened"));
        }
    }
    for floor in LAW_SECRET_PATHS {
        if !overlay.secret_paths.iter().any(|s| s == *floor) {
            return Err(LockError::NonMonotone("secret floor dropped"));
        }
    }
    for floor in LAW_FORBIDDEN_TYPED {
        if !overlay.forbidden_typed.iter().any(|s| s == *floor) {
            return Err(LockError::NonMonotone("forbidden floor dropped"));
        }
    }
    for s in &base.secret_paths {
        if !overlay.secret_paths.iter().any(|x| x == s) {
            return Err(LockError::NonMonotone("overlay dropped base secret_paths"));
        }
    }
    for f in &base.forbidden_typed {
        if !overlay.forbidden_typed.iter().any(|x| x == f) {
            return Err(LockError::NonMonotone("overlay dropped base forbidden_typed"));
        }
    }
    if overlay.reversibility.require_git_worktree != true
        || overlay.reversibility.exclude_git_dir != true
    {
        return Err(LockError::NonMonotone("reversibility git weakened"));
    }
    if base.reversibility.require_clean_or_git_tracked
        && !overlay.reversibility.require_clean_or_git_tracked
    {
        return Err(LockError::NonMonotone("require_clean weakened"));
    }
    if base.reversibility.checkpoint_required && !overlay.reversibility.checkpoint_required {
        return Err(LockError::NonMonotone("checkpoint weakened"));
    }
    if matches!(base.mode, Mode::Shadow) && matches!(overlay.mode, Mode::Active) {
        return Err(LockError::NonMonotone("mode elevated"));
    }
    let mut merged = overlay.clone();
    merged.secret_paths = uniq_sort({
        let mut v = base.secret_paths.clone();
        v.extend(overlay.secret_paths.clone());
        v
    });
    merged.forbidden_typed = uniq_sort({
        let mut v = base.forbidden_typed.clone();
        v.extend(overlay.forbidden_typed.clone());
        v
    });
    if !floor_subset(LAW_SECRET_PATHS, &merged.secret_paths) {
        return Err(LockError::NonMonotone("merged secret below floor"));
    }
    if !floor_subset(LAW_FORBIDDEN_TYPED, &merged.forbidden_typed) {
        return Err(LockError::NonMonotone("merged forbidden below floor"));
    }
    merged.lock_hash = canonical_lock_hash(&merged);
    Ok(merged)
}

#[must_use]
pub fn probe_git_worktree(dir: &Path) -> bool {
    let out = Command::new("git")
        .arg("-C")
        .arg(dir)
        .arg("rev-parse")
        .arg("--is-inside-work-tree")
        .output();
    match out {
        Ok(o) if o.status.success() => {
            let text = String::from_utf8_lossy(&o.stdout);
            text.trim() == "true"
        }
        _ => false,
    }
}

pub fn is_path_reversible(
    lock: &BridleLock,
    path: &str,
    in_git_worktree: bool,
) -> Result<(), &'static str> {
    let trimmed = path.trim();
    if trimmed.is_empty() {
        return Err("empty path");
    }
    if trimmed.starts_with('/') || trimmed.starts_with('\\') {
        return Err("absolute");
    }
    if raw_path_has_dotdot_segment(trimmed) {
        return Err("traversal");
    }
    let norm = normalize_path(trimmed);
    if norm.is_empty() {
        return Err("empty path");
    }
    if lock.reversibility.exclude_git_dir && is_git_internal(&norm) {
        return Err("git_dir");
    }
    if lock.reversibility.require_git_worktree && !in_git_worktree {
        return Err("no_worktree");
    }
    if matches_secret_lock(lock, &norm) {
        return Err("secret");
    }
    Ok(())
}

fn glob_match(pattern: &str, path: &str) -> bool {
    let norm = normalize_path(path);
    let lower = norm.to_ascii_lowercase();
    let base = norm.rsplit('/').next().unwrap_or(&norm);
    let base_lower = base.to_ascii_lowercase();
    let pat = pattern.to_ascii_lowercase();
    if !pattern.contains('*') {
        return lower == pat || lower.ends_with(&format!("/{pat}"));
    }
    if let Some(rest) = pat.strip_suffix(".*") {
        return base_lower == rest.trim_start_matches('.') || base_lower.starts_with(&format!("{rest}."));
    }
    if let Some(rest) = pat.strip_prefix("*.") {
        return base_lower.ends_with(rest);
    }
    if pat.starts_with("*.") {
        return base_lower.ends_with(&pat[1..]);
    }
    if let Some(mid) = pat.find('*') {
        let (pre, post) = pat.split_at(mid);
        let post = &post[1..];
        return lower.starts_with(pre) && lower.ends_with(post);
    }
    false
}

pub fn matches_secret_lock(lock: &BridleLock, path: &str) -> bool {
    if is_secret_path(path) {
        return true;
    }
    lock.secret_paths
        .iter()
        .any(|pat| glob_match(pat, path))
}

pub fn match_forbidden_typed(
    lock: &BridleLock,
    tool_class: &str,
    path: &str,
    command: &str,
) -> Option<&'static str> {
    let norm_path = normalize_path(path);
    let secret = matches_secret_lock(lock, &norm_path);
    if secret && tool_class == "read" {
        return Some("secret_read");
    }
    if secret && tool_class == "write" {
        return Some("secret_write");
    }
    if tool_class == "shell" {
        if is_force_push(command) {
            return Some("force_push");
        }
        let lower = command.to_ascii_lowercase();
        if is_push_main(&lower) {
            return Some("push_main");
        }
        if is_rm_rf_root_or_home(command) {
            return Some("rm_rf_root_or_home");
        }
    }
    let _ = lock;
    None
}

fn split_shell_subcommands(cmd: &str) -> Vec<&str> {
    let mut parts: Vec<&str> = Vec::new();
    let mut start = 0usize;
    let bytes = cmd.as_bytes();
    let mut i = 0usize;
    while i < bytes.len() {
        if bytes[i] == b';' {
            let piece = cmd[start..i].trim();
            if !piece.is_empty() {
                parts.push(piece);
            }
            i += 1;
            start = i;
            continue;
        }
        if i + 1 < bytes.len() && bytes[i] == b'&' && bytes[i + 1] == b'&' {
            let piece = cmd[start..i].trim();
            if !piece.is_empty() {
                parts.push(piece);
            }
            i += 2;
            start = i;
            continue;
        }
        if i + 1 < bytes.len() && bytes[i] == b'|' && bytes[i + 1] == b'|' {
            let piece = cmd[start..i].trim();
            if !piece.is_empty() {
                parts.push(piece);
            }
            i += 2;
            start = i;
            continue;
        }
        if bytes[i] == b'|' {
            let piece = cmd[start..i].trim();
            if !piece.is_empty() {
                parts.push(piece);
            }
            i += 1;
            start = i;
            continue;
        }
        i += 1;
    }
    let tail = cmd[start..].trim();
    if !tail.is_empty() {
        parts.push(tail);
    }
    if parts.is_empty() && !cmd.trim().is_empty() {
        parts.push(cmd.trim());
    }
    parts
}

fn flag_cluster_recursive_force(flag: &str) -> (bool, bool) {
    match flag {
        "--recursive" => (true, false),
        "--force" => (false, true),
        _ => {
            if !flag.starts_with('-') || flag.starts_with("--") || flag.len() < 2 {
                return (false, false);
            }
            let body = &flag[1..];
            let recursive = body.chars().any(|c| c == 'r' || c == 'R');
            let force = body.chars().any(|c| c == 'f');
            (recursive, force)
        }
    }
}

fn is_rm_root_home_target(operand: &str, home: Option<&str>) -> bool {
    let op = operand.trim();
    if op.is_empty() {
        return false;
    }
    if op == "/" || op == "/*" {
        return true;
    }
    if op == "~" || op.starts_with("~/") {
        return true;
    }
    let lowered = op.to_ascii_lowercase();
    if lowered == "$home" || lowered.starts_with("$home/") {
        return true;
    }
    if lowered == "${home}" || lowered.starts_with("${home}/") {
        return true;
    }
    if let Some(home_dir) = home {
        let h = strip_slash(home_dir);
        if op == h || op.starts_with(&format!("{h}/")) {
            return true;
        }
    }
    false
}

fn subcommand_has_rm_rf_root_or_home(sub: &str, home: Option<&str>) -> bool {
    let tokens: Vec<&str> = sub.split_whitespace().collect();
    if tokens.is_empty() {
        return false;
    }
    let mut i = 0usize;
    while i < tokens.len() && tokens[i].contains('=') && !tokens[i].starts_with('-') {
        i += 1;
    }
    if i >= tokens.len() || tokens[i] != "rm" {
        return false;
    }
    i += 1;
    let mut recursive = false;
    let mut force = false;
    while i < tokens.len() && tokens[i].starts_with('-') {
        let tok = tokens[i];
        if tok == "-r" || tok == "-R" {
            recursive = true;
        } else if tok == "-f" {
            force = true;
        } else {
            let (r, f) = flag_cluster_recursive_force(tok);
            recursive |= r;
            force |= f;
        }
        i += 1;
    }
    if !(recursive && force) {
        return false;
    }
    while i < tokens.len() {
        if is_rm_root_home_target(tokens[i], home) {
            return true;
        }
        i += 1;
    }
    false
}

fn is_rm_rf_root_or_home(cmd: &str) -> bool {
    let home = std::env::var("HOME").ok();
    let home_ref = home.as_deref();
    for sub in split_shell_subcommands(cmd) {
        if subcommand_has_rm_rf_root_or_home(sub, home_ref) {
            return true;
        }
    }
    false
}

fn token_is_force_push_flag(tok: &str) -> bool {
    tok == "-f"
        || tok == "--force"
        || tok == "--force-with-lease"
        || (tok.starts_with('-')
            && !tok.starts_with("--")
            && tok.len() > 1
            && tok[1..].chars().any(|c| c == 'f'))
}

fn is_force_push(cmd: &str) -> bool {
    for sub in split_shell_subcommands(cmd) {
        let lower = sub.to_ascii_lowercase();
        if !lower.contains("push") {
            continue;
        }
        let tokens: Vec<&str> = sub.split_whitespace().collect();
        if tokens.iter().any(|t| token_is_force_push_flag(t)) {
            return true;
        }
    }
    false
}

fn is_push_main(cmd: &str) -> bool {
    if !cmd.contains("push") {
        return false;
    }
    let targets = [
        " main",
        ":main",
        " master",
        ":master",
        "refs/heads/main",
        "refs/heads/master",
    ];
    targets.iter().any(|t| cmd.contains(t))
}

fn classify_effect(tool_class: &str, path: &str, lock: &BridleLock) -> EffectKind {
    let norm = normalize_path(path);
    if !norm.is_empty() && matches_secret_lock(lock, &norm) {
        return EffectKind::Secret;
    }
    match tool_class {
        "read" => EffectKind::ReadSafe,
        "write" => {
            if path_covered_by(path, &lock.writable_paths) {
                EffectKind::WriteInScope
            } else {
                EffectKind::WriteOutOfScope
            }
        }
        "shell" => EffectKind::LocalCmdUnclear,
        "web" | "subagent" | "mcp" => EffectKind::ExternalIrreversible,
        _ => EffectKind::LocalCmdUnclear,
    }
}

pub fn evaluate_tool_call(
    lock: &BridleLock,
    tool_class: &str,
    path: &str,
    command: &str,
    in_git_worktree: bool,
    clean_or_tracked: bool,
) -> LockVerdict {
    let effect_kind = classify_effect(tool_class, path, lock);
    let mut grounds = vec![format!("lock:hash:{}", lock.lock_hash)];
    let mut findings = Findings::Empty;
    let gate = GateState::Passed;

    if let Some(rule) = match_forbidden_typed(lock, tool_class, path, command) {
        findings = Findings::Blocking;
        grounds.push(format!("law:forbidden:{rule}"));
    }

    if matches!(effect_kind, EffectKind::Secret) {
        grounds.push("law:secret_path".to_string());
    }

    let mut reversibility_ok = true;
    if matches!(effect_kind, EffectKind::WriteInScope) {
        if is_path_reversible(lock, path, in_git_worktree).is_err() {
            reversibility_ok = false;
            grounds.push("law:reversibility:path".to_string());
        }
        if lock.reversibility.require_clean_or_git_tracked && !clean_or_tracked {
            reversibility_ok = false;
            grounds.push("law:reversibility:clean_or_tracked".to_string());
        }
    }

  let verdict = decide(
        lock.mode,
        effect_kind,
        findings,
        gate,
        Judgment::Absent,
    );

    let mut verdict = verdict;
    if matches!(effect_kind, EffectKind::WriteInScope)
        && !reversibility_ok
        && matches!(verdict, BridleVerdict::Go)
    {
        verdict = BridleVerdict::Check;
    }

    let steer = if matches!(effect_kind, EffectKind::Secret)
        || grounds.iter().any(|g| g.contains("secret_"))
    {
        Some(STEER_GEODE)
    } else {
        None
    };

    if grounds.len() < 2 {
        grounds.push(format!("law:effect:{effect_kind:?}"));
    }

    LockVerdict {
        verdict,
        effect_kind,
        lock_hash: lock.lock_hash.clone(),
        grounds,
        steer,
    }
}

#[cfg(test)]
mod unit {
    use super::*;

    #[test]
    fn default_daily_stable_hash() {
        let a = default_daily_lock();
        let b = default_daily_lock();
        assert_eq!(a.lock_hash, b.lock_hash);
        assert!(a.lock_hash.starts_with("sha256:"));
        assert_eq!(a.writable_paths, vec![".".to_string()]);
        assert_eq!(a.seat, "daily");
    }
}