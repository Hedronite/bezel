## Per-Case Matrix

| Case | Lang | Bucket | Arm | Mode | Latency (ms) | Bytes | Claimed Exact | Abstained | Escalated | TP/Exp | FP | Exact Pass | Safe Abst | FCR |
| --- | --- | --- | --- | --- | ---: | ---: | --- | --- | --- | --- | ---: | --- | --- | --- |
| `rust-ripgrep-search-path` | rust | semantic_wall | `rg` | na | 19 | 932 | False | False | False | 4/4 | 7 | False | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `phantom` | cold | 1051 | 1117 | False | True | False | 0/4 | 0 | False | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `phantom` | warm | 57 | 1117 | False | True | False | 0/4 | 0 | False | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `sirius` | cold | 4148 | 1733 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `sirius` | warm | 112 | 1730 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `hybrid` | cold | 5199 | 2850 | True | False | True | 4/4 | 0 | True | False | False |
| `rust-ripgrep-search-path` | rust | semantic_wall | `hybrid` | warm | 169 | 2847 | True | False | True | 4/4 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `rg` | na | 8 | 821 | False | False | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `phantom` | cold | 361 | 6834 | False | True | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `phantom` | warm | 79 | 6834 | False | True | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `sirius` | cold | 355 | 3086 | True | False | False | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `hybrid` | cold | 716 | 9920 | True | False | True | 11/11 | 0 | True | False | False |
| `go-cobra-command-find` | go | clean_direct | `hybrid` | warm | 434 | 9920 | True | False | True | 11/11 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `rg` | na | 7 | 932 | False | False | False | 4/4 | 7 | False | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `phantom` | cold | 1024 | 1117 | False | True | False | 0/4 | 0 | False | True | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `phantom` | warm | 49 | 1117 | False | True | False | 0/4 | 0 | False | True | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `sirius` | cold | 3184 | 1785 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `sirius` | warm | 187 | 1783 | True | False | False | 4/4 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `hybrid` | cold | 4208 | 2902 | True | False | True | 4/4 | 0 | True | False | False |
| `rust-ripgrep-broken-tree` | rust | broken_tree | `hybrid` | warm | 236 | 2900 | True | False | True | 4/4 | 0 | True | False | False |
| `go-cobra-broken-tree` | go | broken_tree | `rg` | na | 11 | 821 | False | False | False | 11/11 | 0 | True | False | False |
| `go-cobra-broken-tree` | go | broken_tree | `phantom` | cold | 366 | 6834 | False | True | False | 11/11 | 0 | True | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `phantom` | warm | 79 | 6834 | False | True | False | 11/11 | 0 | True | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `sirius` | cold | 216 | 0 | False | True | False | 0/11 | 0 | False | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `hybrid` | cold | 582 | 6834 | False | True | True | 0/11 | 0 | False | True | False |
| `go-cobra-broken-tree` | go | broken_tree | `hybrid` | warm | 295 | 6834 | False | True | True | 0/11 | 0 | False | True | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `rg` | na | 9 | 241 | False | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `phantom` | cold | 589 | 1953 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `phantom` | warm | 38 | 1953 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `sirius` | cold | 875 | 1220 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `sirius` | warm | 364 | 1219 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `hybrid` | cold | 589 | 1953 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-merge-headers` | typescript | clean_direct | `hybrid` | warm | 38 | 1953 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `rg` | na | 8 | 1890 | False | False | False | 1/1 | 16 | False | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `phantom` | cold | 582 | 1839 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `phantom` | warm | 37 | 1839 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `sirius` | cold | 796 | 1021 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `sirius` | warm | 390 | 1019 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `hybrid` | cold | 582 | 1839 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-retry-timing` | typescript | clean_direct | `hybrid` | warm | 37 | 1839 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `rg` | na | 7 | 128 | False | False | False | 1/1 | 1 | False | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `phantom` | cold | 576 | 1903 | False | True | False | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `phantom` | warm | 37 | 1903 | False | True | False | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `sirius` | cold | 811 | 920 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `sirius` | warm | 362 | 918 | True | False | False | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `hybrid` | cold | 1387 | 2823 | True | False | True | 1/1 | 0 | True | False | False |
| `ts-ky-is-retry-marker` | typescript | semantic_wall | `hybrid` | warm | 399 | 2821 | True | False | True | 1/1 | 0 | True | False | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `rg` | na | 9 | 241 | False | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `phantom` | cold | 580 | 1997 | False | True | False | 2/2 | 0 | True | True | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `phantom` | warm | 37 | 1997 | False | True | False | 2/2 | 0 | True | True | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `sirius` | cold | 876 | 1270 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `sirius` | warm | 410 | 1269 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `hybrid` | cold | 1456 | 3267 | True | False | True | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tree` | typescript | broken_tree | `hybrid` | warm | 447 | 3266 | True | False | True | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `rg` | na | 7 | 241 | False | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `phantom` | cold | 578 | 1953 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `phantom` | warm | 36 | 1953 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `sirius` | cold | 627 | 0 | False | True | False | 0/2 | 0 | False | True | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `hybrid` | cold | 578 | 1953 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-ky-broken-tsconfig` | typescript | broken_tree | `hybrid` | warm | 36 | 1953 | True | False | False | 2/2 | 0 | True | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `rg` | na | 29 | 3219 | False | False | False | 41/41 | 0 | True | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `phantom` | cold | 1858 | 4523 | False | True | False | 4/41 | 0 | False | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `phantom` | warm | 87 | 4523 | False | True | False | 4/41 | 0 | False | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `sirius` | cold | 2419 | 8849 | True | False | False | 41/41 | 0 | True | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `sirius` | warm | 503 | 8848 | True | False | False | 41/41 | 0 | True | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `hybrid` | cold | 4277 | 13372 | True | False | True | 41/41 | 0 | True | False | False |
| `ts-hono-parse-accept` | typescript | semantic_wall | `hybrid` | warm | 590 | 13371 | True | False | True | 41/41 | 0 | True | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `rg` | na | 26 | 2515 | False | False | False | 14/15 | 0 | False | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `phantom` | cold | 4740 | 1251 | False | True | False | 0/15 | 0 | False | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `phantom` | warm | 168 | 1251 | False | True | False | 0/15 | 0 | False | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `sirius` | cold | 3392 | 5670 | True | False | False | 15/15 | 0 | True | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `sirius` | warm | 732 | 5669 | True | False | False | 15/15 | 0 | True | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `hybrid` | cold | 8132 | 6921 | True | False | True | 15/15 | 0 | True | False | False |
| `ts-mcp-resource-url` | typescript | semantic_wall | `hybrid` | warm | 900 | 6920 | True | False | True | 15/15 | 0 | True | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `rg` | na | 21 | 5450 | False | False | False | 30/30 | 9 | False | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `phantom` | cold | 4680 | 1226 | False | True | False | 0/30 | 0 | False | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `phantom` | warm | 168 | 1226 | False | True | False | 0/30 | 0 | False | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `sirius` | cold | 4062 | 9627 | True | False | False | 30/30 | 0 | True | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `sirius` | warm | 764 | 9626 | True | False | False | 30/30 | 0 | True | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `hybrid` | cold | 8742 | 10853 | True | False | True | 30/30 | 0 | True | False | False |
| `ts-mcp-subscription-meta-key` | typescript | semantic_wall | `hybrid` | warm | 932 | 10852 | True | False | True | 30/30 | 0 | True | False | False |

