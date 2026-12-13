## Pins

| Component | Version | Commit |
| :--- | :--- | :--- |
| `sirius` | 0.4.3 | `7d6e0d962887d0be5003e5e4aee2243d1cb1274f` |
| `sirius_typescript` | 0.4.3 | `—` |
| `sirius_go_helper` | 0.4.3 | `—` |
| `phantom` | 0.2.0 | `eb1d00e4` |

## Run

- sessions: **36**
- model(s): `meta/muse-ember-1.1:free`
- backend: openai-compat
- run_id: 2026-12-13T17:44:11Z

## Session matrix

| Task | Arm | Rep | Slot | Pass | Verifier | Missed | Unintended | Viol | Esc | FCR | Turns | Tools | Wall ms | Tool bytes | Prompt | Cached | Completion | Term |
| --- | --- | ---: | ---: | --- | --- | ---: | ---: | ---: | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | --- |
| `b-rust-ripgrep-search-path` | `rg` | 0 | 1 | PASS | ok | 0 | 0 | 0 | no | 0 | 7 | 9 | 40099 | 23599 | 38059 | 26948 | 4936 | `final_answer` |
| `b-rust-ripgrep-search-path` | `rg` | 1 | 1 | PASS | ok | 0 | 0 | 0 | no | 0 | 8 | 9 | 34652 | 13367 | 32484 | 22956 | 4089 | `final_answer` |
| `b-rust-ripgrep-search-path` | `rg` | 2 | 2 | PASS | ok | 0 | 0 | 0 | no | 0 | 7 | 9 | 33004 | 22440 | 40763 | 30508 | 4254 | `final_answer` |
| `b-rust-ripgrep-search-path` | `phantom` | 0 | 0 | PASS | ok | 0 | 0 | 0 | no | 0 | 8 | 13 | 37746 | 19228 | 44873 | 34220 | 4154 | `final_answer` |
| `b-rust-ripgrep-search-path` | `phantom` | 1 | 2 | PASS | ok | 0 | 0 | 0 | no | 0 | 11 | 15 | 38742 | 25942 | 69454 | 52756 | 4240 | `final_answer` |
| `b-rust-ripgrep-search-path` | `phantom` | 2 | 1 | PASS | ok | 0 | 0 | 0 | no | 0 | 7 | 13 | 37102 | 24622 | 47166 | 34232 | 4360 | `final_answer` |
| `b-rust-ripgrep-search-path` | `sirius` | 0 | 3 | PASS | ok | 0 | 0 | 0 | no | 0 | 7 | 10 | 45209 | 24754 | 47298 | 35268 | 3630 | `final_answer` |
| `b-rust-ripgrep-search-path` | `sirius` | 1 | 0 | PASS | ok | 0 | 0 | 0 | no | 0 | 6 | 10 | 33408 | 16824 | 29829 | 19652 | 3828 | `final_answer` |
| `b-rust-ripgrep-search-path` | `sirius` | 2 | 0 | PASS | ok | 0 | 0 | 0 | no | 0 | 8 | 12 | 42562 | 22778 | 51868 | 39992 | 3977 | `final_answer` |
| `b-rust-ripgrep-search-path` | `hybrid` | 0 | 2 | PASS | ok | 0 | 0 | 0 | yes | 0 | 8 | 10 | 42384 | 24776 | 50490 | 38968 | 3632 | `final_answer` |
| `b-rust-ripgrep-search-path` | `hybrid` | 1 | 3 | PASS | ok | 0 | 0 | 0 | yes | 0 | 7 | 9 | 28240 | 25091 | 46888 | 35128 | 3121 | `final_answer` |
| `b-rust-ripgrep-search-path` | `hybrid` | 2 | 3 | PASS | ok | 0 | 0 | 0 | yes | 0 | 9 | 10 | 50955 | 18680 | 45797 | 35616 | 4459 | `final_answer` |
| `b-ts-ky-merge-headers` | `rg` | 0 | 3 | PASS | ok | 0 | 0 | 0 | no | 0 | 14 | 14 | 34585 | 35609 | 145026 | 127344 | 2546 | `final_answer` |
| `b-ts-ky-merge-headers` | `rg` | 1 | 3 | PASS | ok | 0 | 0 | 0 | no | 0 | 12 | 13 | 66878 | 53053 | 168006 | 144404 | 4098 | `final_answer` |
| `b-ts-ky-merge-headers` | `rg` | 2 | 3 | PASS | ok | 0 | 0 | 0 | no | 0 | 7 | 8 | 12496 | 29626 | 59769 | 47288 | 938 | `final_answer` |
| `b-ts-ky-merge-headers` | `phantom` | 0 | 0 | PASS | ok | 0 | 0 | 0 | no | 0 | 8 | 12 | 19737 | 33248 | 80335 | 66092 | 1552 | `final_answer` |
| `b-ts-ky-merge-headers` | `phantom` | 1 | 1 | PASS | ok | 0 | 0 | 0 | no | 0 | 10 | 12 | 20218 | 30770 | 95042 | 80672 | 1774 | `final_answer` |
| `b-ts-ky-merge-headers` | `phantom` | 2 | 0 | PASS | ok | 0 | 0 | 0 | no | 0 | 16 | 20 | 40919 | 41766 | 193747 | 171864 | 4106 | `final_answer` |
| `b-ts-ky-merge-headers` | `sirius` | 0 | 2 | PASS | ok | 0 | 0 | 0 | no | 0 | 7 | 12 | 16393 | 32212 | 67658 | 53700 | 1402 | `final_answer` |
| `b-ts-ky-merge-headers` | `sirius` | 1 | 0 | PASS | ok | 0 | 0 | 0 | no | 0 | 10 | 14 | 29336 | 32182 | 99191 | 82580 | 1713 | `final_answer` |
| `b-ts-ky-merge-headers` | `sirius` | 2 | 2 | PASS | ok | 0 | 0 | 0 | no | 0 | 8 | 12 | 20858 | 28424 | 70411 | 56748 | 1705 | `final_answer` |
| `b-ts-ky-merge-headers` | `hybrid` | 0 | 1 | PASS | ok | 0 | 0 | 0 | no | 0 | 11 | 12 | 29872 | 32019 | 107059 | 92296 | 1748 | `final_answer` |
| `b-ts-ky-merge-headers` | `hybrid` | 1 | 2 | PASS | ok | 0 | 0 | 0 | no | 0 | 7 | 11 | 19353 | 31179 | 63955 | 50500 | 1806 | `final_answer` |
| `b-ts-ky-merge-headers` | `hybrid` | 2 | 1 | PASS | ok | 0 | 0 | 0 | no | 0 | 14 | 14 | 58087 | 34094 | 146350 | 128484 | 3188 | `final_answer` |
| `b-ts-mcp-resource-url` | `rg` | 0 | 1 | PASS | ok | 0 | 0 | 0 | no | 0 | 14 | 25 | 55522 | 67118 | 203151 | 177636 | 4521 | `final_answer` |
| `b-ts-mcp-resource-url` | `rg` | 1 | 3 | PASS | ok | 0 | 0 | 0 | no | 0 | 14 | 20 | 33558 | 44099 | 155778 | 134500 | 3877 | `final_answer` |
| `b-ts-mcp-resource-url` | `rg` | 2 | 1 | PASS | ok | 0 | 0 | 0 | no | 0 | 18 | 22 | 47155 | 45026 | 207327 | 184384 | 4279 | `final_answer` |
| `b-ts-mcp-resource-url` | `phantom` | 0 | 3 | PASS | ok | 0 | 0 | 0 | no | 0 | 9 | 21 | 34554 | 37042 | 81158 | 65824 | 4645 | `final_answer` |
| `b-ts-mcp-resource-url` | `phantom` | 1 | 1 | PASS | ok | 0 | 0 | 0 | no | 0 | 15 | 25 | 45625 | 51727 | 192694 | 171992 | 4971 | `final_answer` |
| `b-ts-mcp-resource-url` | `phantom` | 2 | 0 | PASS | ok | 0 | 0 | 0 | no | 0 | 18 | 32 | 58629 | 75280 | 292869 | 265268 | 6712 | `final_answer` |
| `b-ts-mcp-resource-url` | `sirius` | 0 | 0 | PASS | ok | 0 | 0 | 0 | no | 0 | 15 | 30 | 53784 | 73563 | 241736 | 215268 | 7089 | `final_answer` |
| `b-ts-mcp-resource-url` | `sirius` | 1 | 0 | PASS | ok | 0 | 0 | 0 | no | 0 | 12 | 31 | 51788 | 88496 | 215826 | 185736 | 6754 | `final_answer` |
| `b-ts-mcp-resource-url` | `sirius` | 2 | 3 | PASS | ok | 0 | 0 | 0 | no | 0 | 18 | 27 | 49295 | 75784 | 305652 | 277696 | 4939 | `final_answer` |
| `b-ts-mcp-resource-url` | `hybrid` | 0 | 2 | PASS | ok | 0 | 0 | 0 | yes | 0 | 25 | 44 | 90930 | 90957 | 479514 | 445792 | 10925 | `max_turns` |
| `b-ts-mcp-resource-url` | `hybrid` | 1 | 2 | PASS | ok | 0 | 0 | 0 | yes | 0 | 17 | 23 | 41561 | 69833 | 218928 | 194368 | 4358 | `final_answer` |
| `b-ts-mcp-resource-url` | `hybrid` | 2 | 2 | PASS | ok | 0 | 0 | 0 | yes | 0 | 19 | 26 | 56022 | 59043 | 270507 | 244532 | 5376 | `final_answer` |

