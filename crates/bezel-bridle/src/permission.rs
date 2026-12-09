use crate::policy::{hook_decision, AUTO_ALLOW, CONCERN_PARK, WRITE_CODE_DENY_FLAGS};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct WriteVerdict {
    pub mapped: &'static str,
    pub gate: &'static str,
    pub reason: String,
    pub code_deny: bool,
    pub auto_allow: bool,
}

pub fn write_from_flags(flags: &[String], concern: Option<f64>) -> WriteVerdict {
    if let Some(flag) = WRITE_CODE_DENY_FLAGS
        .iter()
        .find(|flag| flags.iter().any(|got| got == *flag))
    {
        return WriteVerdict {
            mapped: "stop",
            gate: "hold",
            reason: (*flag).to_string(),
            code_deny: true,
            auto_allow: AUTO_ALLOW,
        };
    }
    if concern_under_park(concern) {
        return WriteVerdict {
            mapped: "continue",
            gate: "auto",
            reason: "below_park".to_string(),
            code_deny: false,
            auto_allow: AUTO_ALLOW,
        };
    }
    let reason = if flags.is_empty() {
        "empty_findings_not_approval"
    } else {
        "writer_parent"
    };
    WriteVerdict {
        mapped: "writer",
        gate: "hold",
        reason: reason.to_string(),
        code_deny: false,
        auto_allow: AUTO_ALLOW,
    }
}

pub fn active_hook(verdict: &WriteVerdict) -> &'static str {
    let decision = hook_decision(verdict.mapped, verdict.gate);
    if decision == "allow" {
        "deny"
    } else {
        decision
    }
}

fn concern_under_park(concern: Option<f64>) -> bool {
    matches!(concern, Some(value) if value.is_finite() && value < CONCERN_PARK)
}

/// One permission input. Mode comes from `requested_mode` and `has_key`.
/// This surface does not read another mode.
#[derive(Clone, Copy)]
pub struct PermissionInput<'a> {
    pub class_id: &'static str,
    pub requested_mode: &'static str,
    pub has_key: bool,
    pub content_present: bool,
    pub label: Option<&'static str>,
    pub confidence: f64,
    pub allow_p: f64,
    pub deny_p: f64,
    pub ask_p: f64,
    pub path: &'a str,
    pub diff: &'a str,
    pub concern: Option<f64>,
    /// `None` collects flags from `diff` and `path`. `Some` is the caller's list.
    pub flags: Option<&'a [&'a str]>,
    pub tool_name: &'a str,
    pub effect: &'a str,
    pub routing_outcome: Option<&'a str>,
    pub typed: Option<TypedPermission<'a>>,
}

/// The fields of a typed Facet call that permission reads. Not a second client.
#[derive(Clone, Copy)]
pub struct TypedPermission<'a> {
    pub honor: bool,
    pub policy_id: &'a str,
    pub transport: &'a str,
    pub mapped: &'a str,
    pub reason: &'a str,
    pub code_deny: bool,
    pub name: &'a str,
    pub effect: &'a str,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct PermissionVerdict {
    pub json: String,
    pub honor: bool,
    pub mode: &'static str,
    pub choice: &'static str,
    pub gate: &'static str,
    pub blocked: bool,
    pub hitl: bool,
    pub policy_id: &'static str,
    pub auto_allow: bool,
}

#[derive(Clone, Copy)]
pub struct PermissionParent {
    pub choice: &'static str,
    pub gate: &'static str,
    pub blocked: bool,
    pub exec: bool,
    pub hitl: Option<bool>,
    pub mode: &'static str,
}

struct Surface {
    id: &'static str,
    policy_id: &'static str,
    parent: &'static str,
    catalog: &'static str,
    new_catalog: bool,
}

