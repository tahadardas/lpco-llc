# LPCO engineering hardening — verification report

Date: 2026-12-06  
Branch: `feature/lpco-engineering-performance-hardening`  
Remote push: not performed

## Verified locally

| Gate | Result | Evidence |
| --- | --- | --- |
| PHP syntax | Pass | 64 plugin PHP files checked with PHP 8.2 using `php.exe -n -l`; 0 failures |
| PHP regression suites | Pass | 10/10 CLI test files passed, including all 15 password-management scenarios |
| Flutter static analysis | Pass | `flutter analyze`: no issues |
| Flutter tests | Pass | 165/165 tests passed |
| WordPress ZIP structure | Pass | 67 entries; one `lpco-commerce` root; `lpco-commerce/dms-ecom.php` present |
| OpenAPI contract | Pass (source/isolated) | V1 compatibility and V2/OpenAPI CLI contract suite passed |
| Release signing inputs | Pass (configuration) | Original `key.properties`, required fields, upload keystore, Firebase file, and Gradle release signing configuration are present |
| Android APK assembly | Blocked by workstation | Required NDK 28.2 installation is incomplete and lacks `source.properties`; build stopped before APK/signature output |

## Performance and behavior comparison

The implementation replaces several unbounded or synchronous paths with bounded/incremental equivalents:

- Product list responses use lightweight DTOs and request full detail only on demand.
- Catalogue synchronization uses a cursor and applies upserts/deletes instead of clearing and downloading the full catalogue.
- Home state can warm categories, brands, layout, banners, and lightweight products through one V2 bootstrap request, with V1 fallback.
- Local cached content is rendered before revision/network work, and stale responses cannot overwrite newer screen state.
- Home image preloading is bounded to 12 first-card thumbnails and does not preload galleries.
- Administrative orders are filtered, sorted, and paginated by WooCommerce instead of loading up to 500 order objects into PHP.
- Push delivery is persisted and processed in 100-token background batches instead of serial FCM work in the request.
- REST instrumentation records duration, SQL-query count, payload bytes, status, and request/correlation IDs without logging credentials.

These are verified structural changes and regression-tested behaviors, not claimed production latency improvements. A trustworthy before/after P50/P95, SQL-count, payload, cache-hit, and error-rate comparison requires the same production-like data and load in a disposable WordPress/WooCommerce staging environment. The repeatable harness is `tools/performance/measure-api.ps1`.

## Compatibility preserved

- Existing DMS V1 REST routes remain registered.
- Nominal JWT lifetime is unchanged; validation and session invalidation were strengthened instead.
- Wholesale groups, currencies, piece/package units, manual ordering, brands/categories, product visibility, cart/orders/invoices, warehouses, Sham Cash, Firebase, offline synchronization, biometric/app lock, account deletion, and password reset have not been intentionally removed or replaced.
- V2 Flutter paths retain V1/local fallbacks for staged plugin rollout.
- Database migrations are versioned and additive; no destructive migration is included.

## Remaining external gates

1. Repair or reinstall Android NDK `28.2.13676358`, then rebuild and verify the APK signature certificate against the currently distributed application.
2. Run the GitHub-hosted WordPress 6.7.2, WooCommerce 9.9.5, and MariaDB integration job; it has not been run locally because WP-CLI/Composer are unavailable.
3. Measure real HPOS and legacy-order-storage parity and query plans on a disposable WooCommerce database.
4. Verify live Action Scheduler/WP-Cron notification retries and FCM invalid-token cleanup with test devices.
5. Run PHPStan and WordPress Coding Standards after approved tool/configuration installation; this checkout currently has no Composer project or corresponding binaries.
6. Apply Redis, OPcache, PHP-FPM, CDN, compression, and MySQL slow-query settings only through staged infrastructure changes described in `docs/operations/WORDPRESS_PERFORMANCE.md`.

## Local release artifacts

- WordPress: `build/release/LPCO-Commerce-7.1.0-Hardened.zip`
- WordPress ZIP SHA-256: `629DBD19DBEA038AA5DD72FD771364FFAD255FAF64AE13ABD414928C8E29C473`
- Android APK: not generated because the local NDK package is malformed; no false success is reported.
