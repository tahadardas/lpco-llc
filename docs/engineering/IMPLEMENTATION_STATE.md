# LPCO engineering hardening — implementation state

Last updated: 2026-12-06

## Active phase

Phase 13 — final release verification. Engineering phases 1–12 are implemented
and verified locally. Android APK assembly remains blocked by the workstation's
malformed NDK 28.2 package; it will not be repaired without explicit approval.

Current work order:

1. Make prices, price groups, currencies, units, availability, and totals server-authoritative.
2. Make order idempotency atomic and scoped to the authenticated customer.
3. Harden authentication/session handling without changing the configured ten-year JWT lifetime.
4. Isolate authenticated caches by user/pricing context.
5. Continue through database/catalog performance, API, Flutter, integration, and release phases.

Phase 1 was committed locally as `4ba1ebb`.
Phase 2 was committed locally as `fdedfe4`.
Phase 3/4 was committed locally as `eba6b7f`.
Phase 5 was committed locally as `60d6ea3`.
Phase 6 was committed locally as `0d7737c`.
Phase 7/8 was committed locally as `253db87`.
Phase 9 was committed locally as `e70c809`.
Phase 10 was committed locally as `a08a554`.
Infrastructure/CI/release documentation was committed through `26d8933`.
Central cache and asynchronous mail work was committed as `75ff0b2` and `ee995f0`.
Quality normalization and disposable integration were committed as `df836f4` and `66ff6c1`.
Legacy callback repair and measured performance tooling were committed as `0fa8e49` and `04fb755`.

## Confirmed findings

- The existing order endpoint accepts client-provided `unit_price`, `currency`, unit metadata, and pricing-group metadata when creating WooCommerce orders.
- Product validation currently skips invalid lines instead of rejecting the whole order.
- The current idempotency lookup is a read-before-create query and is not atomic under concurrent requests.
- Authenticated catalogue requests currently allow request parameters to override the stored user price group and currency.
- The Flutter client already uses stable unit concepts (`piece` and `package`) and sends an idempotency key, so the server contract can be hardened while retaining backward compatibility.
- The repository did not contain Git metadata locally. A local branch named `feature/lpco-engineering-performance-hardening` was anchored to `origin/agent/apple-review-compliance` without overwriting the working tree.

## Decisions

- Treat authenticated WordPress user metadata as the only authority for price group and currency.
- Treat all client prices and totals as advisory snapshots used only to detect stale carts.
- Preflight every order line before creating a WooCommerce order; a single invalid line rejects the request.
- Keep existing response fields and add structured error details for stale prices or invalid units.
- Preserve existing features and local service-centre work; no production deployment, GitHub push, dependency update, or destructive migration is authorized.

## Phase 1 implementation

- Added one server-authoritative pricing service for price groups, currencies, piece/package units, quantity, availability, stock, and totals.
- Added atomic, customer-scoped order idempotency with payload fingerprints, completed-order recovery, conflict handling, and stale-lock recovery.
- Preserved the public order callback and response compatibility while rejecting incomplete orders instead of silently skipping invalid lines.
- Hardened local HS256 JWT verification, temporal claims, optional issuer validation, user binding, and token revocation without changing the configured ten-year nominal lifetime.
- Ignored authenticated catalogue price-context overrides supplied by the request and retained stored customer context as the authority.
- Scoped authenticated in-process caches by user and price context and forced private/no-store response headers.
- Added an in-memory Flutter network-session context; request de-duplication, caches, and pending work can no longer cross a session boundary.
- Removed the duplicate plaintext JWT copy from Hive metadata while keeping secure-storage compatibility and migrating legacy metadata on restore.
- Disabled authenticated HTTP disk caching, restricted automatic retries to safe/idempotent requests, and retained offline user-scoped catalogue storage.
- Added structured stale-price and order-in-progress handling to queued Flutter orders.

## Phase 2 implementation

