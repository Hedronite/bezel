use bezel_bridle::{object_get_object, object_get_string, parse_json, JsonValue};
use bezel_bridle::{
    decide, BridleVerdict, EffectKind, Findings, GateState, Judgment, Mode,
};

const CORPUS: &str = include_str!("../../../conformance/bridle_verdict.json");
const EXPECTED: usize = 432;

fn corpus_cases(root: &JsonValue) -> &[JsonValue] {
    let JsonValue::Object(top) = root else {
        panic!("corpus root must be object");
    };
    let Some((_, JsonValue::Array(cases))) = top.iter().find(|(k, _)| k == "cases") else {
        panic!("corpus missing cases array");
    };
    cases
}

fn case_object(case: &JsonValue) -> &[(String, JsonValue)] {
    match case {
        JsonValue::Object(o) => o,
        _ => panic!("case must be object"),
    }
}

fn parse_mode(s: &str) -> Mode {
    match s {
        "Shadow" => Mode::Shadow,
        "Active" => Mode::Active,
        other => panic!("unknown mode: {other}"),
    }
}

fn parse_effect(s: &str) -> EffectKind {
    match s {
        "ReadSafe" => EffectKind::ReadSafe,
        "WriteInScope" => EffectKind::WriteInScope,
        "LocalCmdUnclear" => EffectKind::LocalCmdUnclear,
        "WriteOutOfScope" => EffectKind::WriteOutOfScope,
        "ExternalIrreversible" => EffectKind::ExternalIrreversible,
        "Secret" => EffectKind::Secret,
        other => panic!("unknown effect: {other}"),
    }
}

fn parse_findings(s: &str) -> Findings {
    match s {
        "Empty" => Findings::Empty,
        "Clear" => Findings::Clear,
        "Blocking" => Findings::Blocking,
        other => panic!("unknown findings: {other}"),
    }
}

fn parse_gate(s: &str) -> GateState {
    match s {
        "Passed" => GateState::Passed,
        "Failed" => GateState::Failed,
        "Vacuous" => GateState::Vacuous,
        "NotRun" => GateState::NotRun,
        other => panic!("unknown gate: {other}"),
    }
}

fn parse_judgment(s: &str) -> Judgment {
    match s {
        "Absent" => Judgment::Absent,
        "BelowBar" => Judgment::BelowBar,
        "AboveBar" => Judgment::AboveBar,
        other => panic!("unknown judgment: {other}"),
    }
}

fn parse_verdict(s: &str) -> BridleVerdict {
    match s {
        "Go" => BridleVerdict::Go,
        "Check" => BridleVerdict::Check,
        "Hold" => BridleVerdict::Hold,
        other => panic!("unknown verdict: {other}"),
    }
}

#[test]
fn bridle_verdict_corpus_matches_lean() {
    let root = parse_json(CORPUS).expect("corpus must parse");
    let cases = corpus_cases(&root);
    assert_eq!(
        cases.len(),
        EXPECTED,
        "corpus must contain exactly {EXPECTED} cases"
    );

    let mut matched = 0usize;
    let mut skipped = 0usize;

    for (idx, case) in cases.iter().enumerate() {
        let obj = case_object(case);
        let fn_name = object_get_string(obj, "fn").unwrap_or_default();
        if fn_name != "decide" {
            skipped += 1;
            continue;
        }
        let input = object_get_object(obj, &["input"]).expect("case missing input object");
        let mode = parse_mode(&object_get_string(input, "mode").expect("mode"));
        let effect = parse_effect(&object_get_string(input, "effect").expect("effect"));
        let findings = parse_findings(&object_get_string(input, "findings").expect("findings"));
        let gate = parse_gate(&object_get_string(input, "gate").expect("gate"));
        let judgment = parse_judgment(&object_get_string(input, "judgment").expect("judgment"));
        let expect = parse_verdict(&object_get_string(obj, "expect").expect("expect"));
        let got = decide(mode, effect, findings, gate, judgment);
        assert_eq!(got, expect, "case {idx} mismatch");
        matched += 1;
    }

    assert_eq!(skipped, 0, "corpus must not skip any decide rows");
    assert_eq!(matched, EXPECTED, "all corpus rows must match decide");
}