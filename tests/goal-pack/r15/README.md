# goal-pack R15 regression fixtures

Exercised from `scripts/check-skill-cli.sh` (R15 block after N1).

| File | Expect |
|---|---|
| `facts-crlf.json` | `FACTS_INVALID` (CR LF in `harness`) |
| `facts-wikilink.json` | `FACTS_INVALID` (`[[` in `harness`) |
| `facts-format.json` | `FACTS_INVALID` (format character in `harness`) |
| `facts-grapheme-wikilink.json` | `FACTS_INVALID` (grapheme-joined `[[` + U+0301 in `harness`) |

Clean demo renders stay byte-identical via the existing positive and `facts-live` cases in `check-skill-cli.sh`; lean goldens under `tests/goal-pack/golden/` are unchanged.