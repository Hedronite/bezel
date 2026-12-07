//! PreToolUse adapter. Stdout is one JSON line: `defer` or `deny`. Never `allow`.
//! No client is constructed here.

use crate::json::{object_get_object, object_get_string, parse_json, JsonValue};
use crate::lock::{
    default_daily_lock, evaluate_tool_call, load_lock_file, merge_repo_lock, probe_git_worktree,
    BridleLock, LockError, LockVerdict,
};
use crate::policy::{
    is_jev_bypass, pretool_hook_decision, pretool_stamp, BridleHookMeta, GateVerdict, HookOut,
};
use crate::verdict::{BridleVerdict, EffectKind};
use std::io::Write;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Modes {
    pub jev_mode: &'static str,
    pub bypass: bool,
    pub honors: bool,
    pub has_key: bool,
    pub law_honors: bool,
}

pub fn modes_from_env(pairs: &[(&str, &str)]) -> Modes {
    let get = |key: &str| pairs.iter().find(|(k, _)| *k == key).map(|(_, v)| *v).unwrap_or("");
    let has_key = !get("TYPESAFE_API_KEY").is_empty();
    let active = |value: &str| has_key && value.eq_ignore_ascii_case("active");
    let jev_mode = if get("JEV_MODE").eq_ignore_ascii_case("active") {
        "active"
    } else {
        "shadow"
    };
    let law_honors = jev_mode == "active"
        || get("JEV_PERMISSION_MODE").eq_ignore_ascii_case("active");
    Modes {
        jev_mode,
        bypass: is_jev_bypass(get("JEV_BYPASS")),
        honors: jev_mode == "active" || active(get("JEV_PERMISSION_MODE")) || active(get("JEV_TYPED_CALL_MODE")),
        has_key,
        law_honors,
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HookEvent {
    pub tool_name: String,
    pub command: String,
    pub path: String,
}

pub fn parse_hook_event(text: &str) -> Result<HookEvent, &'static str> {
    let raw = text.trim();
    if raw.is_empty() {
        return Err("empty");
    }
    let value = parse_json(raw).map_err(|_| "malformed")?;
    let JsonValue::Object(top) = value else {
        return Err("malformed");
    };
    let tool_name = object_get_string(&top, "toolName")
        .or_else(|| object_get_string(&top, "tool_name"))
        .unwrap_or_default();
    let top_command = object_get_string(&top, "command").unwrap_or_default();
    let top_path = object_get_string(&top, "path")
        .or_else(|| object_get_string(&top, "file_path"))
        .unwrap_or_default();
    let (command, path) = if let Some(nested) = object_get_object(&top, &["toolInput", "tool_input"]) {
        let nested_command = object_get_string(nested, "command").unwrap_or_default();
        let nested_path = object_get_string(nested, "path")
            .or_else(|| object_get_string(nested, "file_path"))
            .unwrap_or_default();
        (
            if top_command.is_empty() {
                nested_command
            } else {
                top_command
            },
            if top_path.is_empty() { nested_path } else { top_path },
        )
    } else {
        (top_command, top_path)
    };
    Ok(HookEvent {
        tool_name,
        command,
        path,
    })
}

fn secret_path_deny(policy_id: &str) -> HookOut {
    HookOut {
        decision: "deny",
        reason: format!("jev choice=stop gate=hold policy={policy_id} detail=secret_path"),
        exit_code: 2,
        bridle: BridleHookMeta::empty(),
    }
}

fn law_defer(policy_id: &str) -> HookOut {
    HookOut {
        decision: "defer",
        reason: format!("jev choice=continue gate=auto policy={policy_id}"),
        exit_code: 0,
        bridle: BridleHookMeta::empty(),
    }
}

fn pretool_law_hook(event: &HookEvent, stamp: &crate::policy::Stamp, modes: &Modes) -> Option<HookOut> {
    if !modes.law_honors || modes.has_key {
        return None;
    }
    let class = stamp.class_id?;
    let policy = stamp.policy_id?;
    if class == "read" {
        if crate::check::is_secret_path(&event.path) {
            return Some(secret_path_deny(policy));
        }
        return Some(law_defer(policy));
    }
    if class == "write" && crate::check::is_secret_path(&event.path) {
        return Some(secret_path_deny(policy));
    }
    None
}

fn uncertain(modes: &Modes) -> HookOut {
    if modes.honors {
        HookOut {
            decision: "deny",
            reason: "jev uncertain".to_string(),
            exit_code: 2,
            bridle: BridleHookMeta::empty(),
        }
    } else {
        HookOut {
            decision: "defer",
            reason: "shadow".to_string(),
            exit_code: 0,
            bridle: BridleHookMeta::empty(),
        }
    }
}

fn hook_working_dir() -> PathBuf {
    std::env::var("BEZEL_CWD")
        .ok()
        .map(PathBuf::from)
        .and_then(|p| if p.as_os_str().is_empty() { None } else { Some(p) })
        .unwrap_or_else(|| std::env::current_dir().unwrap_or_else(|_| PathBuf::from(".")))
}

pub fn resolve_runtime_lock(bezel_lock_env: Option<&str>, cwd: &Path) -> Result<BridleLock, LockError> {
    if let Some(path) = bezel_lock_env.map(str::trim).filter(|p| !p.is_empty()) {
        return load_lock_file(Path::new(path));
    }
    let repo_lock = cwd.join(".bezel/lock.json");
    if repo_lock.is_file() {
        let overlay = load_lock_file(&repo_lock)?;
        return merge_repo_lock(&default_daily_lock(), &overlay);
    }
    Ok(default_daily_lock())
}

fn lock_error_ground(err: &LockError) -> String {
    match err {
        LockError::Json(_) => "law:lock_error:json".to_string(),
        LockError::Io(_) => "law:lock_error:io".to_string(),
        LockError::Invalid(msg) => format!("law:lock_error:invalid:{msg}"),
        LockError::NonMonotone(msg) => format!("law:lock_error:non_monotone:{msg}"),
    }
}

fn bridle_meta_lock_error(err: &LockError) -> BridleHookMeta {
    BridleHookMeta {
        lock_hash: "invalid".to_string(),
        bridle_verdict: "hold".to_string(),
        effect_kind: "LockError".to_string(),
        grounds: vec![lock_error_ground(err)],
        steer: None,
    }
}

fn bridle_verdict_label(v: BridleVerdict) -> &'static str {
    match v {
        BridleVerdict::Go => "go",
        BridleVerdict::Check => "check",
        BridleVerdict::Hold => "hold",
    }
}

