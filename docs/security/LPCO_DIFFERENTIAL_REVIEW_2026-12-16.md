# LPCO differential security review — engineering closure V2

## Executive summary

| Severity | Count |
|---|---:|
| Critical | 0 |
| High | 0 |
| Medium | 0 |
| Low | 0 |

**Overall risk:** Low for the reviewed SEC-01 change.

**Recommendation:** Approve the SEC-01 change. The focused pricing, legacy callback, cache-isolation, V2 contract, syntax, and source-regression gates passed.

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

## Analysis methodology

- Strategy: surgical review of the P0 pricing-data boundary.
- Techniques: baseline diff, git blame, caller search, Flutter compatibility inspection, attacker modeling, and focused regression tests.
- Limitation: this report covers SEC-01 only; later closure batches will be reviewed separately.
