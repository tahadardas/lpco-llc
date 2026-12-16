# LPCO differential security review — engineering closure V2

## Executive summary

| Severity | Count |
|---|---:|
| Critical | 0 |
| High | 0 |
| Medium | 0 |
| Low | 0 |

**Overall risk:** Low for the reviewed SEC-01 through SEC-08B changes.

**Recommendation:** Approve the completed SEC-01 through SEC-08B batches. Their focused authorization, compatibility, syntax, static-analysis, and regression gates passed.

## What changed

**Baseline:** `6ac0221ad65d36bd3d555296d7111495db3035df`

The legacy V1 catalogue responses previously exposed the complete `_dms_prices` matrix. The change keeps the legacy group-keyed response shape but returns only the authenticated server-side group and currency. Non-financial unit labels and counts remain compatible with older Flutter clients.

## Security analysis

- **Attacker model:** guest or authenticated customer calling V1 product, search, barcode, or category catalogue paths.
- **Previous impact:** the response disclosed prices configured for unrelated customer groups and currencies.
- **Trust boundary:** WordPress user metadata remains authoritative; request parameters cannot select a different group or currency.
- **Blast radius:** two V1 DTO construction sites plus all callers of those catalogue callbacks.
- **Compatibility:** `unit_options` is unchanged and `_dms_prices` remains a group-keyed map for older clients.
- **Fail-closed behavior:** if the authoritative pricing service is unavailable, the legacy metadata is empty rather than falling back to the full matrix.
- **Cache invalidation:** the code-level response schema namespace changes from the previous implicit namespace to `s2`, making all older guest and authenticated catalogue entries unreachable without a destructive global cache flush.

## Test coverage analysis

Focused regression assertions cover authenticated and guest scopes, currency isolation, package pricing, presentation compatibility, and the absence of another group's known price.

Focused PHPStan comparison reports the same 11 legacy findings in `catalog-logic.php` before and after the change, and no finding in the modified pricing service. No new static-analysis finding was introduced.

## Historical context

The unscoped metadata originated in the initial catalogue implementation and was retained during later hardening work. No prior security validation was removed by this change.

## SEC-02 — JWT configuration closure

- **Attacker model:** unauthenticated caller presenting a forged or malformed bearer token.
- **Root cause:** a defined but blank `JWT_AUTH_SECRET_KEY` reached `hash_hmac`, and a missing JWT `alg` header inherited an HS256 default.
- **Fix:** secret resolution fails closed for undefined, blank, or invalidly typed configuration; the header must explicitly declare HS256.
- **Compatibility:** the configured secret is used byte-for-byte, valid existing HS256 tokens remain accepted, and the ten-year JWT lifetime is unchanged.
- **Blast radius:** one manual validator called by the shared DMS permission path; all protected REST routes benefit from the same check.
- **Verification:** valid long-lived token, bad signature, absent algorithm, missing claims, expiry, issuer mismatch, password revocation, missing secret, blank secret, and password-management regression scenarios passed. Focused PHPStan reported zero findings.

## SEC-03 — member object authorization

- **Attacker model:** authenticated back-office user who may legitimately manage customers but must not modify elevated WordPress accounts or assign arbitrary commercial contexts.
- **Root cause:** route-level `manage_woocommerce`/`manage_options` access was not followed by target-level authorization inside create, update, and delete callbacks.
- **Fix:** customer accounts retain the established `manage_woocommerce` workflow; elevated and non-customer accounts require both top-level administration and native `edit_user`/`delete_user` capability. Compatibility filters cannot widen access to elevated accounts.
- **Business integrity:** new price groups, currencies, and account states must match configured values. An unchanged legacy value remains editable, preventing a forced migration or customer-policy change.
- **Blast radius:** three member mutation callbacks. Read-only member listing and all unrelated administration modules are unchanged.
- **Verification:** shop-manager/customer compatibility, administrator protection, mixed-role protection, native administrator capability, configured values, invalid values, unchanged legacy values, and callback source guards passed. PHPStan reports the same nine legacy findings as baseline and no new finding.

## SEC-04 — warehouse object authorization

