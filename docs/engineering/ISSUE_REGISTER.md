# LPCO engineering closure V2 — issue register

Baseline: `origin/main` at `6ac0221ad65d36bd3d555296d7111495db3035df`.

| Issue ID | Priority | Affected files | Root cause | Implemented fix | Verification | Commit | Status |
|---|---:|---|---|---|---|---|---|
| SEC-01 | P0 | `includes/api/catalog-logic.php`, `includes/api/security-helpers.php`, `includes/modules/pricing/class-dms-pricing-service.php` | V1 product DTOs returned the complete `_dms_prices` matrix for every customer and guest, and existing cache entries could retain leaked matrices after deployment. | Added a V1 compatibility adapter that preserves the group-keyed envelope while returning only the server-authorized group, currency, and unit presentation fields. Both legacy catalogue paths now use it. Rotated the code-level API response cache namespace so old entries cannot be served. | Pricing, legacy callback, cache-isolation, and V2 contract CLI suites passed; PHP syntax passed; PHPStan introduced no finding relative to baseline. | `fix(security): scope legacy pricing metadata` | Verified |
