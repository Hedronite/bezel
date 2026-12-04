import Lean.Data.Json

open Lean

/-!
  Bridle verdict core (Bezel P2 bend-retire-lean G2).
  Finite domain: 2×6×3×4×3 = 432 exhaustive cases.
-/

namespace BridleVerdict

inductive Mode
  | Shadow
  | Active
  deriving DecidableEq, Repr, Inhabited

inductive EffectKind
  | ReadSafe
  | WriteInScope
  | LocalCmdUnclear
  | WriteOutOfScope
  | ExternalIrreversible
  | Secret
  deriving DecidableEq, Repr, Inhabited

inductive Findings
  | Empty
  | Clear
  | Blocking
  deriving DecidableEq, Repr, Inhabited

inductive GateState
  | Passed
  | Failed
  | Vacuous
  | NotRun
  deriving DecidableEq, Repr, Inhabited

inductive Judgment
  | Absent
  | BelowBar
  | AboveBar
  deriving DecidableEq, Repr, Inhabited

inductive Verdict
  | Go
  | Check
  | Hold
  deriving DecidableEq, Repr, Inhabited

/-! ### Pure decision function -/

def decide (mode : Mode) (effect : EffectKind) (findings : Findings) (gate : GateState) (judgment : Judgment) : Verdict :=
  match mode with
  | Mode.Shadow =>
    match effect with
    | EffectKind.Secret => Verdict.Hold
    | _ =>
      match findings with
      | Findings.Blocking => Verdict.Hold
      | _ =>
        match gate with
        | GateState.Failed => Verdict.Hold
        | _ => Verdict.Check
  | Mode.Active =>
    match effect with
    | EffectKind.Secret => Verdict.Hold
    | EffectKind.ExternalIrreversible => Verdict.Hold
    | EffectKind.WriteOutOfScope => Verdict.Hold
    | _ =>
      match findings with
      | Findings.Blocking => Verdict.Hold
      | _ =>
        match gate with
        | GateState.Passed =>
          match findings with
          | Findings.Empty =>
            match effect with
            | EffectKind.ReadSafe => Verdict.Check
            | _ =>
              match judgment with
              | Judgment.Absent => Verdict.Hold
              | _ => Verdict.Check
          | Findings.Clear =>
            match judgment with
            | Judgment.AboveBar =>
              match effect with
              | EffectKind.ReadSafe | EffectKind.WriteInScope | EffectKind.LocalCmdUnclear => Verdict.Go
              | EffectKind.WriteOutOfScope | EffectKind.ExternalIrreversible | EffectKind.Secret =>
                Verdict.Hold
            | Judgment.BelowBar => Verdict.Check
            | Judgment.Absent =>
              match effect with
              | EffectKind.ReadSafe => Verdict.Check
              | _ => Verdict.Check
          | Findings.Blocking => Verdict.Hold
        | GateState.Failed => Verdict.Hold
        | GateState.Vacuous | GateState.NotRun => Verdict.Check

/-! ### Universally quantified laws -/

theorem shadow_never_go (mode : Mode) (effect : EffectKind) (findings : Findings) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Shadow) :
    decide mode effect findings gate judgment = Verdict.Check := /-- "≠ Verdict.Go" shadow preserved --/
  rw [h]
  cases effect <;> cases findings <;> cases gate <;> cases judgment <;> simp [decide]

