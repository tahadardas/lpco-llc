# LPCO WordPress API before/after benchmark

Date: 2026-12-06  
Baseline: `7866d85578a6d7ca02409ff38f274733706f092a`  
Hardened implementation: `0fa8e49` plus the benchmark harness in this change

## Method

- Disposable Docker environments, each running alone during its final sample:
  WordPress 6.7.2, WooCommerce 9.9.5, PHP 8.2, and MariaDB 10.11.
- Identical deterministic fixture: 240 products, 12 categories, and 8 brands.
- Three warm-up requests followed by 30 sequential measured requests per route.
- Measurements were made on the same Windows workstation through localhost.
- Query and database timings use `SAVEQUERIES` and a disposable MU plugin. They
  are test instrumentation and are not shipped with the LPCO plugin.
- Raw generated results are kept locally at `build/performance/baseline.json`
  and `build/performance/after.json`; `build/` is intentionally not committed.

This is a repeatable synthetic comparison, not a production load test. Network,
PHP-FPM, CDN, Redis, live HPOS volume, and concurrent-user behavior require a
staging environment that mirrors production.

## Results

| Route | Baseline P50 | Hardened P50 | Baseline P95 | Hardened P95 | P95 change | Payload before/after | Hardened avg queries | Hardened DB / app time |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `catalog-version` | 166.67 ms | 157.03 ms | 250.00 ms | 174.29 ms | -30.3% | 103 / 100 B | 2 | 1.31 / 4.24 ms |
| `brands-guest` | 111.32 ms | 128.79 ms | 179.66 ms | 158.64 ms | -11.7% | 7,614 / 7,611 B | 5 | 2.50 / 5.41 ms |
| `categories-guest` | 1,951.54 ms | 123.96 ms | 2,184.43 ms | 146.57 ms | -93.3% | 2,504 / 2,501 B | 7 | 4.43 / 8.19 ms |
| `products-guest` | invalid response | 113.51 ms | invalid response | 131.13 ms | not comparable | 106 B error / 23,453 B data | 4 | 2.04 / 4.87 ms |
| `home-by-category` | 168.05 ms | 163.03 ms | 263.72 ms | 190.97 ms | -27.6% | 85,125 / 85,122 B | 5 | 3.12 / 7.81 ms |

The brands median increased by 15.7% in this small sequential sample while its
P95 decreased by 11.7%. No conclusion about production throughput should be
drawn from one workstation run; the table records the observed values without
hiding that variance.

## Correctness findings discovered by the benchmark

- The baseline emitted a UTF-8 BOM before every sampled REST response. All
  150 baseline samples therefore reported `text/html` instead of
  `application/json`, and WordPress could not emit the benchmark headers.
- The baseline `products-guest` route pointed to a callback that did not exist.
  Its 30 measured responses contained `rest_invalid_handler` with logical
  status 500, but the prior BOM had already committed HTTP status 200. Its
  apparent latency is therefore excluded from the performance comparison.
- The request-aware bootstrap exposed another dependency: the V1 home route
  needed product-order key helpers that previously lived only in an admin
  include. The helpers now load in the shared API layer.
- The hardened run returned 150/150 valid JSON responses, with zero transport
  errors, zero logical API errors, and zero content-type failures.
- The hardened `products-guest` route now returns the requested real product
  data in an explicitly forced guest pricing context.

## Reproduction

1. Start a disposable environment with
   `tools/integration/run-wordpress-smoke.ps1 -SkipSmoke -EnableBenchmarkMetrics -HostPort <port> -KeepEnvironment`.
2. Copy and run `tools/performance/seed-wordpress-catalog.php` through WP-CLI.
3. Run `tools/performance/measure-api.ps1` against the same five routes with
   30 samples and three warm-ups.
4. Stop and remove the named disposable containers, volumes, and network.

The integration smoke test separately invokes both repaired V1 callbacks on a
fresh WordPress/WooCommerce installation so future route-registration-only
tests cannot miss this regression again.