- Added a request-aware plugin bootstrap under `includes/core/bootstrap/` while preserving the original file order and public hooks.
- Isolated admin page renderers, import/export handlers, notification administration, and product-order CSV handlers from ordinary REST/frontend requests.
- Kept shared WooCommerce hooks and REST administration endpoints loaded outside `is_admin()` so API behavior remains available.
- Consolidated cache headers, post-meta batching, attachment/term helpers, product-query priming, product age/order helpers, and manual ordering helpers into `api/utils.php`.
- Removed duplicate `function_exists` implementations from catalogue/security files so include order no longer selects behavior.
- Added a CLI regression guard that verifies admin-only isolation and duplicate API function ownership.

## Phase 3/4 implementation

- Added versioned, repeatable, non-destructive `dbDelta` migrations for rebuildable catalogue index, term relation, search, exact identifier, and change-log tables.
- Added incremental per-product indexing for visibility, stock state, manual sorting, brand/category relations, SKU/barcodes/codes, normalized Arabic search text, and catalogue revision.
- Added a resumable 100-product rebuild job using WooCommerce Action Scheduler when available and WP-Cron as a fallback.
- Added indexed batch counts for categories and brands and one grouped brand/category relationship query, with V1-compatible fallbacks until the initial index is ready.
- Added B-tree exact identifier lookup and normalized partial search before the legacy posts/postmeta fallback.
- Removed `per_page=-1` from home-by-category; each category now requests only its bounded product count and the undefined `force_refresh` variable is fixed.
- Corrected search pagination and added filter-before-pagination handling for authenticated price, attribute, SKU/barcode, and price-sort filters so totals represent the matching set.
- Added atomic option increments for catalogue/cache revisions and request-level invalidation coalescing; versioned keys replace transient-table deletion on ordinary updates.
- Added a CLI regression suite for schema/index declarations, Arabic normalization, bounded home queries, and pagination guards.

## Phase 5 implementation

- Preserved all `/wp-json/dms/v1/` routes and added isolated `/dms/v2` contracts.
- Added a lightweight health route that does not fetch catalogue or customer records.
- Added a bounded home-bootstrap route with optional sections, catalogue/config revisions, banners, category/brand summaries, and lightweight slider/featured/latest products.
- Added cursor-based incremental catalogue changes and on-demand product details.
- Added distinct lightweight list/detail DTOs; list payloads exclude long descriptions, full galleries, and variation bodies while retaining pricing units, currency, stock, brand, and categories.
- Added revision/scope-based ETags, 304 handling before expensive home assembly, request/correlation IDs, response size metrics, optional Server-Timing, and bounded per-client V2 rate limits.
- Added `docs/api/openapi-dms-v2.yaml` plus a V1/V2 route compatibility regression guard.

## Phase 6 implementation

- Changed notification requests to persist the inbox notification first and enqueue delivery instead of performing serial FCM calls in the HTTP request.
- Added durable 100-token jobs through WooCommerce Action Scheduler with a WP-Cron fallback.
- Added cursor-based batch continuation, exponential retry delay, invalid-token cleanup, and receipt-based duplicate-delivery prevention.
- Added job state (`queued`, `running`, `retrying`, `completed`, `cancelled`), sent/failed counters, attempts, and an authenticated admin status/retry endpoint.
- Preserved inbox availability when FCM is not configured and preserved the existing notification send response fields while adding queue status.

## Phase 7/8 implementation

- Changed reachability probing from the WordPress root to the lightweight V2 health route, with a V1 rollout fallback, in-flight de-duplication, adaptive retry intervals, and foreground lifecycle control.
- Removed catalogue timestamp cache busting and ordinary `noCache` policies; explicit refreshes use refresh-with-cache-fallback while normal reads honor the scoped HTTP cache.
- Removed full-gallery payloads from product/search/snapshot lists while keeping gallery requests on product-detail and barcode flows.
- Added cursor-based V2 catalogue synchronization per local user scope; upserts and deletes are applied without clearing the existing catalogue, and incomplete V2 list DTOs are merged with cached detail fields.
- Fixed same-batch Hive category/brand index loss, stale relationship cleanup, product/search deletion, and serialized concurrent product writes.
- Replaced the duplicated home banner refresh with one V2 home-bootstrap request that warms local categories, brands, banners, layout, and lightweight products, with V1 fallback during plugin rollout.
- Made home-banner and layout reads fall back to local data when the API is unavailable.
- Added focused regression coverage for batch indexes, concurrent writes, relationship moves, deletes/search cleanup, incremental sync, revision cursors, and one-request home bootstrap.

