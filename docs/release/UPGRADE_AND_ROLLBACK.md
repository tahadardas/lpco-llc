# LPCO Commerce 7.1.0 — Upgrade and rollback

## Scope

This release keeps the existing DMS V1 REST contracts and business behavior while adding the V2 catalogue/read-model endpoints, asynchronous notification delivery, stronger session isolation, server-authoritative order validation, and operational metrics.

The database migration is additive. It creates versioned catalogue read-model tables and options; it does not rename, truncate, or delete existing WooCommerce, WordPress, or DMS data.

## Pre-upgrade checklist

1. Use a staging clone with the same WordPress, WooCommerce, PHP, database engine, HPOS mode, Redis/object-cache configuration, and catalogue scale as production.
2. Take a verified database backup and a copy of the currently installed plugin directory.
3. Record the current plugin version, active theme, enabled plugins, cron state, Action Scheduler backlog, PHP/WordPress error logs, and baseline API measurements.
4. Confirm that background processing is functional through Action Scheduler or WP-Cron.
5. Confirm that the Flutter build in use still has V1 fallbacks enabled during the rollout window.

## Staged upgrade

1. Put the staging site behind normal administrative change controls; do not expose debug output to public clients.
2. Upload the installable ZIP and replace the existing LPCO Commerce plugin only after the backup is complete.
3. Activate the plugin. Activation runs the versioned additive schema migration and schedules bounded catalogue read-model rebuilding.
4. Confirm that `/wp-json/dms/v2/health` returns a successful response and that existing V1 authentication, catalogue, order, invoice, warehouse, notification, and administration routes still respond with their established envelopes.
5. Exercise representative price groups, currencies, piece/package units, visibility rules, carts, orders, idempotent retries, warehouse scopes, Firebase tokens, offline synchronization, and account deletion.
6. Observe Action Scheduler/WP-Cron until catalogue rebuild and notification jobs progress without repeated failures.
7. Compare API error rate, P50/P95 latency, response bytes, SQL-query count, PHP errors, database slow queries, and cache hit behavior against the saved baseline. Use `tools/performance/measure-api.ps1` for repeatable HTTP samples.
8. Promote to production only after the staging acceptance criteria are met and a rollback owner is available.

## Rollback

1. Disable new traffic or enter the site's normal maintenance/change window.
2. Deactivate the new plugin version.
3. Restore the previously archived plugin directory or its known-good ZIP and reactivate it.
4. Purge only application/object caches through their supported administration tools; do not manually delete WordPress options or database rows.
5. Verify V1 authentication, catalogue, cart, order, invoice, warehouse, and administration flows.
6. Leave the additive read-model tables in place. The previous plugin ignores them, and retaining them makes rollback non-destructive. Remove them only in a separately reviewed maintenance migration after backups and a retention decision.
7. If data integrity is affected, stop writes and restore the verified database backup according to the site's disaster-recovery procedure.

## Rollout compatibility

- V1 endpoints remain available and the Flutter client keeps V1 fallbacks while the WordPress plugin is rolled out.
- The V2 home bootstrap and incremental catalogue synchronization are opportunistic; failure falls back to existing local/V1 behavior.
- The nominal JWT lifetime remains unchanged. Security hardening uses signature, issuer, audience, session generation, and not-before validation rather than shortening the configured lifetime.
- Redis, OPcache, PHP-FPM, CDN, and database tuning are optional infrastructure changes documented separately in `docs/operations/WORDPRESS_PERFORMANCE.md`; apply them independently with their own measurements and rollback.

## Acceptance evidence required before production

- WordPress/WooCommerce integration job passes in CI or an equivalent disposable staging environment.
- Real HPOS and legacy-order-storage parity is verified if both modes are supported in production.
- API and database performance are measured before and after with identical data and load.
- Live FCM/Action Scheduler delivery, retry, and invalid-token cleanup are verified with test devices.
- Release APK signature certificate matches the currently distributed Android application before publishing an update.