/// `decidePermission` for shell, write, and mcp.
/// A class other than those three is `None` (`null`).
pub fn decide_permission(input: &PermissionInput<'_>) -> Option<PermissionVerdict> {
    let surface = surface(input.class_id)?;
    let mode = effective_mode(input.requested_mode, input.has_key);
    let flags = write_flag_list(input);
    let deny = deny_flag(surface.id, &flags);
    if !input.has_key {
        if let Some(flag) = deny {
            let law_active = input.requested_mode.eq_ignore_ascii_case("active");
            let honor_mode = if law_active { "active" } else { "shadow" };
            return Some(pack(
                surface,
                honor_mode,
                Some("stop"),
                Some("deny"),
                input.label,
                flag,
                true,
                !law_active,
            ));
        }
        return Some(pack(
            surface,
            "shadow",
            None,
            None,
            input.label,
            "missing_key",
            false,
            true,
        ));
    }
    if surface.id == "shell" {
        return Some(shell_from_label(surface, mode, input));
    }
    if surface.id == "write" {
        return Some(write_decision(surface, mode, input, &flags));
    }
    if surface.id == "mcp" {
        return Some(mcp_decision(surface, mode, input));
    }
    None
}

/// Shadow does not rewrite the parent. A continue does not clear a parent stop.
pub fn apply_permission_verdict(
    parent: PermissionParent,
    permission: &PermissionVerdict,
) -> String {
    let blocks = permission.honor
        && (permission.blocked || permission.choice == "stop" || permission.choice == "escalate");
    let choice = if blocks {
        permission.choice
    } else {
        parent.choice
    };
    let gate = if blocks { permission.gate } else { parent.gate };
    let blocked = if blocks { true } else { parent.blocked };
    let exec = if blocks { false } else { parent.exec };
    let hitl = if blocks {
        Some(permission.hitl)
    } else {
        parent.hitl
    };
    let hitl_json = match hitl {
        Some(value) => format!(",\"hitl\":{}", jbool(value)),
        None => String::new(),
    };
    format!(
        r#"{{"choice":"{choice}","gate":"{gate}","blocked":{blocked},"exec":{exec}{hitl_json},"mode":"{mode}","permission":{permission}}}"#,
        blocked = jbool(blocked),
        exec = jbool(exec),
        mode = parent.mode,
        permission = permission.json,
    )
}

fn effective_mode(requested: &str, has_key: bool) -> &'static str {
    if !has_key {
        return "shadow";
    }
    resolve_permission_mode(requested)
}

pub fn resolve_permission_mode(value: &str) -> &'static str {
    if value.eq_ignore_ascii_case("active") {
        "active"
    } else {
        "shadow"
    }
}

pub fn map_permission_label(label: &str, parent: &str) -> Option<&'static str> {
    match label {
        "allow" => Some("continue"),
        "deny" => Some("stop"),
        "ask" if parent == "writer" => Some("writer"),
        "ask" => Some("escalate"),
        _ => None,
    }
}

pub fn permission_surface(class_id: &str) -> Option<(&'static str, &'static str, bool)> {
    match class_id {
        "shell" => Some(("loop-stop", "permission", true)),
        "write" => Some(("writer", "writer", false)),
        "mcp" => Some(("route-workflow", "route-workflow", false)),
        _ => None,
    }
}

fn surface(class_id: &str) -> Option<Surface> {
    match class_id {
        "shell" => Some(Surface {
            id: "shell",
            policy_id: crate::policy::LOOP_STOP_POLICY_ID,
            parent: "loop-stop",
            catalog: "permission",
            new_catalog: true,
        }),
        "write" => Some(Surface {
            id: "write",
            policy_id: crate::policy::CHECK_POLICY_ID,
            parent: "writer",
            catalog: "writer",
            new_catalog: false,
        }),
        "mcp" => Some(Surface {
            id: "mcp",
            policy_id: crate::policy::ROUTING_POLICY_ID,
            parent: "route-workflow",
            catalog: "route-workflow",
            new_catalog: false,
        }),
        _ => None,
    }
}

fn write_flag_list(input: &PermissionInput<'_>) -> Vec<String> {
    if input.class_id != "write" {
        return Vec::new();
    }
    if let Some(flags) = input.flags {
        return flags.iter().map(|flag| (*flag).to_string()).collect();
    }
    crate::check::write_flags(input.diff, input.path)
}

