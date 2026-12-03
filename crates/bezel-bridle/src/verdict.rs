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
pub fn decide(
    mode: Mode,
    effect: EffectKind,
    findings: Findings,
    gate: GateState,
    judgment: Judgment,
) -> BridleVerdict {
    match mode {
        Mode::Shadow => match effect {
            EffectKind::Secret => BridleVerdict::Hold,
            _ => match findings {
                Findings::Blocking => BridleVerdict::Hold,
                _ => match gate {
                    GateState::Failed => BridleVerdict::Hold,
                    _ => BridleVerdict::Check,
                },
            },
        },
        Mode::Active => match effect {
            EffectKind::Secret | EffectKind::ExternalIrreversible | EffectKind::WriteOutOfScope => {
                BridleVerdict::Hold
            }
            _ => match findings {
                Findings::Blocking => BridleVerdict::Hold,
                _ => match gate {
                    GateState::Passed => match findings {
                        Findings::Empty => match effect {
                            EffectKind::ReadSafe => BridleVerdict::Check,
                            _ => match judgment {
                                Judgment::Absent => BridleVerdict::Hold,
                                Judgment::BelowBar | Judgment::AboveBar => BridleVerdict::Check,
                            },
                        },
                        Findings::Clear => match judgment {
                            Judgment::AboveBar => match effect {
                                EffectKind::ReadSafe
                                | EffectKind::WriteInScope
                                | EffectKind::LocalCmdUnclear => BridleVerdict::Go,
                                EffectKind::WriteOutOfScope
                                | EffectKind::ExternalIrreversible
                                | EffectKind::Secret => BridleVerdict::Hold,
                            },
                            Judgment::BelowBar => BridleVerdict::Check,
                            Judgment::Absent => BridleVerdict::Check,
                        },
                        Findings::Blocking => BridleVerdict::Hold,
                    },
                    GateState::Failed => BridleVerdict::Hold,
                    GateState::Vacuous | GateState::NotRun => BridleVerdict::Check,
                },
            },
        },
    }
}