fn effect_kind_label(effect: EffectKind) -> &'static str {
    match effect {
        EffectKind::ReadSafe => "ReadSafe",
        EffectKind::WriteInScope => "WriteInScope",
        EffectKind::LocalCmdUnclear => "LocalCmdUnclear",
        EffectKind::WriteOutOfScope => "WriteOutOfScope",
        EffectKind::ExternalIrreversible => "ExternalIrreversible",
        EffectKind::Secret => "Secret",
    }
}

fn bridle_meta_from_verdict(lv: &LockVerdict) -> BridleHookMeta {
    BridleHookMeta {
        lock_hash: lv.lock_hash.clone(),
        bridle_verdict: bridle_verdict_label(lv.verdict).to_string(),
        effect_kind: effect_kind_label(lv.effect_kind).to_string(),
        grounds: lv.grounds.clone(),
        steer: if lv.steer.is_some() {
            Some("Use Geode for secret access".to_string())
        } else {
            None
        },
    }
}

fn tool_class_for_event(tool_name: &str) -> &'static str {
    pretool_stamp(tool_name)
        .and_then(|row| row.class_id)
        .unwrap_or("shell")
}

pub fn evaluate_hook_with_lock(
    event: &HookEvent,
    lock: &BridleLock,
    cwd: &Path,
) -> BridleHookMeta {
    let in_git = probe_git_worktree(cwd);
    let class = tool_class_for_event(&event.tool_name);
    let lv = evaluate_tool_call(
        lock,
        class,
        &event.path,
        &event.command,
        in_git,
        true,
    );
    bridle_meta_from_verdict(&lv)
}

fn compute_bridle_meta(event: &HookEvent, modes: &Modes, cwd: &Path) -> BridleHookMeta {
    let bezel_lock = std::env::var("BEZEL_LOCK").ok();
    let lock_result = resolve_runtime_lock(bezel_lock.as_deref(), cwd);
    if modes.bypass {
        let hash = lock_result
            .as_ref()
            .ok()
            .map(|lock| lock.lock_hash.clone())
            .unwrap_or_else(|| "bypass".to_string());
        return BridleHookMeta {
            lock_hash: hash,
            bridle_verdict: "check".to_string(),
            effect_kind: "LocalCmdUnclear".to_string(),
            grounds: vec!["law:bypass".to_string()],
            steer: None,
        };
    }
    match lock_result {
        Err(err) => bridle_meta_lock_error(&err),
        Ok(lock) => evaluate_hook_with_lock(event, &lock, cwd),
    }
}

