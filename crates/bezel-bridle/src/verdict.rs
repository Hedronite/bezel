//! Pure bridle verdict core tied to `spec/bridle_verdict.lean` (432 exhaustive cases).
//! Stdlib only; `decide` matches the Lean `BridleVerdict.decide` function.

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Mode {
    Shadow,
    Active,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum EffectKind {
    ReadSafe,
    WriteInScope,
    LocalCmdUnclear,
    WriteOutOfScope,
    ExternalIrreversible,
    Secret,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Findings {
    Empty,
    Clear,
    Blocking,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum GateState {
    Passed,
    Failed,
    Vacuous,
    NotRun,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum Judgment {
    Absent,
    BelowBar,
    AboveBar,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum BridleVerdict {
    Go,
    Check,
    Hold,
}

/// Optional guidance attachment (Q1); not part of the finite `decide` corpus.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Steer {
    pub hint: &'static str,
}

/// Verdict plus optional steer attachment carried alongside the core arm.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct BridleDecision {
    pub verdict: BridleVerdict,
    pub steer: Option<Steer>,
}

impl BridleDecision {
    #[must_use]
    pub const fn new(verdict: BridleVerdict) -> Self {
        Self { verdict, steer: None }
    }

    #[must_use]
    pub const fn with_steer(verdict: BridleVerdict, steer: Steer) -> Self {
        Self {
            verdict,
            steer: Some(steer),
        }
    }
}

#[must_use]
fn shadow_verdict(effect: EffectKind, findings: Findings, gate: GateState) -> BridleVerdict {
    if matches!(effect, EffectKind::Secret)
        || matches!(findings, Findings::Blocking)
        || matches!(gate, GateState::Failed)
    {
        BridleVerdict::Hold
    } else {
        BridleVerdict::Check
    }
}

#[must_use]
fn active_verdict(
    effect: EffectKind,
    findings: Findings,
    gate: GateState,
    judgment: Judgment,
) -> BridleVerdict {
    if matches!(effect, EffectKind::Secret)
        || matches!(findings, Findings::Blocking)
        || matches!(gate, GateState::Failed)
    {
        return BridleVerdict::Hold;
    }
    if matches!(
        effect,
        EffectKind::WriteOutOfScope | EffectKind::ExternalIrreversible
    ) {
        return BridleVerdict::Check;
    }
    if matches!(gate, GateState::Vacuous | GateState::NotRun) {
        return BridleVerdict::Check;
    }
    match effect {
        EffectKind::ReadSafe => {
            if matches!(judgment, Judgment::BelowBar) {
                BridleVerdict::Check
            } else {
                BridleVerdict::Go
            }
        }
        EffectKind::WriteInScope => {
            if matches!(findings, Findings::Clear) && !matches!(judgment, Judgment::BelowBar) {
                BridleVerdict::Go
            } else {
                BridleVerdict::Check
            }
        }
        EffectKind::LocalCmdUnclear => {
            if matches!((findings, judgment), (Findings::Clear, Judgment::AboveBar)) {
                BridleVerdict::Go
            } else {
                BridleVerdict::Check
            }
        }
        EffectKind::WriteOutOfScope | EffectKind::ExternalIrreversible | EffectKind::Secret => {
            BridleVerdict::Check
        }
    }
}

#[must_use]
pub fn decide(
    mode: Mode,
    effect: EffectKind,
    findings: Findings,
    gate: GateState,
    judgment: Judgment,
) -> BridleVerdict {
    match mode {
        Mode::Shadow => shadow_verdict(effect, findings, gate),
        Mode::Active => active_verdict(effect, findings, gate, judgment),
    }
}