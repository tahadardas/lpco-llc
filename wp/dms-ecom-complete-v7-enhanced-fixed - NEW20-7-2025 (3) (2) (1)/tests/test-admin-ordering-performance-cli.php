<?php
/**
 * Source-level regression guards for lightweight brand ordering requests.
 */

$root = dirname(__DIR__);
$path = $root . '/includes/admin-endpoints.php';
$source = file_get_contents($path);
$failures = array();

function dms_admin_ordering_performance_assert($condition, $message) {
    global $failures;
    if (!$condition) {
        $failures[] = $message;
    }
}

function dms_admin_ordering_performance_section($source, $start, $end) {
    $start_pos = strpos($source, $start);
    if ($start_pos === false) {
        return '';
    }
    $end_pos = strpos($source, $end, $start_pos + strlen($start));
    return $end_pos === false
        ? substr($source, $start_pos)
        : substr($source, $start_pos, $end_pos - $start_pos);
}

$section = dms_admin_ordering_performance_section(
    $source,
    "if (!function_exists('dms_admin_get_ordering_config_v2'))",
    "if (!function_exists('dms_admin_save_ordering_config_v2'))"
);

dms_admin_ordering_performance_assert($source !== false, 'admin-endpoints.php could not be read.');
dms_admin_ordering_performance_assert($section !== '', 'Ordering endpoint implementation was not found.');
dms_admin_ordering_performance_assert(strpos($source, "'scope' => array(") !== false, 'Ordering route must declare the scope argument.');
dms_admin_ordering_performance_assert(strpos($section, "get_param('scope')") !== false, 'Ordering endpoint must read the requested scope.');
dms_admin_ordering_performance_assert(strpos($section, "\$scope === 'brands'") !== false, 'Ordering endpoint must support the brands-only scope.');
dms_admin_ordering_performance_assert(
    strpos($section, '$term_only ? array() : dms_admin_ordering_products_v2()') !== false &&
    strpos($section, "array('brands', 'categories')") !== false,
    'Term-only ordering requests must not load the WooCommerce product catalogue.'
);
dms_admin_ordering_performance_assert(
    strpos($section, "dms_admin_ordering_term_list_v2(dms_admin_product_brand_taxonomy_v2())") !== false,
    'Brands-only ordering responses must still include the real brand terms.'
);

if (!empty($failures)) {
    fwrite(STDERR, "Admin ordering performance regression failures:\n- " . implode("\n- ", $failures) . "\n");
    exit(1);
}

fwrite(STDOUT, "Admin ordering performance regression checks passed.\n");