## Phase 9 implementation

- Reordered `ProductCubit` initialization so Hive products and each cached home section render before catalogue-revision or remote work.
- Replaced the all-or-nothing UI `Future.wait` with independently guarded section updates and logical request cancellation through monotonic request IDs.
- Prevented responses from an old query/session scope from overwriting newer state and invalidated pending work when the scope or cubit changes.
- Integrated V2 home bootstrap into the actual home-state path; V1 section calls remain as rollout fallbacks.
- Coalesced slider, featured, and manual-latest IDs into one lightweight product request and stopped requesting galleries for list cards.
- Made search initialization read cached categories before the revision check and refresh categories/revision in the background; the existing debounce and stale-result guard remain active.
- Reduced home image preloading to 12 first-card thumbnails instead of preloading gallery images for 24 products.
- Added direct cubit regression tests proving local-first rendering and stale-response rejection.

## Phase 10 implementation

- Removed the administrative path that loaded up to 500 order objects and then searched, filtered, sorted, and paginated them in PHP.
- Delegated customer/order search to the WooCommerce order data store through `wc_order_search`, then used one paginated `wc_get_orders` query for status, date, total/date ordering, and matching IDs.
- Applied allowed/requested warehouse conditions as order-meta query clauses before pagination so unauthorized orders are not loaded and discarded afterward.
- Added explicit rejection for requests targeting a warehouse outside the current administrator's allowed scope.
- Added warehouse-scope and `edit_shop_order` capability checks before an order status can be changed.
- Preserved the V1 response envelope and pagination fields and added a source regression guard for the bounded query path.

## Phase 11/12 implementation

- Extended DMS REST metrics with per-request SQL-query count, payload bytes, status, duration, request/correlation IDs, an opt-in `Server-Timing` header, and the `dms_api_request_metrics` integration hook.
- Added one versioned cache manager for catalogue, categories, brands, pricing, inventory, and home-layout domains, with persistent-object-cache preference, transient fallback, negative caching, short stampede locks, targeted invalidation, and hit/miss/set/delete/lock metrics.
- Replaced broad cache flushing and transient-table deletion on ordinary updates with versioned domain invalidation.
- Added a durable background email queue with deduplication, retry/backoff, cleanup, Action Scheduler support, and a WP-Cron fallback; non-critical admin, job-application, and Sham Cash email paths no longer block the request.
- Added an operations runbook for Redis object cache, OPcache, PHP-FPM, HTTP2/compression, CDN safety, MySQL slow-query analysis, staged rollout, and non-destructive rollback.
- Added a parameterized PowerShell staging harness that records sample count, logical API errors, content-type failures, P50/P95/max latency, payload bytes, SQL-query count, database time, and application time without embedding credentials.
- Pinned CI to Flutter 3.44.9/Dart from that SDK, enforced the lockfile, retained analyze/test/build gates, and runs every isolated PHP CLI regression suite.
- Added and locally ran a MariaDB-backed WordPress 6.7.2 + WooCommerce 9.9.5 integration test that activates the plugin, creates additive schema, dispatches repaired V1 callbacks, and exercises V2 health/home-bootstrap contracts.
- Added a deterministic 240-product benchmark fixture and measured the baseline/current plugin in isolated Docker environments; results and limitations are in `docs/performance/BEFORE_AFTER.md`.
- Ran PHPStan 2.4.0 level 5 successfully on the 11 critical hardening modules using an external isolated tool directory; the full legacy plugin scan still reports 168 existing issues.
- Ran WordPress Coding Standards 3.4.1 over the plugin and normalized the hardening modules; the full legacy source still contains 54,616 errors and 2,687 warnings and is recorded as remaining debt rather than hidden.