- **Attacker model:** authenticated back-office staff member with valid administration access but assigned to only a subset of warehouses.
- **Root cause:** order listing, detail and status changes already reused the warehouse filter, while dashboard statistics used unrestricted aggregate queries and a global cache; the App Orders invoice screen and its direct download handler checked only broad management capabilities.
- **Fix:** all order-derived statistics now apply the existing warehouse meta-query before counting or summing. Scoped results use cache keys isolated by staff user ID and the normalized assigned warehouse set. The App Orders page and direct administrative invoice download use the same policy, and administrative invoice URLs are issued only after an object-scope check.
- **Compatibility:** an empty warehouse assignment continues to mean unrestricted access exactly as before. Existing warehouse assignments are not modified. Customers retain access to their own invoices, and the existing short-lived invoice bearer-token flow remains unchanged.
- **Performance:** unrestricted administrators retain the existing optimized SQL/WooCommerce aggregate path. Only warehouse-scoped monthly revenue is paged through bounded 100-order batches and cached for ten minutes.
- **Blast radius:** dashboard order statistics and administrative invoice surfaces. Customer ordering, order distribution, product exports, and non-order statistics are unchanged.
- **Verification:** allowed and foreign warehouse orders, manager invoice access, customer ownership, per-staff cache isolation, scoped query construction, App Orders query scope, and direct download guards are covered by the new regression suite.

## SEC-05 — explicit credentialed CORS policy

- **Attacker model:** a hostile website attempting credentialed cross-origin calls to LPCO REST endpoints from an arbitrary Origin.
- **Root cause:** the custom REST response filter copied `get_http_origin()` directly into `Access-Control-Allow-Origin` and enabled credentials. The existing administrator allow-list setting was not consulted.
- **Fix:** origins are reduced to canonical HTTP(S) scheme/host/port values and matched exactly against an explicit list. The list includes the current WordPress site origins, the LPCO production/www domains, the established port-8080 local preview, administrator settings, an optional deployment constant, and two compatibility filters. WordPress's unrestricted REST reflector is removed both at plugin load and after REST initialization; the final response filter also removes credential headers for a rejected Origin.
- **Compatibility:** Android and iOS requests normally carry no browser Origin and are unaffected. LPCO web, `www`, and the established Flutter Web preview remain allowed. Additional approved development or deployment origins can be configured without code changes.
- **Security boundary:** wildcard origins, opaque `null`, non-HTTP schemes, credential-bearing URLs, malformed/header-injection values, and arbitrary domains are rejected. Credentials are emitted only with an exact approved origin.
- **Verification:** runtime tests cover canonicalization, production/www/local/configured origins, arbitrary origins, opaque origins, invalid schemes, header injection, replacement of the WordPress reflector, and absence of direct raw-origin reflection. All 19 plugin CLI suites pass; focused PHPStan has the same four legacy findings as baseline and no new finding.

## SEC-06 — customer-service page and asset isolation

- **Attacker model:** an authenticated customer trying another customer's protected document UUID, supplying a known public upload URL to the legacy asset adapter, or reading a denied service page through native WordPress REST/search/feed/embed surfaces.
- **Root cause:** `protected-assets` already tied an asset to an enabled item and evaluated page plus item ACLs, but the compatibility `/asset` route checked only whether a URL resolved to any local upload/plugin file. Native WordPress page endpoints were not coupled to the service ACL. Private-directory string checks did not resolve symlinks before comparing web-root boundaries.
- **Fix:** the legacy route now resolves the requested physical file and serves it only if the same file is referenced by a published service page visible to the current member. Managed private assets retain the existing protected route and now revalidate secure outside-web-root storage plus strict realpath containment at delivery time. Native page collection/detail REST, search, feeds, oEmbed and sitemaps exclude denied content, while allowed service pages and binary responses opt out of public caching.
- **ACL integrity:** asset access still requires an enabled database item whose page rule and item rule both allow the same WordPress User ID. No ACL mode, beneficiary list, page order or document record is modified.
- **Compatibility:** authorized members continue receiving the existing legacy base64 response shape and protected binary URLs. HTTP Range, inline/download disposition, PDF/image/Word MIME handling and the `protected-assets` route remain intact.
- **Storage boundary:** upload and delivery resolve the actual private directory, reject a symlink or configured location inside either WordPress ABSPATH or the server document root, and reject sibling-prefix/path traversal attempts.
- **Verification:** runtime tests prove the allowed user can read a linked asset, a second user cannot, and an unlinked asset is denied. Physical path containment, native WordPress leak guards, no-store headers, service PHP syntax, all 19 DMS CLI suites, and focused PHPStan baseline comparison passed with no new finding.

## SEC-07 — precise account-data cleanup

- **Attacker/failure model:** deleting one saved customer account whose scope is a prefix of another account's scope, or encountering a damaged offline queue record during that deletion.
- **Root cause:** Hive keys and the malformed-JSON fallback used `contains(scope)`. The scope `user_12` therefore matched `user_123`, `user_1234`, and arbitrary payload text.
- **Fix:** local cleanup recognizes only documented keys in the `<known prefix>::<exact user scope>[::<suffix>]` shape. Queue ownership is determined only from successfully decoded JSON whose `user_scope` exactly equals the deleted scope. A damaged record is retained for recovery rather than guessed from text.
- **Compatibility and migration:** all current and legacy key formats remain unchanged, so no schema migration is necessary. App upgrades do not invoke deletion and do not clear carts, saved products, cached orders, or pending operations. Explicit deletion still removes only the selected account's records.
- **Blast radius:** the account-scoped deletion helper and its sync-queue ownership check. Normal reads, writes, synchronisation, guest data, and session authentication are unchanged.
- **Verification:** tests cover every current scoped-key prefix, the exact `user_12`/`user_123`/`user_1234` boundary, misleading suffix values, malformed keys, guest scope, exact queue ownership, and corrupted payload retention. Focused Flutter analysis reports no issue.

