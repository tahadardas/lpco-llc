# LPCO 7.1.2 invoice and ordering changes

## Scope

Invoice downloads require the owner or an authorized WooCommerce manager, including the existing warehouse restriction. A URL token alone no longer grants access. Flutter downloads the PDF through its authenticated HTTP client.

Ordering writes require the revision returned by the corresponding GET. The server checks it under a database lock, writes the option and term metadata in a transaction, and verifies the result. Flutter reads the saved data again before reporting success. A stale revision returns HTTP 409. Clients without the revision protocol cannot save ordering until updated.

The new plugin prevents duplicate LPCO activation through the WordPress plugin screens and WP-CLI. If two copies are already marked active, the new copy defers to the other copy and shows an administrative notice. An unmodified legacy plugin invoked directly by custom PHP can still redeclare its global functions. Replace the plugin in its existing directory and keep only one copy active.

## Staging prerequisites

- Use an isolated copy with the target PHP, WordPress, WooCommerce, database engine and authentication configuration.
- The options and term metadata tables must use InnoDB. The database must support named locks and transactions.
- Provision a writable invoice directory outside the web document root and WordPress directories. Set LPCO_PRIVATE_INVOICE_DIR in wp-config.php to its absolute path. Restrict filesystem access to the application account and authorized operators. Do not expose it through a web server alias.
- Block public HTTP access to the legacy uploads/dms-invoices directory before migration. Existing public PDFs remain accessible until the web server blocks access or they are migrated.
- Back up the database, plugin directory, and legacy invoice files. Keep the existing 7.1.1 package and verify the backup can be restored.

## Staging procedure

1. Configure private invoice storage and verify permissions. Keep the existing plugin directory name when replacing its contents. Do not activate a second copy.
2. Install 7.1.2 on staging and check the WordPress and PHP logs. Check that the existing plugin remains active and WooCommerce is active.
3. Run wp lpco invoices protect for a dry run. After reviewing the inventory and backups, run wp lpco invoices protect --confirm on the isolated staging site. The command copies each PDF, verifies SHA-256, and removes only the verified public copy. Resolve any conflict before continuing.
4. Verify that a legacy public URL is inaccessible and that the owner can download an invoice through the authenticated endpoint. Verify another customer and an anonymous visitor are denied. Check authorized manager access and warehouse restrictions.
5. Use the updated Flutter client to save and reopen both ordering screens. Verify conflicting saves return 409, a failed write preserves the previous order, and existing product prices, stock and orders remain unchanged.
6. Verify customer login, invoice emails and normal catalog access using staging fixtures. Test the actual hosting stack and PHP version before considering production.

## Rollback

Take a new backup before rollback. Restore the previous plugin in the same directory and restore the matching database backup only if data recovery is needed. Retain the private PDFs and keep legacy public URLs blocked. Restoring old public PDFs or the old token behavior can expose invoices. Recheck access controls and ordering after rollback.

## Local verification

The development checks used an isolated WordPress and WooCommerce installation with MariaDB and synthetic users, orders and terms. The PHP command line suites, PHP lint, Flutter analysis, Flutter tests, authenticated REST requests, private invoice migration, concurrent database writers, and plugin activation scenarios were exercised. Tests requiring a real device, the target hosting configuration, and actual production data remain pending.

The integration scripts under the plugin tests directory require a local environment, an lpco_review_* database and LPCO_RUN_ISOLATED_TESTS=1. Use a disposable database. The race script additionally requires the documented environment variables in its source.