## Phase 13 release preparation

- Added `docs/release/UPGRADE_AND_ROLLBACK.md` with additive-migration, staged rollout, acceptance, and non-destructive rollback procedures.
- Created and structurally verified an installable `LPCO-Commerce-7.1.0-Hardened.zip` with 71 entries, one `lpco-commerce` top-level directory, and the main plugin entry point. Current SHA-256: `0F5E4B75C56564F67667C9691CC666F9321C8FB40C413CA18465D7AD5C959B85`.
- Verified the Android release configuration finds the original `key.properties`, all required signing fields, the original upload keystore, and Firebase configuration without printing any secret values.
- Ran the complete Flutter static-analysis and test gates. Release APK assembly is currently blocked before signing because the workstation's required Android NDK `28.2.13676358` installation is incomplete and has no `source.properties`; the project and signing files were not changed to work around the environment failure.

## Local tool constraints

- Flutter 3.44.9 and Dart 3.12.2 are available.
- PHP is available through XAMPP with `php.exe -n`; the installed `php.ini` has invalid root-relative extension paths, so verification intentionally bypasses it.
- Composer 2.11.3, PHPStan 2.4.0, WPCS 3.4.1, PHPCS 3.13.6, WordPress stubs, and WooCommerce stubs are installed under an external isolated tooling directory; no project dependency or lockfile was changed.
- Docker Desktop supplied disposable WordPress 6.7.2, WooCommerce 9.9.5, MariaDB 10.11, and checksum-verified WP-CLI 2.12.0 test environments. No production site was touched.
- Android NDK `28.2.13676358` is malformed and lacks `source.properties`. The healthy installed NDK 29 was not substituted because that would change the approved build environment.

## Files changed in the hardening program

- `docs/engineering/IMPLEMENTATION_STATE.md` — persistent implementation journal.
- `wp/.../includes/modules/pricing/class-dms-pricing-service.php` — server-authoritative pricing and order-line validation.
- `wp/.../includes/modules/orders/class-dms-order-idempotency-store.php` — atomic request reservation and recovery.
- `wp/.../includes/modules/orders/class-dms-order-service.php` — validated order creation orchestration.
- DMS bootstrap/API files — module loading, JWT validation, cache isolation, private response headers, and authenticated catalogue context.
- `lib/core/session/network_session_context.dart` plus session/storage/network files — credential isolation and secure token persistence.
- Flutter order repository and focused PHP/Flutter tests — structured conflict handling and regression coverage.
- `includes/core/bootstrap/class-dms-plugin-bootstrap.php` — request-aware shared/admin loading.
- `tests/test-bootstrap-architecture-cli.php` — architecture ownership regression guard.
- `includes/core/database/class-dms-database-migrator.php` — versioned read-model migrations.
- `includes/modules/catalog/class-dms-catalog-read-model.php` — incremental index, search, counts, changes, and rebuild jobs.
- `tests/test-catalog-read-model-cli.php` — catalogue database/query regression guards.
- `includes/modules/catalog/class-dms-product-dto-factory.php` — lightweight V2 product DTOs.
- `includes/api/middleware/class-dms-api-middleware.php` — request IDs, timing, payload metrics, and V2 rate limits.
- `includes/api/v2/class-dms-v2-controller.php` — health, home bootstrap, changes, and product detail endpoints.
- `docs/api/openapi-dms-v2.yaml` — V2 contract.
- `includes/modules/notifications/class-dms-notification-job-service.php` — durable batched push queue and recovery controls.
- `tests/test-notification-jobs-cli.php` — synchronous-send and job-control regression guard.
- Flutter reachability, refresh-coordinator, product-repository, Hive catalogue/search files — health probing, scoped incremental synchronization, local-first caching, and home bootstrap.
- `test/features/products/data/repositories/product_repository_brand_order_test.dart` — local-index, catalogue-change, and home-bootstrap regression coverage.
- Flutter product/search cubits and home image-preload settings — local-first rendering, independent sections, request freshness, and bounded image work.
- `test/features/products/presentation/cubit/product_cubit_local_first_test.dart` — local-first and stale-response regression coverage.
- `includes/admin-endpoints.php` and `tests/test-admin-orders-query-cli.php` — server-side administrative order querying, warehouse authorization, and regression guards.
- `includes/api/middleware/class-dms-api-middleware.php` — safe REST timing, SQL count, payload, and metrics-sink instrumentation.
- `docs/operations/WORDPRESS_PERFORMANCE.md` and `tools/performance/measure-api.ps1` — optional infrastructure and repeatable staging measurement guidance.
- `includes/core/cache/class-dms-cache-manager.php` and `tests/test-cache-manager-cli.php` — versioned domains, stampede/negative caching, targeted invalidation, and metrics regression guards.
- `includes/modules/notifications/class-dms-email-job-service.php` and `tests/test-email-jobs-cli.php` — durable non-critical email delivery and source guards.
- `tools/integration/run-wordpress-smoke.ps1`, `tools/integration/wordpress-smoke.php`, and `tests/test-php-output-safety-cli.php` — fresh-install integration, callback dispatch, and BOM/output safety.
- `tools/performance/seed-wordpress-catalog.php`, `tools/performance/wordpress-benchmark-metrics.php`, and `docs/performance/BEFORE_AFTER.md` — deterministic fixture, disposable instrumentation, and measured results.
- `tools/release/package-wordpress.ps1` — reproducible, structure-validated WordPress ZIP packaging.
- `.github/workflows/ci.yml` — pinned Flutter gates, PHP regression suites, and real WordPress/WooCommerce integration smoke tests.
- Apple-review branch files were reconciled into the working tree while preserving local service-centre changes; unrelated files remain unstaged.