fn deny_flag(class_id: &str, flags: &[String]) -> Option<&'static str> {
    if class_id != "write" {
        return None;
    }
    crate::policy::WRITE_CODE_DENY_FLAGS
        .iter()
        .copied()
        .find(|flag| flags.iter().any(|got| got == flag))
}

fn write_decision(
    surface: Surface,
    mode: &'static str,
    input: &PermissionInput<'_>,
    flags: &[String],
) -> PermissionVerdict {
    if let Some(flag) = deny_flag(surface.id, flags) {
        return pack(
            surface,
            mode,
            Some("stop"),
            Some("deny"),
            input.label,
            flag,
            true,
            false,
        );
    }
    if concern_under_park(input.concern) {
        return pack(
            surface,
            mode,
            Some("continue"),
            Some("allow"),
            input.label,
            "below_park",
            false,
            false,
        );
    }
    let reason = if flags.is_empty() {
        "empty_findings_not_approval"
    } else {
        "writer_parent"
    };
    pack(
        surface,
        mode,
        Some("writer"),
        Some("ask"),
        input.label,
        reason,
        false,
        false,
    )
}

fn hold_question(reason: &str, choice: &str) -> &'static str {
    match reason {
        "secret_path" => "Is this secret path intentional?",
        "skip_marker_added" => "Should this test stay skipped?",
        "assertions_removed" => "Should these assertions be removed?",
        "test_file_deleted" => "Should this test file be deleted?",
        "empty_findings_not_approval" => "Is this write in scope to continue?",
        "no_content" => "What command should run?",
        "missing_key" => "Is the judge available for this action?",
        _ if choice == "stop" => "Should this action stop?",
        _ => "Should a human review this before it continues?",
    }
}

fn mcp_decision(
    surface: Surface,
    mode: &'static str,
    input: &PermissionInput<'_>,
) -> PermissionVerdict {
    if let Some(typed) = input.typed {
        if typed.honor && typed.policy_id == surface.policy_id && typed.transport == "facet" {
            let mapped = match typed.mapped {
                "continue" => "continue",
                "stop" => "stop",
                _ => "escalate",
            };
            let label = match mapped {
                "continue" => Some("allow"),
                "stop" => Some("deny"),
                _ => Some("ask"),
            };
            let reason = if typed.reason.is_empty() {
                "typed_call"
            } else {
                typed.reason
            };
            return pack(
                surface,
                mode,
                Some(mapped),
                label,
                input.label,
                reason,
                typed.code_deny,
                false,
            );
        }
    }
    let kind = mcp_kind(mcp_name(input), mcp_effect(input));
    if kind == "mutate" {
        return pack(
            surface,
            mode,
            Some("escalate"),
            Some("ask"),
            input.label,
            "mutating_mcp",
            false,
            false,
        );
    }
    if kind == "read" {
        return shell_from_label(surface, mode, &read_shell(input));
    }
    let outcome = input.routing_outcome.unwrap_or("");
    let reason = if !outcome.is_empty() && outcome != "cannot_tell" {
        "workflow_is_not_permission"
    } else {
        "cannot_tell"
    };
    pack(
        surface,
        mode,
        Some("escalate"),
        Some("ask"),
        input.label,
        reason,
        false,
        false,
    )
}

fn read_shell<'a>(input: &'a PermissionInput<'a>) -> PermissionInput<'a> {
    let mut read = *input;
    read.content_present = true;
    read
}

fn mcp_name<'a>(input: &'a PermissionInput<'a>) -> &'a str {
    if !input.tool_name.is_empty() {
        return input.tool_name;
    }
    input.typed.map(|typed| typed.name).unwrap_or("")
}

fn mcp_effect<'a>(input: &'a PermissionInput<'a>) -> &'a str {
    if !input.effect.is_empty() {
        return input.effect;
    }
    input.typed.map(|typed| typed.effect).unwrap_or("")
}

