## Per-Case Matrix

| Case | Lang | Bucket | Arm | Mode | Latency (ms) | Bytes | Claimed Exact | Abstained | Escalated | TP/Exp | FP | Exact Pass | Safe Abst | FCR |
| --- | --- | --- | --- | --- | ---: | ---: | --- | --- | --- | --- | ---: | --- | --- | --- |
| `rust-ripgrep-search-path` | rust | semantic_wall | `rg` | na | 14 | 932 | False | False | False | 4/4 | 7 | False | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `phantom` | cold | 1025 | 1092 | False | True | False | 0/4 | 0 | False | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `phantom` | warm | 46 | 1092 | False | True | False | 0/4 | 0 | False | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `sirius` | cold | 3805 | 1733 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `sirius` | warm | 125 | 1731 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `hybrid` | cold | 4830 | 2825 | True | False | True | 4/4 | 0 | True | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `hybrid` | warm | 171 | 2823 | True | False | True | 4/4 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `rg` | na | 7 | 821 | False | False | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `phantom` | cold | 343 | 6809 | False | True | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `phantom` | warm | 73 | 6809 | False | True | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `sirius` | cold | 565 | 3086 | True | False | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `hybrid` | cold | 908 | 9895 | True | False | True | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `hybrid` | warm | 638 | 9895 | True | False | True | 11/11 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `rg` | na | 8 | 932 | False | False | False | 4/4 | 7 | False | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `phantom` | cold | 977 | 1092 | False | True | False | 0/4 | 0 | False | True | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `phantom` | warm | 44 | 1092 | False | True | False | 0/4 | 0 | False | True | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `sirius` | cold | 2440 | 1785 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `sirius` | warm | 196 | 1783 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `hybrid` | cold | 3417 | 2877 | True | False | True | 4/4 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `hybrid` | warm | 240 | 2875 | True | False | True | 4/4 | 0 | True | False | False |
| `go-cobra-broken-tree` | go | broken_tree | `rg` | na | 5 | 821 | False | False | False | 11/11 | 0 | True | False | False |
| `go-cobra-broken-tree` | go | broken_tree | `phantom` | cold | 348 | 6809 | False | True | False | 11/11 | 0 | True | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `phantom` | warm | 73 | 6809 | False | True | False | 11/11 | 0 | True | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `sirius` | cold | 199 | 0 | False | True | False | 0/11 | 0 | False | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `hybrid` | cold | 547 | 6809 | False | True | True | 0/11 | 0 | False | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `hybrid` | warm | 272 | 6809 | False | True | True | 0/11 | 0 | False | True | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `rg` | na | 9 | 241 | False | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `phantom` | cold | 491 | 1981 | False | True | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `phantom` | warm | 31 | 1981 | False | True | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `sirius` | cold | 1319 | 1220 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `hybrid` | cold | 1810 | 3201 | True | False | True | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `hybrid` | warm | 1350 | 3201 | True | False | True | 2/2 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `rg` | na | 8 | 1890 | False | False | False | 1/1 | 16 | False | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `phantom` | cold | 474 | 1867 | False | True | False | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `phantom` | warm | 32 | 1867 | False | True | False | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `sirius` | cold | 1201 | 1021 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `hybrid` | cold | 1675 | 2888 | True | False | True | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `hybrid` | warm | 1233 | 2888 | True | False | True | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `rg` | na | 8 | 128 | False | False | False | 1/1 | 1 | False | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `phantom` | cold | 478 | 1930 | False | True | False | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `phantom` | warm | 31 | 1930 | False | True | False | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `sirius` | cold | 1190 | 920 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `hybrid` | cold | 1668 | 2850 | True | False | True | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `hybrid` | warm | 1221 | 2850 | True | False | True | 1/1 | 0 | True | False | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `rg` | na | 6 | 241 | False | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `phantom` | cold | 475 | 2024 | False | True | False | 2/2 | 0 | True | True | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `phantom` | warm | 31 | 2024 | False | True | False | 2/2 | 0 | True | True | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `sirius` | cold | 841 | 0 | False | True | False | 0/2 | 0 | False | True | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `hybrid` | cold | 1316 | 2024 | False | True | True | 0/2 | 0 | False | True | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `hybrid` | warm | 872 | 2024 | False | True | True | 0/2 | 0 | False | True | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `rg` | na | 15 | 3219 | False | False | False | 41/41 | 0 | True | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `phantom` | cold | 1576 | 4498 | False | True | False | 4/41 | 0 | False | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `phantom` | warm | 83 | 4498 | False | True | False | 4/41 | 0 | False | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `sirius` | cold | 11288 | 8850 | True | False | False | 41/41 | 0 | True | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `hybrid` | cold | 12864 | 13348 | True | False | True | 41/41 | 0 | True | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `hybrid` | warm | 11371 | 13348 | True | False | True | 41/41 | 0 | True | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `rg` | na | 25 | 2515 | False | False | False | 14/15 | 0 | False | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `phantom` | cold | 4069 | 1226 | False | True | False | 0/15 | 0 | False | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `phantom` | warm | 168 | 1226 | False | True | False | 0/15 | 0 | False | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `sirius` | cold | 22655 | 5671 | True | False | False | 15/15 | 0 | True | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `hybrid` | cold | 26724 | 6897 | True | False | True | 15/15 | 0 | True | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `hybrid` | warm | 22823 | 6897 | True | False | True | 15/15 | 0 | True | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `rg` | na | 19 | 5450 | False | False | False | 30/30 | 9 | False | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `phantom` | cold | 4167 | 1159 | False | True | False | 0/30 | 0 | False | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `phantom` | warm | 173 | 1159 | False | True | False | 0/30 | 0 | False | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `sirius` | cold | 24645 | 9628 | True | False | False | 30/30 | 0 | True | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `hybrid` | cold | 28812 | 10787 | True | False | True | 30/30 | 0 | True | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `hybrid` | warm | 24818 | 10787 | True | False | True | 30/30 | 0 | True | False | False |

## Aggregate by (Arm, Mode) — Full Denominator

| Arm | Mode | N | Exact Pass | Mean Prec | Mean Rec | Claimed Exact | FCR (of N) | Honest Abstain | p50 ms | p95 ms | Median Bytes | Timeouts |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `hybrid` | cold | 11 | 9/11 | 0.818 | 0.818 | 9/11 | 0/11 | 2/11 | 1810 | 28812 | 3201 | 0 |
| `hybrid` | warm | 11 | 9/11 | 0.818 | 0.818 | 9/11 | 0/11 | 2/11 | 1221 | 24818 | 3201 | 0 |
| `phantom` | cold | 11 | 6/11 | 0.636 | 0.554 | 0/11 | 0/11 | 11/11 | 491 | 4167 | 1930 | 0 |
| `phantom` | warm | 11 | 6/11 | 0.636 | 0.554 | 0/11 | 0/11 | 11/11 | 46 | 173 | 1930 | 0 |
| `rg` | na | 11 | 5/11 | 0.732 | 0.994 | 0/11 | 0/11 | 0/11 | 8 | 25 | 932 | 0 |
| `sirius` | cold | 11 | 9/11 | 0.818 | 0.818 | 9/11 | 0/11 | 2/11 | 1319 | 24645 | 1733 | 0 |
| `sirius` | warm | 2 | 2/2 | 1.000 | 1.000 | 2/2 | 0/2 | 0/2 | 160 | 196 | 1757 | 0 |

## Phantom Escalation Calibration (`phantom` warm)

- **Sensitivity** (`exact: false` when Phantom misses exact set): `5/5`
- **Specificity** (`exact: true` when Phantom matches exact set): `0/6`