## SEC-08A — local session-secret residue

- **Attacker/failure model:** local device inspection after upgrading from a release that duplicated JWTs in Hive, a stale authenticated response retained by the historical disk cache, or sensitive member/order fields copied from a debug log.
- **Root cause:** plaintext metadata was cleaned only when session restore reached its rewrite step; the private no-cache policy did not invalidate historical cache records; administration diagnostics printed a 600-character response preview.
- **Fix:** storage schema migration 3 removes recognized authentication fields from metadata while leaving the authoritative secure-storage token untouched. Session deserialization always initializes the token empty and then uses secure storage. The existing HTTP cache is marked for a one-time purge, and administration diagnostics now expose only status, authentication-header presence, payload kind and Dio error type.
- **Compatibility:** user identity, secure JWT, timestamps, account scope, cart, favourites, cached orders and pending operations are preserved. No API route, timeout, retry, business policy, or release dependency changes.
- **Blast radius:** session metadata migration/deserialization, one historical cache cleanup gate, and debug-only administration diagnostics.
- **Verification:** focused tests cover case-insensitive secret removal, source-map immutability, rejection of plaintext metadata JWTs, secure-session preservation, authorization policy, and administration payload redaction. Focused Flutter analysis reports no issue and all 202 Flutter tests pass.

## SEC-08B — invoice sharing residue

- **Attacker/failure model:** local device inspection after a customer or administrator used the Share action but never chose the separate Save action.
- **Root cause:** native sharing delegated to `saveToDevice`, which writes a permanent PDF under application documents, and then shared that path without removing it.
- **Fix:** native sharing supplies the generated bytes as an in-memory PDF `XFile`, with an explicit filename override. The platform sharing layer manages any transient materialization. The separate save/download path remains unchanged and intentionally persistent.
- **Compatibility:** invoice generation, Arabic content, filename, share subject/message, web sharing, explicit saving, and both customer/admin callers are preserved.
- **Blast radius:** only native invoice Share. Service PDFs already stay in memory and are unchanged.
- **Verification:** a regression test checks byte identity, MIME-backed in-memory transport, filename, subject, and the absence of a persistent source path. Focused analysis and all 203 Flutter tests pass.

## BIZ-01 — canonical catalogue and order pricing

- **Failure model:** independent catalogue and order implementations could diverge after a maintenance change, showing a customer one price while order preflight authoritatively accepts another.
- **Baseline contract:** an executable golden master first captured guest discounted WooCommerce fallback, authenticated price-group and currency selection, piece/package units, explicit and derived package prices, variation fallback, aliases and line totals.
- **Fix:** catalogue compatibility functions and the V2 product DTO path now delegate to the same `DMS_Pricing_Service` methods used by order preflight. Existing helper names and payload envelopes remain available to callers.
- **Business compatibility:** no stored price, configured group, currency policy, rounding rule, WooCommerce sale price, unit label or client payload field was migrated or rewritten. Guest and authenticated fallbacks are preserved by the golden-master assertions.
- **Blast radius:** server-side price resolution only. Cart persistence, order creation, warehouse routing, payment, authentication and the Flutter UI are unchanged.
- **Verification:** all 20 DMS CLI suites and the extended pricing golden master pass. PHP syntax passes, and focused PHPStan has no new finding relative to the fixed baseline.

## BIZ-02 — sale units and base inventory

- **Failure model:** a package containing multiple canonical pieces was validated and later deducted as one WooCommerce stock unit because the displayed order quantity was reused as the inventory quantity.
- **Current LPCO definition:** product matrices describe the canonical piece unit and the number of those units in each package. WooCommerce remains the source of the numeric stock balance; the displayed order quantity remains the selected sale unit.
- **Fix:** preflight derives `base_stock_quantity = sale_quantity × unit factor` and checks that value through the product's native `has_enough_stock`, preserving WooCommerce backorder behavior. The order item still stores and displays sale quantity, price and unit metadata. A hidden factor feeds WooCommerce's documented order-item quantity filter, whose resulting `_reduced_stock` value is also what native cancellation/refund restoration uses.
- **Compatibility:** products intentionally stocked in sale units can declare `_dms_stock_unit=sale_unit` or use `dms_ecom_base_stock_unit`. Existing invoices, totals, package labels and order quantities are unchanged. No current stock balance, historical order or stored product matrix is migrated.
- **Blast radius:** new API-created line-item stock preflight and WooCommerce stock reduction for lines carrying the new hidden factor. Other WooCommerce orders and legacy lines without that metadata return the original quantity unchanged.
- **Verification:** regression cases cover piece and package factors, insufficient converted stock, sale-unit opt-out, hidden metadata, visible order quantity and hook registration, followed by the full DMS CLI gate and focused static comparison.