fn mcp_kind(name: &str, effect: &str) -> &'static str {
    let effect = effect.trim();
    if effect.eq_ignore_ascii_case("read") {
        return "read";
    }
    if !effect.is_empty() {
        return "mutate";
    }
    if mcp_word(
        name,
        &["search", "list", "get", "read", "fetch", "find", "cycles"],
    ) {
        return "read";
    }
    if mcp_word(
        name,
        &[
            "save", "create", "update", "delete", "replace", "insert", "batch", "rename",
            "rollback", "write", "set", "remove", "send", "add", "put", "post",
        ],
    ) {
        return "mutate";
    }
    "unknown"
}

fn mcp_word(name: &str, words: &[&str]) -> bool {
    let bytes = name.as_bytes();
    for word in words {
        let needle = word.as_bytes();
        if needle.is_empty() || needle.len() > bytes.len() {
            continue;
        }
        let mut index = 0;
        while index + needle.len() <= bytes.len() {
            if bytes[index..index + needle.len()].eq_ignore_ascii_case(needle) {
                let before = index == 0 || (index >= 2 && &bytes[index - 2..index] == b"__");
                let after = index + needle.len();
                let after_ok = after == bytes.len() || bytes[after] == b'_';
                if before && after_ok {
                    return true;
                }
            }
            index += 1;
        }
    }
    false
}

fn shell_from_label(
    surface: Surface,
    mode: &'static str,
    input: &PermissionInput<'_>,
) -> PermissionVerdict {
    if !input.content_present {
        return pack(
            surface,
            mode,
            Some("escalate"),
            Some("ask"),
            input.label,
            "no_content",
            false,
            false,
        );
    }
    let parent = match input.label {
        Some("allow") => "continue",
        Some("deny") => "stop",
        Some("ask") => "escalate",
        _ => {
            return uncertain(surface, mode, input.label, "cannot_tell");
        }
    };
    let decision = crate::loop_stop::apply_loop_stop_thresholds(
        parent,
        input.confidence,
        &[
            ("continue", input.allow_p),
            ("stop", input.deny_p),
            ("escalate", input.ask_p),
        ],
    );
    if matches!(decision.outcome, "continue" | "stop" | "escalate") {
        let label = match decision.outcome {
            "continue" => Some("allow"),
            "stop" => Some("deny"),
            _ => Some("ask"),
        };
        return pack(
            surface,
            mode,
            Some(decision.outcome),
            label,
            input.label,
            decision.reason,
            false,
            false,
        );
    }
    let reason = if decision.reason == "cannot_tell" {
        "cannot_tell"
    } else {
        "model_uncertain"
    };
    uncertain(surface, mode, input.label, reason)
}

fn uncertain(
    surface: Surface,
    mode: &'static str,
    model_label: Option<&'static str>,
    reason: &'static str,
) -> PermissionVerdict {
    let active = mode == "active";
    pack(
        surface,
        mode,
        if active { Some("escalate") } else { None },
        if active { Some("ask") } else { None },
        model_label,
        reason,
        false,
        false,
    )
}

fn pack(
    surface: Surface,
    mode: &'static str,
    mut mapped: Option<&'static str>,
    mut label: Option<&'static str>,
    model_label: Option<&'static str>,
    reason: &str,
    code_deny: bool,
    missing_key: bool,
) -> PermissionVerdict {
    let honor = mode == "active";
    let (choice, gate, blocked, exec, hitl) = if !honor {
        ("unclassified", "auto", false, true, false)
    } else if mapped == Some("continue") {
        ("continue", "auto", false, true, false)
    } else if mapped == Some("stop") {
        ("stop", "hold", true, false, false)
    } else {
        if mapped != Some("writer") {
            mapped = Some("escalate");
        }
        label = label.or(Some("ask"));
        ("escalate", "hold", true, false, true)
    };
    let json = format!(
        r#"{{"surface":"{id}","policyId":"{policy}","parent":"{parent}","catalog":"{catalog}","newCatalog":{new_catalog},"mode":"{mode}","honor":{honor},"shadow":{shadow},"blocked":{blocked},"exec":{exec},"hitl":{hitl},"choice":"{choice}","gate":"{gate}","label":{label},"modelLabel":{model_label},"mapped":{mapped},"reason":"{reason}","codeDeny":{code_deny},"skipped":false,"missingKey":{missing_key},"autoAllow":false{hold}}}"#,
        id = surface.id,
        policy = surface.policy_id,
        parent = surface.parent,
        catalog = surface.catalog,
        new_catalog = jbool(surface.new_catalog),
        honor = jbool(honor),
        shadow = jbool(!honor),
        blocked = jbool(blocked),
        exec = jbool(exec),
        hitl = jbool(hitl),
        label = json_opt(label),
        model_label = json_opt(model_label),
        mapped = json_opt(mapped),
        code_deny = jbool(code_deny),
        missing_key = jbool(missing_key),
        hold = hold_suffix(gate, choice, reason),
    );
    PermissionVerdict {
        json,
        honor,
        mode,
        choice,
        gate,
        blocked,
        hitl,
        policy_id: surface.policy_id,
        auto_allow: false,
    }
}