fn bridle_hold_blocks(out: &BridleHookMeta) -> bool {
    out.bridle_verdict == "hold"
        && (out.effect_kind == "Secret"
            || out.effect_kind == "LockError"
            || out.grounds.iter().any(|g| g.starts_with("law:forbidden:")))
}

fn apply_bridle_enforcement(out: &mut HookOut, modes: &Modes) {
    if out.bridle.lock_hash == "invalid" {
        if modes.honors || modes.law_honors {
            out.decision = "deny";
            out.exit_code = 2;
            if !out.reason.contains("lock_invalid") {
                out.reason = format!("jev choice=stop gate=hold detail=lock_invalid {}", out.reason);
            }
        } else {
            out.decision = "defer";
            out.exit_code = 0;
        }
        return;
    }
    if !bridle_hold_blocks(&out.bridle) {
        return;
    }
    if modes.honors || modes.law_honors {
        out.decision = "deny";
        out.exit_code = 2;
        if !out.reason.contains("detail=") {
            out.reason = format!(
                "jev choice=stop gate=hold detail=bridle_hold {}",
                out.reason
            );
        }
    }
}

fn append_shadow_log_line(line: &str) {
    let path = std::env::var("BEZEL_SHADOW_LOG")
        .or_else(|_| std::env::var("JEV_DECISION_LOG"))
        .ok()
        .filter(|p| !p.trim().is_empty());
    let Some(path) = path else {
        return;
    };
    if let Ok(mut file) = std::fs::OpenOptions::new()
        .create(true)
        .append(true)
        .open(path)
    {
        let _ = writeln!(file, "{line}");
    }
}

/// Same map as the Node hook. A decision other than defer or deny becomes uncertain.
pub fn decide_hook(event: &HookEvent, modes: &Modes, verdict: Option<&GateVerdict>) -> HookOut {
    let cwd = hook_working_dir();
    let mut out = decide_hook_core(event, modes, verdict);
    out.bridle = compute_bridle_meta(event, modes, &cwd);
    apply_bridle_enforcement(&mut out, modes);
    out
}

fn decide_hook_core(event: &HookEvent, modes: &Modes, verdict: Option<&GateVerdict>) -> HookOut {
    if modes.bypass {
        return HookOut {
            decision: "defer",
            reason: "bypass".to_string(),
            exit_code: 0,
            bridle: BridleHookMeta::empty(),
        };
    }
    if event.tool_name.is_empty() {
        return uncertain(modes);
    }
    let stamp = pretool_stamp(&event.tool_name);
    if !stamp.as_ref().is_some_and(|row| row.matched) {
        return HookOut {
            decision: "defer",
            reason: "unmatched".to_string(),
            exit_code: 0,
            bridle: BridleHookMeta::empty(),
        };
    }
    if let Some(stamp) = stamp.as_ref() {
        if let Some(law) = pretool_law_hook(event, stamp, modes) {
            return law;
        }
    }
    let Some(verdict) = verdict else {
        return uncertain(modes);
    };
    let mut verdict = verdict.clone();
    if verdict.policy_id.is_empty() {
        if let Some(row) = stamp.as_ref().and_then(|row| row.policy_id) {
            verdict.policy_id = row.to_string();
        }
    }
    let decision = pretool_hook_decision(&verdict);
    if decision.decision != "defer" && decision.decision != "deny" {
        return uncertain(modes);
    }
    decision
}

pub struct DecisionLog {
    pub path: std::path::PathBuf,
    pub lines: usize,
}

/// Harness config. One PreToolUse command. No key and no mode.
pub fn harness_config() -> String {
    format!(
        r#"{{"hooks":{{"PreToolUse":[{{"matcher":{},"hooks":[{{"type":"command","command":"grok-build-jev hook","timeout":30}}]}}]}}}}"#,
        json_escape(&crate::policy::PRETOOL_MATCHER),
    )
}

