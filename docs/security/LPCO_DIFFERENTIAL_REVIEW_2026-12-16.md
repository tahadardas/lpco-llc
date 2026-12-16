# LPCO differential security review — engineering closure V2

## Executive summary

| Severity | Count |
|---|---:|
| Critical | 0 |
| High | 0 |
| Medium | 0 |
| Low | 0 |

**Overall risk:** Low for the reviewed SEC-01 through SEC-05 changes.

**Recommendation:** Approve the completed SEC-01 through SEC-05 batches. Their focused authorization, compatibility, syntax, static-analysis, and regression gates passed.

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

## Analysis methodology

- Strategy: surgical review of each completed P0 boundary against the fixed baseline.
- Techniques: baseline diff, caller and endpoint search, business-compatibility inspection, attacker modeling, focused runtime/source regressions, PHP syntax, and PHPStan baseline comparison.
- Limitation: this report currently covers SEC-01 through SEC-05; later closure batches will be appended after their own gates pass.
