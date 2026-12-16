# LPCO WordPress performance runbook

This runbook is a staging/production operator guide. The plugin does not require Redis, a CDN, or server configuration changes; every item below is optional and must be applied by the hosting administrator after a backup and staging verification.

## Rollout order

1. Capture the current PHP, WordPress, WooCommerce, database engine/version, HPOS state, traffic, and P50/P95 metrics.
2. Deploy the plugin ZIP to staging and let its repeatable database migration finish.
3. Verify `/wp-json/dms/v2/health`, the catalogue-index readiness flag, Action Scheduler, login, prices, cart, order creation, invoices, Sham Cash, notifications, and administration.
4. Enable one infrastructure layer at a time: OPcache, PHP-FPM tuning, persistent object cache, compression/HTTP2, then the image CDN.
5. Compare the same endpoints and test accounts after each change. Roll back the last layer if errors, cache leakage, or latency regressions appear.

## Redis object cache

- Use a maintained WordPress Redis object-cache drop-in supported by the host; do not point multiple sites at the same unprefixed key space.
- Configure a unique `WP_CACHE_KEY_SALT`, authenticated/TLS Redis where supported, bounded memory, and an eviction policy agreed with the host.
- Keep Redis inaccessible from the public network. Do not store JWTs, passwords, or order request bodies in shared cache keys.
- Validate with the plugin's health/diagnostic tooling and `wp cache get`/`set` if WP-CLI is available. Exercise two users with different price groups and currencies before production activation.
- Rollback: deactivate the drop-in through its supported mechanism, remove only that site's `object-cache.php` if instructed by the provider, and verify transient fallback. Never run a shared `FLUSHALL`.

## PHP OPcache and PHP-FPM

Suggested starting points must be adjusted to the site's plugin count and available RAM:

```ini
opcache.enable=1
opcache.memory_consumption=192
opcache.interned_strings_buffer=16
opcache.max_accelerated_files=20000
opcache.validate_timestamps=1
opcache.revalidate_freq=2
opcache.save_comments=1
```

- In immutable/container deployments, timestamp validation may be disabled only when the release process explicitly resets OPcache.
- Size PHP-FPM `pm.max_children` from measured worker RSS and reserve memory for MySQL/Redis/the OS. Configure request slow logs and a finite `request_terminate_timeout` above the order endpoint's accepted SLO.
- After a release, use the host's graceful PHP-FPM reload. Do not restart the production service from this repository or from an application request.

## HTTP, compression, and CDN

- Enable HTTP/2 or HTTP/3 and keep-alive at the reverse proxy. Enable Brotli or gzip for JSON, JavaScript, CSS, and SVG; do not recompress JPEG/PNG/WebP/PDF.
- Cache immutable public images at the CDN. Never public-cache authenticated catalogue pricing, customer, cart, order, invoice, notification, or administrative responses.
- Preserve `Authorization`, `Vary`, `ETag`, `Cache-Control`, `X-Request-ID`, and `X-Correlation-ID`. Do not normalize distinct query strings into one cache entry.
- Purge only changed public media/catalogue keys. Test guest and at least two authenticated pricing scopes after every CDN rule change.

## MySQL/MariaDB and slow-query logging

- Confirm the actual engine/version, buffer-pool size, HPOS state, table sizes, and existing indexes before changing schema or server settings.
- Enable the slow-query log temporarily in staging (or through the managed-host control panel), with a conservative threshold such as 0.5–1 second. Avoid logging sensitive query values longer than needed.
- Run `EXPLAIN`/`EXPLAIN ANALYZE` against captured catalogue and administrative queries on a production-like copy. Do not run destructive DDL or unrestricted analysis on production.
- Monitor Action Scheduler tables, failed actions, catalogue-index rebuild progress, database disk growth, and lock waits.

## Metrics and acceptance

The DMS REST middleware emits request/correlation IDs, response size, total application duration, and request SQL-query count. It also fires `dms_api_request_metrics` with route, method, status, duration, query count, and payload bytes for an approved metrics sink. `Server-Timing` is exposed only in debug mode or when the `dms_api_expose_server_timing` filter is explicitly enabled.

Collect at least 30 comparable samples per endpoint after warm-up and report count, error rate, P50, P95, maximum, payload bytes, and SQL-query count. Separate guest and authenticated pricing scopes. The initial targets remain those in the engineering brief; they are not claims of achieved production latency until staging measurements exist.

## Operational rollback

1. Disable new CDN/object-cache rules first while leaving application data intact.
2. Reinstall the previous plugin ZIP if application rollback is required; do not drop the new rebuildable index tables during an emergency rollback.
3. Keep the schema version and data for forward recovery. The previous plugin ignores the additive tables.
4. Clear only LPCO/versioned catalogue keys, gracefully reload PHP-FPM if required, and rerun health, authentication, pricing, and order smoke tests.