/// Offline smoke. Fields come from the shipped stamp, catalog, schema, and hook.
pub fn smoke_report() -> String {
    let bash = pretool_stamp("Bash").expect("bash stamp");
    let classes = ["Bash", "search_replace", "linear__list_issues"]
        .into_iter()
        .map(|name| {
            let stamp = pretool_stamp(name).expect(name);
            format!(
                r#"{{"toolName":"{name}","class":"{}","policyId":"{}"}}"#,
                stamp.class_id.unwrap_or(""),
                stamp.policy_id.unwrap_or(""),
            )
        })
        .collect::<Vec<_>>()
        .join(",");
    let catalog_blob = crate::catalog::tiny_catalog_json();
    let schema_blob = crate::catalog::schema_dump_json("linear__list_issues");
    let call = crate::calls::tool_call();
    let shadow = shell_hook("shadow", true, Some("deny"), 0.9, 0.05, 0.85, 0.1);
    let active = shell_hook("active", true, Some("deny"), 0.9, 0.05, 0.85, 0.1);
    let uncertain = shell_hook("active", true, Some("allow"), 0.4, 0.4, 0.35, 0.25);
    let absent = shell_hook("active", false, Some("deny"), 0.9, 0.05, 0.85, 0.1);
    let empty = write_empty_hook();
    let bypass = hook_of(
        "Bash",
        &[("JEV_BYPASS", "1")],
        Some(crate::policy::GateVerdict::simple("active", "stop", "hold", true)),
    );
    let not_bypass = hook_of(
        "Bash",
        &[("JEV_BYPASS", "yes"), ("JEV_MODE", "active")],
        Some(crate::policy::GateVerdict::simple("active", "stop", "hold", true)),
    );
    let uncertain_active = hook_of("Bash", &[("JEV_MODE", "active")], None);
    let uncertain_shadow = hook_of("Bash", &[("JEV_MODE", "shadow")], None);
    let read_stays = hook_of(
        "linear__list_issues",
        &[("JEV_MODE", "shadow")],
        Some(crate::policy::GateVerdict::simple("shadow", "continue", "auto", false)),
    );
    let loop_wins = hook_of(
        "linear__list_issues",
        &[("JEV_MODE", "active")],
        Some(crate::policy::GateVerdict::simple("active", "stop", "hold", true)),
    );
    let unmapped = hook_of(
        "use_tool",
        &[("JEV_MODE", "active")],
        Some(crate::policy::GateVerdict::simple("active", "continue", "auto", false)),
    );
    let irreversible = hook_of(
        "linear__save_issue",
        &[("JEV_MODE", "shadow")],
        Some(crate::policy::GateVerdict::simple("shadow", "continue", "auto", false)),
    );
    let schema_decision = if schema_blob.contains("\"decision\":\"defer\"") {
        "defer"
    } else {
        "deny"
    };
    format!(
        r#"{{"ok":true,"pretool":{{"toolName":"Bash","class":"{}","policyId":"{}","matched":{}}},"classes":[{classes}],"catalog":{{"kind":"tiny","entries":{},"bytes":{},"schemaInline":false}},"schemaDump":{{"tool":"linear__list_issues","decision":"{schema_decision}","typedCall":false,"autoAllow":{}}},"calls":{{"transport":"{}","op":"{}","initiated":{},"policyId":"{}","autoAllow":{}}},"permission":{{"shadow":{{"decision":"{}","honor":{},"blocked":{}}},"active":{{"decision":"{}","honor":{},"blocked":{}}},"uncertain":{{"decision":"{}"}},"emptyFindings":{{"reason":"{}","decision":"{}","approval":false}},"keyAbsent":{{"mode":"{}","honor":{},"blocked":{}}}}},"bypass":{{"decision":"{}","reason":"{}"}},"notBypass":{{"decision":"{}"}},"irreversible":{{"decision":"{}","code":null,"initiated":{},"autoPromote":false}},"uncertainActive":{{"decision":"{}"}},"uncertainShadow":{{"decision":"{}"}},"readStaysDefer":{{"decision":"{}"}},"loopStopWins":{{"decision":"{}"}},"unmapped":{{"decision":"{}","reason":"{}"}}}}"#,
        bash.class_id.unwrap_or(""),
        bash.policy_id.unwrap_or(""),
        jbool(bash.matched),
        catalog_blob.matches("\"class\":").count(),
        catalog_blob.len(),
        jbool(schema_blob.contains("\"autoAllow\":true")),
        call.transport,
        call.op,
        jbool(call.initiated),
        crate::policy::ROUTING_POLICY_ID,
        jbool(crate::policy::AUTO_ALLOW),
        shadow.0.decision,
        jbool(shadow.1.honor),
        jbool(shadow.1.blocked),
        active.0.decision,
        jbool(active.1.honor),
        jbool(active.1.blocked),
        uncertain.0.decision,
        empty.1,
        empty.0.decision,
        absent.1.mode,
        jbool(absent.1.honor),
        jbool(absent.1.blocked),
        bypass.decision,
        bypass.reason,
        not_bypass.decision,
        irreversible.decision,
        jbool(call.initiated),
        uncertain_active.decision,
        uncertain_shadow.decision,
        read_stays.decision,
        loop_wins.decision,
        unmapped.decision,
        unmapped.reason,
    )
}

