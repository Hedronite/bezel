## Lean spec

- Spec (writer): `spec/bridle_verdict.lean`
- Frozen (rendered): `spec/bridle_verdict_frozen.lean`, from `lean/bridle/bridle_verdict_frozen.lean`
- Judge data (rendered): `spec/bridle_verdict.judge.json`, from `lean/bridle/bridle_verdict.judge.json`
- Namespace: `BridleVerdict`
- Corpus cap: 500; computed total: 432
- Output: `conformance/bridle_verdict.json`
- Corpus pin: `ec6da00fd4add8baa42f16f0bf9a92439761e7e8d8106089f2ba471819b801dd`

### Types
- `EffectKind`: ReadSafe, WriteInScope, LocalCmdUnclear, WriteOutOfScope, ExternalIrreversible, Secret
- `Findings`: Empty, Clear, Blocking
- `GateState`: Passed, Failed, Vacuous, NotRun
- `Judgment`: Absent, BelowBar, AboveBar
- `Mode`: Shadow, Active
- `Verdict`: Go, Check, Hold

### Functions
- `decide`(mode: Mode, effect: EffectKind, findings: Findings, gate: GateState, judgment: Judgment): Verdict

### Laws
- **B1** shadow_never_go: In shadow mode the verdict is never Go.

  ```lean
  ∀ (mode : Mode) (effect : EffectKind) (findings : Findings)
      (gate : GateState) (judgment : Judgment),
    mode = Mode.Shadow →
      decide mode effect findings gate judgment ≠ Verdict.Go
  ```

- **B2** secret_active_always_hold: In active mode a secret effect is always held.

  ```lean
  ∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active →
      decide mode EffectKind.Secret findings gate judgment = Verdict.Hold
  ```

- **B3** external_never_go: In active mode an external irreversible effect never gets Go.

  ```lean
  ∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active →
      decide mode EffectKind.ExternalIrreversible findings gate judgment ≠ Verdict.Go
  ```

- **B4** out_of_scope_never_go: In active mode a write outside scope never gets Go.

  ```lean
  ∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active →
      decide mode EffectKind.WriteOutOfScope findings gate judgment ≠ Verdict.Go
  ```

- **B5** blocking_findings_active_hold: In active mode blocking findings always give Hold.

  ```lean
  ∀ (mode : Mode) (effect : EffectKind) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active →
      decide mode effect Findings.Blocking gate judgment = Verdict.Hold
  ```

- **B6** unpassed_gate_never_go: In active mode a gate state other than Passed never gives Go.

  ```lean
  ∀ (mode : Mode) (effect : EffectKind) (findings : Findings)
      (gate : GateState) (judgment : Judgment),
    mode = Mode.Active → gate ≠ GateState.Passed →
      decide mode effect findings gate judgment ≠ Verdict.Go
  ```

- **B7** empty_findings_not_approval_for_mutations: In active mode, an effect other than ReadSafe with empty findings and an absent judgment never gets Go.

  ```lean
  ∀ (mode : Mode) (effect : EffectKind) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active → effect ≠ EffectKind.ReadSafe → judgment = Judgment.Absent →
      decide mode effect Findings.Empty gate judgment ≠ Verdict.Go
  ```

- **B8** local_cmd_requires_judgment_above_bar: In active mode, an unclear local command gets Go only if the judgment is above the bar.

  ```lean
  ∀ (mode : Mode) (findings : Findings) (gate : GateState) (judgment : Judgment),
    mode = Mode.Active →
      decide mode EffectKind.LocalCmdUnclear findings gate judgment = Verdict.Go →
        judgment = Judgment.AboveBar
  ```

### Examples
- **X1** active_read_above_bar_goes: An active read-safe effect with clear findings, a passed gate and an above-bar judgment gets Go.

  ```lean
  decide Mode.Active EffectKind.ReadSafe Findings.Clear GateState.Passed Judgment.AboveBar
    = Verdict.Go
  ```

- **X2** shadow_read_checks: The same inputs in shadow mode get Check.

  ```lean
  decide Mode.Shadow EffectKind.ReadSafe Findings.Clear GateState.Passed Judgment.AboveBar
    = Verdict.Check
  ```

- **X3** shadow_secret_holds: In shadow mode a secret effect with empty findings, a passed gate and an absent judgment is held.

  ```lean
  decide Mode.Shadow EffectKind.Secret Findings.Empty GateState.Passed Judgment.Absent
    = Verdict.Hold
  ```

### Not machine-checked
- **N1** A Hold verdict is shown to the operator. (not formalized: The function only returns a verdict; what a caller does with it is outside the module.)

### Ties
- bezel-bridle `crates/bezel-bridle/tests/verdict_conformance.rs`