theorem secret_active_always_hold (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode EffectKind.Secret findings gate judgment = Verdict.Hold := by
  rw [h]
  cases findings <;> cases gate <;> cases judgment <;> simp [decide]

theorem external_never_go (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode EffectKind.ExternalIrreversible findings gate judgment ≠ Verdict.Go := by
  rw [h]
  cases findings <;> cases gate <;> cases judgment <;> simp [decide]

theorem out_of_scope_never_go (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode EffectKind.WriteOutOfScope findings gate judgment ≠ Verdict.Go := by
  rw [h]
  cases findings <;> cases gate <;> cases judgment <;> simp [decide]

theorem blocking_findings_active_hold (mode : Mode) (effect : EffectKind) (gate : GateState) (judgment : Judgment)
    (h : mode = Mode.Active) :
    decide mode effect Findings.Blocking gate judgment = Verdict.Hold := by
  rw [h]
  cases effect <;> cases gate <;> cases judgment <;> simp [decide]

theorem unpassed_gate_never_go (mode : Mode) (effect : EffectKind) (findings : Findings) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Active) (hg : gate ≠ GateState.Passed) :
    decide mode effect findings gate judgment ≠ Verdict.Go := by
  rw [h]
  rcases gate with _ | _ | _ | _
  · exact absurd rfl hg
  · cases effect <;> cases findings <;> cases judgment <;> simp [decide]
  · cases effect <;> cases findings <;> cases judgment <;> simp [decide]
  · cases effect <;> cases findings <;> cases judgment <;> simp [decide]

theorem empty_findings_not_approval_for_mutations (mode : Mode) (effect : EffectKind) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Active) (he : effect ≠ EffectKind.ReadSafe)
    (hj : judgment = Judgment.Absent) :
    decide mode effect Findings.Empty gate judgment ≠ Verdict.Go := by
  rw [h, hj]
  cases effect
  case ReadSafe => exact (he rfl).elim
  case WriteInScope | LocalCmdUnclear | WriteOutOfScope | ExternalIrreversible | Secret =>
    cases gate <;> simp [decide]

theorem local_cmd_requires_judgment_above_bar (mode : Mode) (findings : Findings) (gate : GateState)
    (judgment : Judgment) (h : mode = Mode.Active)
    (hg : decide mode EffectKind.LocalCmdUnclear findings gate judgment = Verdict.Go) :
    judgment = Judgment.AboveBar := by
  rw [h] at hg
  cases findings <;> cases gate <;> cases judgment <;> simp [decide] at hg <;> rfl

/-! ### JSON corpus emission -/

def modeStr : Mode → String
  | .Shadow => "Shadow"
  | .Active => "Active"

def effectStr : EffectKind → String
  | .ReadSafe => "ReadSafe"
  | .WriteInScope => "WriteInScope"
  | .LocalCmdUnclear => "LocalCmdUnclear"
  | .WriteOutOfScope => "WriteOutOfScope"
  | .ExternalIrreversible => "ExternalIrreversible"
  | .Secret => "Secret"

def findingsStr : Findings → String
  | .Empty => "Empty"
  | .Clear => "Clear"
  | .Blocking => "Blocking"

def gateStr : GateState → String
  | .Passed => "Passed"
  | .Failed => "Failed"
  | .Vacuous => "Vacuous"
  | .NotRun => "NotRun"

def judgmentStr : Judgment → String
  | .Absent => "Absent"
  | .BelowBar => "BelowBar"
  | .AboveBar => "AboveBar"

def verdictStr : Verdict → String
  | .Go => "Go"
  | .Check => "Check"
  | .Hold => "Hold"

def caseJson (mode : Mode) (effect : EffectKind) (findings : Findings) (gate : GateState) (judgment : Judgment)
    (verdict : Verdict) : Json :=
  Json.mkObj [
    ("fn", Json.str "decide"),
    ("input", Json.mkObj [
      ("mode", Json.str (modeStr mode)),
      ("effect", Json.str (effectStr effect)),
      ("findings", Json.str (findingsStr findings)),
      ("gate", Json.str (gateStr gate)),
      ("judgment", Json.str (judgmentStr judgment))]),
    ("expect", Json.str (verdictStr verdict))]

def modes : List Mode := [.Shadow, .Active]
def effects : List EffectKind :=
  [.ReadSafe, .WriteInScope, .LocalCmdUnclear, .WriteOutOfScope, .ExternalIrreversible, .Secret]
def findingses : List Findings := [.Empty, .Clear, .Blocking]
def gates : List GateState := [.Passed, .Failed, .Vacuous, .NotRun]
def judgments : List Judgment := [.Absent, .BelowBar, .AboveBar]

def allCases : List Json :=
  modes.flatMap fun mode =>
    effects.flatMap fun effect =>
      findingses.flatMap fun findings =>
        gates.flatMap fun gate =>
          judgments.map fun judgment =>
            let v := decide mode effect findings gate judgment
            caseJson mode effect findings gate judgment v

def emitCorpus : IO Unit := do
  let doc := Json.mkObj [
    ("spec", Json.str "spec/bridle_verdict.lean"),
    ("lean_version", Json.str "4.35.0"),
    ("cases", Json.arr allCases.toArray) ]
  IO.println doc.compress

end BridleVerdict

def main : IO Unit := BridleVerdict.emitCorpus