## BIZ-03 — shared-cart inventory aggregation

- **Failure model:** two individually valid lines could consume the same WooCommerce stock record and exceed it only in aggregate, especially when a variation delegates inventory to its parent product.
- **Fix:** fully resolve line units and their base quantities, group them by WooCommerce's `get_stock_managed_by_id()` identity, and call the stock owner's native availability check once with the combined amount.
- **Business compatibility:** selected product stock status remains enforced, `has_enough_stock()` remains authoritative for managed/unmanaged stock and backorders, and order lines continue to preserve their separate displayed quantities, prices and variation identities.
- **Blast radius:** server-side preflight for multi-line orders. No product balance, stock status, backorder setting, order item, cart cache or historical order is mutated by the aggregation pass.
- **Verification:** tests prove duplicate lines and parent/variation lines cannot exceed shared stock, while the existing backorder allowance still permits the same order. Package conversion and pricing regressions remain green.

## BIZ-04A — business-complete idempotency fingerprint

- **Failure model:** a caller could reuse a customer-scoped UUID with a different address, note, variation selection or price snapshot and reach the existing-order response before any fingerprint comparison.
- **Fix:** create the canonical business fingerprint before the existing-order lookup and require a match before replay. The hash now binds customer, currency, payment, normalized line identities/units/prices/attributes, billing, shipping, customer note and selected order metadata.
- **Canonical behavior:** associative attribute order and equivalent numeric price formatting produce the same hash; every tested material business change produces a different hash.
- **Legacy recovery:** the prior hash algorithm remains available only as an accepted compatibility candidate. Existing orders without a historical fingerprint are returned to prevent duplication. This intentionally prioritizes returning the original order over creating a second order when an old record cannot prove fields the old algorithm never captured.
- **Blast radius:** UUID replay and reservation matching. UUID format, customer scoping, pricing preflight, Flutter pending-order UUID reuse and response fields are unchanged.
- **Verification:** runtime tests cover same-payload replay, changed payload rejection, each newly bound field, canonical equivalence, cross-customer isolation and compatible legacy completion; source guards prove mismatch validation precedes the replay response.

## BIZ-04B — leased and fenced idempotency transitions

- **Failure model:** a long-running worker could outlive its timestamp lease, while a second worker deleted and recreated the reservation. The first worker could still persist an order, and completion was a non-conditional option update. A crash after order save also lacked a durable intermediate state.
- **Fix:** retain the unique customer+UUID option key, but transition its serialized record with database compare-and-swap. PROCESSING leases have an owner and monotonically increasing fencing token; heartbeat renews only the current owner; stale/retryable takeover increments the fence; stale workers fail their pre-save heartbeat. ORDER_PERSISTED records bind the saved Order ID and recover to COMPLETED without creating another order.
- **Failure states:** retryable failure remains as FAILED_RETRYABLE and can be atomically reclaimed. FAILED_TERMINAL is durable and cannot be reclaimed. Completed records discard their lease owner while retaining fingerprint, order ID and fence audit history.
- **Compatibility:** external response states and UUIDs remain unchanged. Existing lowercase PROCESSING/COMPLETED records are read case-insensitively, old reservations without fencing can be reclaimed with fence 1, and existing-order ownership is still checked against the authenticated customer.
- **Blast radius:** server order-creation reservation lifecycle. Product pricing, stock policy, saved order payloads, Flutter retry UUIDs and WooCommerce payment/status behavior are unchanged.
- **Verification:** deterministic tests cover atomic claim, parallel rejection, lease renewal, stale takeover, stale-worker fencing, retryable reclaim, terminal rejection, persisted-order crash recovery and completed replay. A true multi-process WordPress/MySQL concurrency run is still required before release sign-off.

## Analysis methodology

- Strategy: surgical review of each completed P0 boundary against the fixed baseline.
- Techniques: baseline diff, caller and endpoint search, business-compatibility inspection, attacker modeling, focused runtime/source regressions, PHP syntax, and PHPStan baseline comparison.
- Limitation: this report currently covers SEC-01 through SEC-08B; later closure batches will be appended after their own gates pass. Public files intentionally retained in the historical WordPress media library remain governed by the web server; customer-private uploads must use the existing outside-web-root managed-content workflow.