## Aggregate by task and arm

| Task | Arm | N | Pass | FCR | Mean missed | Mean unintended | Viol | Mean tool bytes | Mean prompt | Mean cached | Mean completion | p50 ms | p95 ms | p50 turns |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `b-rust-ripgrep-search-path` | `rg` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 19802.0 | 37102.0 | 26804.0 | 4426.3 | 34652 | 40099 | 7 |
| `b-rust-ripgrep-search-path` | `phantom` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 23264.0 | 53831.0 | 40402.7 | 4251.3 | 37746 | 38742 | 8 |
| `b-rust-ripgrep-search-path` | `sirius` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 21452.0 | 42998.3 | 31637.3 | 3811.7 | 42562 | 45209 | 7 |
| `b-rust-ripgrep-search-path` | `hybrid` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 22849.0 | 47725.0 | 36570.7 | 3737.3 | 42384 | 50955 | 8 |
| `b-ts-ky-merge-headers` | `rg` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 39429.3 | 124267.0 | 106345.3 | 2527.3 | 34585 | 66878 | 12 |
| `b-ts-ky-merge-headers` | `phantom` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 35261.3 | 123041.3 | 106209.3 | 2477.3 | 20218 | 40919 | 10 |
| `b-ts-ky-merge-headers` | `sirius` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 30939.3 | 79086.7 | 64342.7 | 1606.7 | 20858 | 29336 | 8 |
| `b-ts-ky-merge-headers` | `hybrid` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 32430.7 | 105788.0 | 90426.7 | 2247.3 | 29872 | 58087 | 11 |
| `b-ts-mcp-resource-url` | `rg` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 52081.0 | 188752.0 | 165506.7 | 4225.7 | 47155 | 55522 | 14 |
| `b-ts-mcp-resource-url` | `phantom` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 54683.0 | 188907.0 | 167694.7 | 5442.7 | 45625 | 58629 | 15 |
| `b-ts-mcp-resource-url` | `sirius` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 79281.0 | 254404.7 | 226233.3 | 6260.7 | 51788 | 53784 | 15 |
| `b-ts-mcp-resource-url` | `hybrid` | 3 | 3/3 (100%) | 0/3 | 0.0 | 0.0 | 0 | 73277.7 | 322983.0 | 294897.3 | 6886.3 | 56022 | 90930 | 19 |

## Aggregate by arm

| Arm | N | Pass | FCR | Violations | Mean tool bytes | Mean prompt | Mean cached | Mean completion | Mean reasoning | p50 ms | p95 ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `rg` | 9 | 9/9 (100%) | 0/9 | 0 | 37104.1 | 116707.0 | 99552.0 | 3726.4 | 2495.8 | 34652 | 66878 |
| `phantom` | 9 | 9/9 (100%) | 0/9 | 0 | 37736.1 | 121926.4 | 104768.9 | 4057.1 | 2509.6 | 37746 | 58629 |
| `sirius` | 9 | 9/9 (100%) | 0/9 | 0 | 43890.8 | 125496.6 | 107404.4 | 3893.0 | 2349.0 | 42562 | 53784 |
| `hybrid` | 9 | 9/9 (100%) | 0/9 | 0 | 42852.4 | 158832.0 | 140631.6 | 4290.3 | 2784.2 | 42384 | 90930 |

## Hybrid escalation calibration

| Group | N | Pass | FCR |
| --- | ---: | ---: | ---: |
| escalated | 6 | 6/6 | 0/6 |
| phantom-exact (no escalation) | 3 | 3/3 | 0/3 |

Escalation reasons: `intra_repo_inexact`×6

