<?php
/**
 * Source-level regression guards for bounded administrative order queries.
 */

$root = dirname(__DIR__);
$path = $root . '/includes/admin-endpoints.php';
$source = file_get_contents($path);
$failures = array();

function dms_admin_query_assert($condition, $message) {
    global $failures;
    if (!$condition) {
        $failures[] = $message;
    }
}

function dms_admin_query_section($source, $start, $end) {
    $start_pos = strpos($source, $start);
    if ($start_pos === false) {
        return '';
    }
    $end_pos = strpos($source, $end, $start_pos + strlen($start));
    return $end_pos === false
        ? substr($source, $start_pos)
        : substr($source, $start_pos, $end_pos - $start_pos);
}

$list_section = dms_admin_query_section(
    $source,
    "if (!function_exists('dms_admin_get_orders'))",
    "if (!function_exists('dms_admin_order_invoice_url'))"
);
$update_section = dms_admin_query_section(
    $source,
    "if (!function_exists('dms_admin_update_order_status'))",
    "if (!function_exists('dms_admin_user_payload'))"
);

dms_admin_query_assert($source !== false, 'admin-endpoints.php could not be read.');
dms_admin_query_assert($list_section !== '', 'Order-list implementation was not found.');
dms_admin_query_assert(strpos($list_section, "'limit' => 500") === false, 'Order listing must not load 500 order objects for manual filtering.');
dms_admin_query_assert(strpos($list_section, 'wc_order_search($search)') !== false, 'Order search must use the WooCommerce data-store search.');
dms_admin_query_assert(strpos($list_section, "'paginate' => true") !== false, 'Order query must paginate in the data store.');
dms_admin_query_assert(strpos($list_section, "['meta_query']") !== false, 'Warehouse restrictions must be attached to the order query.');
dms_admin_query_assert(strpos($list_section, 'array_slice(') === false, 'Order pagination must not happen in PHP.');
dms_admin_query_assert(strpos($update_section, 'dms_admin_order_matches_warehouse') !== false, 'Order updates must enforce warehouse scope.');
dms_admin_query_assert(strpos($update_section, "current_user_can('edit_shop_order'") !== false, 'Order updates must enforce an order-edit capability.');

if (!empty($failures)) {
    fwrite(STDERR, "Admin order query regression failures:\n- " . implode("\n- ", $failures) . "\n");
    exit(1);
}

fwrite(STDOUT, "Admin order query regression checks passed.\n");

