#!/usr/bin/env bash
# Run the lean_spec judge on both in-repo specs, then its attack rows and the
# sweep that disables each check. Needs `lean` (the pinned toolchain), perl and
# python3 on PATH.
set -euo pipefail
cd "$(dirname "$0")/.."
judge=.agents/skills/goal-pack/judge.sh

printf '== judge: bridle verdict\n'
bash "$judge" spec/bridle_verdict_frozen.lean spec/bridle_verdict.lean \
  spec/bridle_verdict.judge.json conformance/bridle_verdict.json

printf '== judge: payload fixture\n'
payload=tests/goal-pack/payload
bash "$judge" "$payload/demo_payload_frozen.lean" "$payload/demo_payload.lean" \
  "$payload/demo_payload.judge.json" conformance/demo_payload.json

printf '== every symbol the law allows parses under Lean\n'
"${LEAN:-lean}" tests/goal-pack/golden/symbols/small_frozen.lean

printf '== attack and control rows\n'
python3 -I tests/goal-pack/judge/rows.py

printf '== disabled-check sweep\n'
python3 -I tests/goal-pack/judge/rows.py --sweep

printf 'lean-judge-check: ok\n'
