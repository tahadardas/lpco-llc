# LPCO engineering hardening — verification report

Date: 2026-12-06  
Branch: `feature/lpco-engineering-performance-hardening`  
Remote push: not performed

## Verified locally

| Gate | Result | Evidence |
| --- | --- | --- |
| PHP syntax | Pass | 70 plugin PHP files checked with PHP 8.2 using `php.exe -n -l`; 0 failures |
| PHP regression suites | Pass | 14/14 CLI test files passed, including all 15 password-management scenarios |
| PHPStan | Pass (critical modules) | Level 5, 11 hardening modules, no errors; full legacy scan has 168 recorded findings |
| WordPress/WooCommerce integration | Pass | Fresh WordPress 6.7.2 + WooCommerce 9.9.5 + MariaDB 10.11 activation, schema, V1 callback dispatch, and V2 smoke |
| Flutter static analysis | Pass | `flutter analyze`: no issues |
| Flutter tests | Pass | 165/165 tests passed |
| WordPress ZIP structure | Pass | 71 entries; one `lpco-commerce` root; `lpco-commerce/dms-ecom.php` present |
| OpenAPI contract | Pass (source/isolated) | V1 compatibility and V2/OpenAPI CLI contract suite passed |
| API benchmark | Pass (synthetic) | 240 products, 12 categories, 8 brands; 150/150 hardened responses valid JSON |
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

The disposable local benchmark is documented in
`docs/performance/BEFORE_AFTER.md`. With identical synthetic data and each
environment running alone, observed P95 changed as follows: catalogue version
-30.3%, brands -11.7%, categories -93.3%, and home-by-category -27.6%. The
legacy `products-guest` route is intentionally excluded from latency comparison
because the baseline returned `rest_invalid_handler` rather than product data;
the hardened route returned valid data. These are workstation observations,
not production latency or throughput claims.

The baseline also emitted a UTF-8 BOM, causing all 150 sampled baseline
responses to advertise `text/html`; the product callback failure was masked as
HTTP 200 after headers were committed. The hardened sample produced 150/150
valid `application/json` responses with zero logical API errors and exposed
average query/database/application metrics through disposable test-only
instrumentation.

## Compatibility preserved

- Existing DMS V1 REST routes remain registered.
- Nominal JWT lifetime is unchanged; validation and session invalidation were strengthened instead.
- Wholesale groups, currencies, piece/package units, manual ordering, brands/categories, product visibility, cart/orders/invoices, warehouses, Sham Cash, Firebase, offline synchronization, biometric/app lock, account deletion, and password reset have not been intentionally removed or replaced.
- V2 Flutter paths retain V1/local fallbacks for staged plugin rollout.
- Database migrations are versioned and additive; no destructive migration is included.

## Remaining external gates

1. Repair or reinstall Android NDK `28.2.13676358`, then rebuild and verify the APK signature certificate against the currently distributed application.
2. Let the hosted CI workflow independently repeat the already-passing local WordPress/WooCommerce integration gate before deployment.
3. Measure real production-scale HPOS and legacy-order-storage parity and query plans on a safe staging clone.
4. Verify live Action Scheduler/WP-Cron push/email retries and FCM invalid-token cleanup with test credentials/devices.
5. Plan a separate legacy cleanup for the 168 full-plugin PHPStan findings and 54,616 WPCS errors/2,687 warnings; they are not silently auto-fixed in this compatibility-focused release.
6. Apply Redis, OPcache, PHP-FPM, CDN, compression, and MySQL slow-query settings only through staged infrastructure changes described in `docs/operations/WORDPRESS_PERFORMANCE.md`.

## Local release artifacts

- WordPress: `build/release/LPCO-Commerce-7.1.0-Hardened.zip`
- WordPress ZIP SHA-256: `0F5E4B75C56564F67667C9691CC666F9321C8FB40C413CA18465D7AD5C959B85`
- Android APK: not generated because the local NDK package is malformed; no false success is reported.