fn shell_hook(
    mode: &'static str,
    has_key: bool,
    label: Option<&'static str>,
    confidence: f64,
    allow_p: f64,
    deny_p: f64,
    ask_p: f64,
) -> (HookOut, crate::permission::PermissionVerdict) {
    let permission = crate::permission::decide_permission(&crate::permission::PermissionInput {
        class_id: "shell",
        requested_mode: mode,
        has_key,
        content_present: true,
        label,
        confidence,
        allow_p,
        deny_p,
        ask_p,
        path: "",
        diff: "",
        concern: None,
        flags: None,
        tool_name: "Bash",
        effect: "",
        routing_outcome: None,
        typed: None,
    })
    .expect("shell permission");
    let mut parent = crate::policy::GateVerdict::simple("shadow", "continue", "auto", false);
    parent.permission = Some(surface_from(&permission));
    let hook = hook_of("Bash", &[], Some(parent));
    (hook, permission)
}

fn write_empty_hook() -> (HookOut, String) {
    let permission = crate::permission::decide_permission(&crate::permission::PermissionInput {
        class_id: "write",
        requested_mode: "active",
        has_key: true,
        content_present: false,
        label: None,
        confidence: 0.0,
        allow_p: 0.0,
        deny_p: 0.0,
        ask_p: 0.0,
        path: "src/app.js",
        diff: "",
        concern: None,
        flags: None,
        tool_name: "search_replace",
        effect: "",
        routing_outcome: None,
        typed: None,
    })
    .expect("write permission");
    let reason = json_field_string(&permission.json, "reason").unwrap_or_default();
    let mut parent = crate::policy::GateVerdict::simple("shadow", "continue", "auto", false);
    parent.permission = Some(surface_from(&permission));
    let hook = hook_of("search_replace", &[], Some(parent));
    (hook, reason)
}

fn surface_from(permission: &crate::permission::PermissionVerdict) -> crate::policy::SurfaceVerdict {
    crate::policy::SurfaceVerdict {
        honor: permission.honor,
        mode: permission.mode.to_string(),
        choice: permission.choice.to_string(),
        gate: permission.gate.to_string(),
        blocked: permission.blocked,
        policy_id: permission.policy_id.to_string(),
    }
}

fn hook_of(tool: &str, env: &[(&str, &str)], verdict: Option<crate::policy::GateVerdict>) -> HookOut {
    let event = HookEvent {
        tool_name: tool.to_string(),
        command: String::new(),
        path: String::new(),
    };
    decide_hook(&event, &modes_from_env(env), verdict.as_ref())
}

fn jbool(value: bool) -> &'static str {
    if value { "true" } else { "false" }
}

/// One decision line under `dir`. Never writes `~/.grok/logs/jev`.
pub fn smoke_decision_log(dir: &std::path::Path) -> std::io::Result<DecisionLog> {
    let verdict = crate::permission::decide_permission(&crate::permission::PermissionInput {
        class_id: "write",
        requested_mode: "active",
        has_key: true,
        content_present: false,
        label: None,
        confidence: 0.0,
        allow_p: 0.0,
        deny_p: 0.0,
        ask_p: 0.0,
        path: "src/app.js",
        diff: "",
        concern: None,
        flags: None,
        tool_name: "search_replace",
        effect: "",
        routing_outcome: None,
        typed: None,
    })
    .expect("write permission");
    let hold = json_hold(&verdict.json).unwrap_or_default();
    let reason = format!("jev choice=escalate gate=hold policy={} {hold}", verdict.policy_id);
    let body = format!(
        "{{\"decision\":\"deny\",\"reason\":{},\"policyId\":\"{}\"}}\n",
        json_escape(&reason),
        verdict.policy_id,
    );
    let path = dir.join("decision.jsonl");
    std::fs::write(&path, &body)?;
    let lines = body.lines().count();
    Ok(DecisionLog { path, lines })
}

