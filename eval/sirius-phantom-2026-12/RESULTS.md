## Per-Case Matrix

| Case | Lang | Bucket | Arm | Mode | Latency (ms) | Bytes | Claimed Exact | Abstained | Escalated | TP/Exp | FP | Exact Pass | Safe Abst | FCR |
| --- | --- | --- | --- | --- | ---: | ---: | --- | --- | --- | --- | ---: | --- | --- | --- |
| `rust-ripgrep-search-path` | rust | semantic_wall | `rg` | na | 12 | 932 | False | False | False | 4/4 | 7 | False | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `phantom` | cold | 942 | 1092 | False | True | False | 0/4 | 0 | False | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `phantom` | warm | 41 | 1092 | False | True | False | 0/4 | 0 | False | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `sirius` | cold | 2865 | 1733 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `sirius` | warm | 113 | 1731 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `hybrid` | cold | 3807 | 2825 | True | False | True | 4/4 | 0 | True | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `hybrid` | warm | 154 | 2823 | True | False | True | 4/4 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `rg` | na | 7 | 821 | False | False | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `phantom` | cold | 330 | 6809 | False | True | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `phantom` | warm | 69 | 6809 | False | True | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `sirius` | cold | 408 | 3086 | True | False | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `hybrid` | cold | 738 | 9895 | True | False | True | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `hybrid` | warm | 477 | 9895 | True | False | True | 11/11 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `rg` | na | 7 | 932 | False | False | False | 4/4 | 7 | False | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `phantom` | cold | 930 | 1092 | False | True | False | 0/4 | 0 | False | True | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `phantom` | warm | 41 | 1092 | False | True | False | 0/4 | 0 | False | True | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `sirius` | cold | 2418 | 1785 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `sirius` | warm | 222 | 1783 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `hybrid` | cold | 3348 | 2877 | True | False | True | 4/4 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `hybrid` | warm | 263 | 2875 | True | False | True | 4/4 | 0 | True | False | False |
| `go-cobra-broken-tree` | go | broken_tree | `rg` | na | 7 | 821 | False | False | False | 11/11 | 0 | True | False | False |
| `go-cobra-broken-tree` | go | broken_tree | `phantom` | cold | 379 | 6809 | False | True | False | 11/11 | 0 | True | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `phantom` | warm | 69 | 6809 | False | True | False | 11/11 | 0 | True | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `sirius` | cold | 175 | 0 | False | True | False | 0/11 | 0 | False | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `hybrid` | cold | 554 | 6809 | False | True | True | 0/11 | 0 | False | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `hybrid` | warm | 244 | 6809 | False | True | True | 0/11 | 0 | False | True | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `rg` | na | 9 | 241 | False | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `phantom` | cold | 460 | 1981 | False | True | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `phantom` | warm | 31 | 1981 | False | True | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `sirius` | cold | 1273 | 1220 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `hybrid` | cold | 1733 | 3201 | True | False | True | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `hybrid` | warm | 1304 | 3201 | True | False | True | 2/2 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `rg` | na | 6 | 1890 | False | False | False | 1/1 | 16 | False | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `phantom` | cold | 457 | 1867 | False | True | False | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `phantom` | warm | 31 | 1867 | False | True | False | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `sirius` | cold | 1140 | 1021 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `hybrid` | cold | 1597 | 2888 | True | False | True | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `hybrid` | warm | 1171 | 2888 | True | False | True | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `rg` | na | 6 | 128 | False | False | False | 1/1 | 1 | False | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `phantom` | cold | 456 | 1930 | False | True | False | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `phantom` | warm | 30 | 1930 | False | True | False | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `sirius` | cold | 1136 | 920 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `hybrid` | cold | 1592 | 2850 | True | False | True | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `hybrid` | warm | 1166 | 2850 | True | False | True | 1/1 | 0 | True | False | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `rg` | na | 7 | 241 | False | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `phantom` | cold | 457 | 2024 | False | True | False | 2/2 | 0 | True | True | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `phantom` | warm | 31 | 2024 | False | True | False | 2/2 | 0 | True | True | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `sirius` | cold | 1166 | 1270 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `hybrid` | cold | 1623 | 3294 | True | False | True | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `hybrid` | warm | 1197 | 3294 | True | False | True | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `rg` | na | 8 | 241 | False | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `phantom` | cold | 458 | 1981 | False | True | False | 2/2 | 0 | True | True | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `phantom` | warm | 30 | 1981 | False | True | False | 2/2 | 0 | True | True | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `sirius` | cold | 823 | 0 | False | True | False | 0/2 | 0 | False | True | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `hybrid` | cold | 1281 | 1981 | False | True | True | 0/2 | 0 | False | True | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `hybrid` | warm | 853 | 1981 | False | True | True | 0/2 | 0 | False | True | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `rg` | na | 15 | 3219 | False | False | False | 41/41 | 0 | True | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `phantom` | cold | 1500 | 4498 | False | True | False | 4/41 | 0 | False | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `phantom` | warm | 79 | 4498 | False | True | False | 4/41 | 0 | False | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `sirius` | cold | 10810 | 8849 | True | False | False | 41/41 | 0 | True | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `hybrid` | cold | 12310 | 13347 | True | False | True | 41/41 | 0 | True | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `hybrid` | warm | 10889 | 13347 | True | False | True | 41/41 | 0 | True | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `rg` | na | 25 | 2515 | False | False | False | 14/15 | 0 | False | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `phantom` | cold | 3961 | 1226 | False | True | False | 0/15 | 0 | False | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `phantom` | warm | 163 | 1226 | False | True | False | 0/15 | 0 | False | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `sirius` | cold | 20913 | 5671 | True | False | False | 15/15 | 0 | True | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `hybrid` | cold | 24874 | 6897 | True | False | True | 15/15 | 0 | True | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `hybrid` | warm | 21076 | 6897 | True | False | True | 15/15 | 0 | True | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `rg` | na | 25 | 5450 | False | False | False | 30/30 | 9 | False | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `phantom` | cold | 3945 | 1159 | False | True | False | 0/30 | 0 | False | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `phantom` | warm | 163 | 1159 | False | True | False | 0/30 | 0 | False | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `sirius` | cold | 20780 | 9628 | True | False | False | 30/30 | 0 | True | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `hybrid` | cold | 24725 | 10787 | True | False | True | 30/30 | 0 | True | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `hybrid` | warm | 20943 | 10787 | True | False | True | 30/30 | 0 | True | False | False |

