<?php
/**
 * Isolated regression checks for the rebuildable catalogue read model.
 */

if (!defined('ABSPATH')) {
    define('ABSPATH', __DIR__ . '/fixtures/');
}

$root = dirname(__DIR__);
$model_file = $root . '/includes/modules/catalog/class-dms-catalog-read-model.php';
$migration_file = $root . '/includes/core/database/class-dms-database-migrator.php';
$catalog_file = $root . '/includes/api/catalog-logic.php';

require_once $model_file;

$normalized = DMS_Catalog_Read_Model::normalize_search_text('  إختِبارُ الهُويّة SKU-123  ');
if ($normalized !== 'اختبار الهويه sku 123') {
    fwrite(STDERR, "FAIL: Arabic search normalization: {$normalized}\n");
    exit(1);
}

$migration = file_get_contents($migration_file);
foreach (array(
    'dms_catalog_index',
    'dms_catalog_terms',
    'dms_catalog_search',
    'dms_catalog_identifiers',
    'dms_catalog_changes',
    'KEY visible_stock_order',
    'KEY identifier_lookup',
) as $required_schema_fragment) {
    if (strpos((string) $migration, $required_schema_fragment) === false) {
        fwrite(STDERR, "FAIL: missing migration fragment {$required_schema_fragment}\n");
        exit(1);
    }
}

$catalog = file_get_contents($catalog_file);
$home_start = strpos((string) $catalog, 'function dms_home_by_category');
$home_end = strpos((string) $catalog, "if (!function_exists('dms_ecom_brand_image_meta_keys'))", $home_start);
$home_source = substr((string) $catalog, $home_start, $home_end - $home_start);
if (strpos($home_source, "set_param('per_page', -1)") !== false) {
    fwrite(STDERR, "FAIL: home-by-category still requests the complete catalogue\n");
    exit(1);
}
if (strpos($home_source, '$force_refresh =') === false || strpos($home_source, '$per_category') === false) {
    fwrite(STDERR, "FAIL: home-by-category limit/refresh guard is missing\n");
    exit(1);
}

if (strpos((string) $catalog, '$needs_php_pagination') === false
    || strpos((string) $catalog, '$products = array_slice($products, ($page - 1) * $per_page, $per_page);') === false
    || strpos((string) $catalog, "'total' => \$matching_total") === false) {
    fwrite(STDERR, "FAIL: post-filter pagination guard is missing\n");
    exit(1);
}

fwrite(STDOUT, "PASS: catalogue read-model schema, normalization, bounded home query, and pagination guard\n");