fn json_field_string(text: &str, key: &str) -> Option<String> {
    let value = parse_json(text.trim()).ok()?;
    let JsonValue::Object(obj) = value else {
        return None;
    };
    object_get_string(&obj, key)
}

fn json_hold(text: &str) -> Option<String> {
    json_field_string(text, "hold")
}

/// Same entry `bezel-bridle hook` uses. Stdin JSON in, one JSON line out, exit 2 on deny.
/// No API key uses the same missing-key router verdict as `jev-router`: active Bash
/// escalates on the loop-stop policy instead of an empty `jev uncertain`.
pub fn hook_command(stdin: &str, env: &[(&str, &str)]) -> (i32, String) {
    let modes = modes_from_env(env);
    let event = parse_hook_event(stdin).unwrap_or(HookEvent {
        tool_name: String::new(),
        command: String::new(),
        path: String::new(),
    });
    let first = decide_hook(&event, &modes, None);
    let matched = !event.tool_name.is_empty()
        && pretool_stamp(&event.tool_name).as_ref().is_some_and(|row| row.matched);
    let has_key = modes.has_key;
    // Malformed stdin, an empty tool, bypass, and an unmatched tool never see the router.
    if !matched || modes.bypass || first.reason == "bypass" || first.reason == "unmatched" {
        return (first.exit_code, hook_stdout(&first));
    }
    if modes.law_honors
        && !has_key
        && (first.reason.contains("detail=secret_path")
            || first.reason.starts_with("jev choice=continue gate=auto policy="))
    {
        return (first.exit_code, hook_stdout(&first));
    }
    let verdict = if !has_key && modes.jev_mode == "active" {
        Some(missing_key_verdict())
    } else {
        None
    };
    let decision = annotate_missing_key(decide_hook(&event, &modes, verdict.as_ref()));
    (decision.exit_code, hook_stdout(&decision))
}

/// Hold suffix only on a router `jev choice=` line. Never rewrite `jev uncertain`.
fn annotate_missing_key(mut decision: HookOut) -> HookOut {
    if decision.reason.starts_with("jev choice=") && !decision.reason.contains("detail=") {
        decision.reason = format!(
            "{} detail=missing_key question=Is the judge available for this action?",
            decision.reason
        );
    }
    decision
}

fn missing_key_verdict() -> GateVerdict {
    GateVerdict {
        bypass: false,
        mode: "active".to_string(),
        choice: Some("escalate".to_string()),
        gate: Some("hold".to_string()),
        blocked: true,
        policy_id: String::new(),
        permission: None,
        calls: None,
    }
}

pub fn hook_on_text(text: &str, modes: &Modes, verdict: Option<&GateVerdict>) -> HookOut {
    let event = parse_hook_event(text).unwrap_or(HookEvent {
        tool_name: String::new(),
        command: String::new(),
        path: String::new(),
    });
    decide_hook(&event, modes, verdict)
}

fn hook_json_line(decision: &HookOut) -> String {
    let decision_word = if decision.decision == "deny" { "deny" } else { "defer" };
    let grounds: Vec<String> = decision
        .bridle
        .grounds
        .iter()
        .map(|g| json_escape(g))
        .collect();
    let steer = decision
        .bridle
        .steer
        .as_ref()
        .map(|s| json_escape(s))
        .unwrap_or_else(|| "null".to_string());
    format!(
        "{{\"decision\":\"{decision_word}\",\"reason\":{},\"lock_hash\":{},\"bridle_verdict\":{},\"effect_kind\":{},\"grounds\":[{}],\"steer\":{}}}",
        json_escape(&decision.reason),
        json_escape(&decision.bridle.lock_hash),
        json_escape(&decision.bridle.bridle_verdict),
        json_escape(&decision.bridle.effect_kind),
        grounds.join(","),
        steer,
    )
}

/// One JSON line. `decision` is `defer` or `deny`.
pub fn hook_stdout(decision: &HookOut) -> String {
    let line = hook_json_line(decision);
    append_shadow_log_line(&line);
    format!("{line}\n")
}

fn json_escape(text: &str) -> String {
    let mut out = String::from("\"");
    for ch in text.chars() {
        match ch {
            '"' => out.push_str("\\\""),
            '\\' => out.push_str("\\\\"),
            '\n' => out.push_str("\\n"),
            _ => out.push(ch),
        }
    }
    out.push('"');
    out
}