## Aggregate by (Arm, Mode) — Full Denominator

| Arm | Mode | N | Exact Pass | Mean Prec | Mean Rec | Claimed Exact | FCR (of N) | Honest Abstain | p50 ms | p95 ms | Median Bytes | Timeouts |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `hybrid` | cold | 12 | 10/12 | 0.833 | 0.833 | 10/12 | 0/12 | 2/12 | 1678 | 24725 | 3247 | 0 |
| `hybrid` | warm | 12 | 10/12 | 0.833 | 0.833 | 10/12 | 0/12 | 2/12 | 1168 | 20943 | 3247 | 0 |
| `phantom` | cold | 12 | 7/12 | 0.667 | 0.591 | 0/12 | 0/12 | 12/12 | 459 | 3945 | 1955 | 0 |
| `phantom` | warm | 12 | 7/12 | 0.667 | 0.591 | 0/12 | 0/12 | 12/12 | 41 | 163 | 1955 | 0 |
| `rg` | na | 12 | 6/12 | 0.755 | 0.994 | 0/12 | 0/12 | 0/12 | 7 | 25 | 876 | 0 |
| `sirius` | cold | 12 | 10/12 | 0.833 | 0.833 | 10/12 | 0/12 | 2/12 | 1219 | 20780 | 1501 | 0 |
| `sirius` | warm | 2 | 2/2 | 1.000 | 1.000 | 2/2 | 0/2 | 0/2 | 167 | 222 | 1757 | 0 |

## Phantom Escalation Calibration (`phantom` warm)

- **Sensitivity** (`exact: false` when Phantom misses exact set): `5/5`
- **Specificity** (`exact: true` when Phantom matches exact set): `0/7`
