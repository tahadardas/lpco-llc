<?php
/**
 * Versioned, repeatable database migrations for LPCO read models.
 */

if (!defined('ABSPATH')) {
    exit;
}

final class DMS_Database_Migrator {
    const SCHEMA_VERSION = '1.1.0';
    const VERSION_OPTION = 'dms_ecom_schema_version';

    /**
     * Register activation and safe upgrade checks.
     *
     * @param string $plugin_file Main plugin file.
     */
    public static function register($plugin_file) {
        register_activation_hook($plugin_file, array(__CLASS__, 'migrate'));
        add_action('plugins_loaded', array(__CLASS__, 'maybe_migrate'), 5);
    }

    public static function maybe_migrate() {
        $installed = (string) get_option(self::VERSION_OPTION, '0');
        if (version_compare($installed, self::SCHEMA_VERSION, '<')) {
            self::migrate();
        }
    }

    /**
     * Create/upgrade rebuildable catalogue tables. No source data is deleted.
     */
    public static function migrate() {
        global $wpdb;

        if (!isset($wpdb) || !is_object($wpdb)) {
            return false;
        }

        require_once ABSPATH . 'wp-admin/includes/upgrade.php';
        $charset_collate = $wpdb->get_charset_collate();
        $index_table = $wpdb->prefix . 'dms_catalog_index';
        $terms_table = $wpdb->prefix . 'dms_catalog_terms';
        $search_table = $wpdb->prefix . 'dms_catalog_search';
        $identifiers_table = $wpdb->prefix . 'dms_catalog_identifiers';
        $changes_table = $wpdb->prefix . 'dms_catalog_changes';

        dbDelta("CREATE TABLE {$index_table} (
            product_id bigint(20) unsigned NOT NULL,
            visible tinyint(1) unsigned NOT NULL DEFAULT 1,
            stock_status varchar(20) NOT NULL DEFAULT 'instock',
            sort_order bigint(20) NOT NULL DEFAULT 1000000,
            modified_gmt datetime NOT NULL,
            revision bigint(20) unsigned NOT NULL DEFAULT 0,
            PRIMARY KEY  (product_id),
            KEY visible_stock_order (visible, stock_status, sort_order),
            KEY revision (revision)
        ) {$charset_collate};");

        dbDelta("CREATE TABLE {$terms_table} (
            product_id bigint(20) unsigned NOT NULL,
            taxonomy varchar(32) NOT NULL,
            term_id bigint(20) unsigned NOT NULL,
            PRIMARY KEY  (product_id, taxonomy, term_id),
            KEY term_lookup (taxonomy, term_id, product_id)
        ) {$charset_collate};");

        dbDelta("CREATE TABLE {$search_table} (
            product_id bigint(20) unsigned NOT NULL,
            sku varchar(191) NOT NULL DEFAULT '',
            barcode varchar(191) NOT NULL DEFAULT '',
            search_text text NOT NULL,
            search_normalized text NOT NULL,
            modified_gmt datetime NOT NULL,
            PRIMARY KEY  (product_id),
            KEY sku (sku),
            KEY barcode (barcode)
        ) {$charset_collate};");

        dbDelta("CREATE TABLE {$identifiers_table} (
            product_id bigint(20) unsigned NOT NULL,
            identifier_type varchar(24) NOT NULL,
            identifier_value varchar(191) NOT NULL,
            PRIMARY KEY  (product_id, identifier_type, identifier_value),
            KEY identifier_lookup (identifier_value, identifier_type, product_id)
        ) {$charset_collate};");

        dbDelta("CREATE TABLE {$changes_table} (
            revision bigint(20) unsigned NOT NULL AUTO_INCREMENT,
            product_id bigint(20) unsigned NOT NULL,
            operation varchar(12) NOT NULL DEFAULT 'upsert',
            changed_gmt datetime NOT NULL,
            PRIMARY KEY  (revision),
            KEY product_revision (product_id, revision)
        ) {$charset_collate};");

        update_option(self::VERSION_OPTION, self::SCHEMA_VERSION, false);

        if (get_option('dms_catalog_index_ready', null) === null) {
            update_option('dms_catalog_index_ready', 0, false);
            update_option('dms_catalog_index_rebuild_cursor', 0, false);
            update_option('dms_catalog_index_rebuild_status', 'pending', false);
        }

        if (class_exists('DMS_Catalog_Read_Model')) {
            DMS_Catalog_Read_Model::schedule_rebuild(0);
        }

        return true;
    }
}