## Verification log

- WordPress project triage classified the DMS source as a WordPress plugin.
- PHP 8.2 lint passed for 70/70 plugin PHP files.
- All 14/14 isolated PHP CLI suites passed, including all 15 password-management scenarios, cache/email queues, output safety, and repaired legacy callbacks.
- Focused PHPStan level 5 passed with no errors on the 11 critical hardening modules. The full-plugin legacy scan reported 168 findings and remains explicit debt.
- Full WPCS measurement reported 54,616 errors and 2,687 warnings across legacy source; PHPCBF normalized the selected hardening modules and all gates were rerun afterward.
- A fresh disposable WordPress/WooCommerce/MariaDB install activated the plugin and passed schema, V1 callback dispatch, and V2 smoke assertions (`WORDPRESS_INTEGRATION_PASS=True`).
- The baseline/current benchmark used 240 products, 12 categories, 8 brands, 3 warm-ups, and 30 measured requests per route. The hardened run returned 150/150 valid JSON responses; full values and caveats are in `docs/performance/BEFORE_AFTER.md`.
- Final Flutter gate passed before the subsequent WordPress-only verification work: `flutter analyze` reported no issues and all 165 Flutter tests passed.
- No project dependency versions were changed by the hardening commits.
- The WordPress release ZIP structure and main plugin entry were verified and the current SHA-256 is recorded above.
- Android signing inputs are present and wired correctly. `flutter build apk --release` reached Gradle but failed before signing because the required NDK package is malformed; no APK success or signature verification is claimed.
- Live FCM delivery, real mail transport, production-scale HPOS/legacy parity, and production infrastructure tuning still require safe staging/test credentials and are not claimed.

## Last repository baseline

- Local branch base: `7866d85578a6d7ca02409ff38f274733706f092a`
- Base branch: `origin/agent/apple-review-compliance`
- Latest hardening implementation commit before final documentation: `04fb755` (`test(performance): benchmark disposable WordPress APIs`).
- No remote push has been performed.