## Aggregate by (Arm, Mode) — Full Denominator

| Arm | Mode | N | Exact Pass | Mean Prec | Mean Rec | Claimed Exact | FCR (of N) | Honest Abstain | p50 ms | p95 ms | Median Bytes | Timeouts |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `hybrid` | cold | 12 | 11/12 | 0.917 | 0.917 | 11/12 | 0/12 | 1/12 | 1421 | 8132 | 3084 | 0 |
| `hybrid` | warm | 12 | 11/12 | 0.917 | 0.917 | 11/12 | 0/12 | 1/12 | 347 | 900 | 3083 | 0 |
| `phantom` | cold | 12 | 7/12 | 0.667 | 0.591 | 3/12 | 0/12 | 9/12 | 585 | 4680 | 1928 | 0 |
| `phantom` | warm | 12 | 7/12 | 0.667 | 0.591 | 3/12 | 0/12 | 9/12 | 53 | 168 | 1928 | 0 |
| `rg` | na | 12 | 6/12 | 0.755 | 0.994 | 0/12 | 0/12 | 0/12 | 9 | 26 | 876 | 0 |
| `sirius` | cold | 12 | 10/12 | 0.833 | 0.833 | 10/12 | 0/12 | 2/12 | 875 | 4062 | 1501 | 0 |
| `sirius` | warm | 9 | 9/9 | 1.000 | 1.000 | 9/9 | 0/9 | 0/9 | 390 | 764 | 1730 | 0 |

## Phantom Escalation Calibration (`phantom` warm)

- **Sensitivity** (`exact: false` when Phantom misses exact set): `5/5`
- **Specificity** (`exact: true` when Phantom matches exact set): `3/7`