fn hold_suffix(gate: &str, choice: &str, reason: &str) -> String {
    if gate != "hold" && choice != "stop" && choice != "escalate" {
        return String::new();
    }
    let question = hold_question(reason, choice);
    format!(
        r#","detail":"{reason}","question":"{question}","hold":"detail={reason} question={question}""#
    )
}

fn json_opt(value: Option<&str>) -> String {
    match value {
        Some(text) => format!("\"{text}\""),
        None => "null".to_string(),
    }
}

fn jbool(value: bool) -> &'static str {
    if value {
        "true"
    } else {
        "false"
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// One MCP call named `tool`, with no effect string, so the name decides.
    fn named(tool: &str) -> PermissionInput<'_> {
        PermissionInput {
            class_id: "mcp",
            requested_mode: "active",
            has_key: true,
            content_present: false,
            label: Some("allow"),
            confidence: 0.9,
            allow_p: 0.8,
            deny_p: 0.1,
            ask_p: 0.1,
            path: "",
            diff: "",
            concern: None,
            flags: None,
            tool_name: tool,
            effect: "",
            routing_outcome: None,
            typed: None,
        }
    }

    #[test]
    fn a_read_tool_named_cycles_is_read() {
        assert_eq!(mcp_kind("mcp__phantom-fractal__cycles", ""), "read");
        let verdict = decide_permission(&named("mcp__phantom-fractal__cycles")).expect("a verdict");
        assert_eq!(verdict.choice, "continue", "{}", verdict.json);
        assert!(
            !verdict.json.contains("workflow_is_not_permission"),
            "{}",
            verdict.json
        );
        assert!(!verdict.json.contains("unknown"), "{}", verdict.json);
    }

    #[test]
    fn every_phantom_edit_tool_is_a_mutation() {
        for tool in [
            "mcp__phantom-fractal__replace_symbol",
            "mcp__phantom-fractal__insert_after",
            "mcp__phantom-fractal__delete_symbol",
            "mcp__phantom-fractal__batch_edit",
            "mcp__phantom-fractal__rename_symbol",
            "mcp__phantom-fractal__rollback_checkpoint",
        ] {
            assert_eq!(mcp_kind(tool, ""), "mutate", "{tool}");
            let verdict = decide_permission(&named(tool)).expect("a verdict");
            assert_eq!(verdict.choice, "escalate", "{tool}: {}", verdict.json);
            assert!(
                verdict.json.contains("\"reason\":\"mutating_mcp\""),
                "{tool}: {}",
                verdict.json
            );
        }
    }

    #[test]
    fn a_word_must_stand_alone_in_the_name() {
        // A word inside a longer segment is not that word.
        assert_eq!(mcp_kind("mcp__phantom-fractal__renamed", ""), "unknown");
        assert_eq!(mcp_kind("mcp__phantom-fractal__cycle", ""), "unknown");
        // A read name never becomes a mutation by containing one.
        assert_eq!(mcp_kind("mcp__phantom-fractal__list_batches", ""), "read");
    }
}
