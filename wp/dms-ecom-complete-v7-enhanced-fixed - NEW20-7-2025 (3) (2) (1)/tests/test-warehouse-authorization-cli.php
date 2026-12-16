<?php
/**
 * Runtime and source-level regression checks for warehouse object scope.
 */

define('ABSPATH', __DIR__ . '/');
define('DAY_IN_SECONDS', 86400);

$GLOBALS['dms_test_user_id'] = 77;
$GLOBALS['dms_test_allowed_warehouses'] = array('WH-A');
$GLOBALS['dms_test_orders'] = array();
$failures = array();

class WP_REST_Request {
    private $params;
    public function __construct($params = array()) { $this->params = $params; }
    public function get_param($key) { return $this->params[$key] ?? null; }
}
class WP_Error {
    private $code;
    public function __construct($code) { $this->code = $code; }
    public function get_error_code() { return $this->code; }
}
class WC_Order {
    private $id;
    private $customer_id;
    private $warehouse_codes;
    private $meta = array();
    public function __construct($id, $customer_id, $warehouse_codes) {
        $this->id = $id;
        $this->customer_id = $customer_id;
        $this->warehouse_codes = $warehouse_codes;
    }
    public function get_id() { return $this->id; }
    public function get_customer_id() { return $this->customer_id; }
    public function get_warehouse_codes() { return $this->warehouse_codes; }
    public function get_meta($key) { return $this->meta[$key] ?? ''; }
    public function update_meta_data($key, $value) { $this->meta[$key] = $value; }
    public function save_meta_data() {}
}

function add_action() {}
function add_filter() {}
function get_current_user_id() { return $GLOBALS['dms_test_user_id']; }
function current_user_can($capability) {
    return in_array($capability, array('manage_woocommerce', 'manage_options'), true);
}
function apply_filters($tag, $value) {
    if ($tag === 'dms_admin_allowed_warehouses_for_user') {
        return $GLOBALS['dms_test_allowed_warehouses'];
    }
    return $value;
}
function sanitize_text_field($value) { return trim((string) $value); }
function wc_get_order($order_id) { return $GLOBALS['dms_test_orders'][$order_id] ?? false; }
function is_wp_error($value) { return $value instanceof WP_Error; }
function dms_ecom_get_order_warehouse_payload($order) {
    $codes = $order->get_warehouse_codes();
    return array(
        'code' => count($codes) > 1 ? 'mixed' : ($codes[0] ?? ''),
        'codes' => $codes,
    );
}

function dms_warehouse_assert($condition, $message) {
    global $failures;
    if (!$condition) {
        $failures[] = $message;
    }
}

$plugin_root = dirname(__DIR__);
require_once $plugin_root . '/includes/admin-endpoints.php';
require_once $plugin_root . '/includes/invoices.php';

$allowed_order = new WC_Order(1001, 900, array('WH-A'));
$forbidden_order = new WC_Order(1002, 901, array('WH-B'));
$owner_order = new WC_Order(1003, 77, array('WH-B'));
$GLOBALS['dms_test_orders'] = array(
    1001 => $allowed_order,
    1002 => $forbidden_order,
    1003 => $owner_order,
);

dms_warehouse_assert(dms_admin_order_matches_warehouse($allowed_order, '') === true, 'Allowed warehouse order must remain visible.');
dms_warehouse_assert(dms_admin_order_matches_warehouse($forbidden_order, '') === false, 'Foreign warehouse order must be denied.');
dms_warehouse_assert(dms_invoice_manager_can_access_order($allowed_order) === true, 'Manager must retain invoice access inside the assigned warehouse.');
dms_warehouse_assert(dms_invoice_manager_can_access_order($forbidden_order) === false, 'Manager must not access an invoice outside the assigned warehouse.');

$manager_denied = dms_invoice_permission(new WP_REST_Request(array('order_id' => 1002)));
dms_warehouse_assert($manager_denied instanceof WP_Error && $manager_denied->get_error_code() === 'forbidden', 'Invoice REST permission must deny a manager outside warehouse scope.');
$owner_allowed = dms_invoice_permission(new WP_REST_Request(array('order_id' => 1003)));
dms_warehouse_assert($owner_allowed === true, 'The customer must retain access to their own invoice.');

$scoped_key = dms_admin_stats_cache_key(array('WH-A'));
$GLOBALS['dms_test_user_id'] = 78;
$other_scoped_key = dms_admin_stats_cache_key(array('WH-A'));
dms_warehouse_assert($scoped_key !== 'dms_admin_stats_cache', 'Scoped statistics must not use the unrestricted cache key.');
dms_warehouse_assert($scoped_key !== $other_scoped_key, 'Scoped statistics cache must be isolated per staff account.');

$scoped_args = dms_admin_stats_scoped_query_args(array('status' => array('pending')), array('WH-A'));
dms_warehouse_assert(!empty($scoped_args['meta_query']), 'Scoped statistics queries must contain warehouse metadata constraints.');

$invoice_source = file_get_contents($plugin_root . '/includes/invoices.php');
dms_warehouse_assert(strpos($invoice_source, "dms_admin_order_query_warehouse_meta('', \$allowed_warehouses)") !== false, 'The App Orders admin page must query only assigned warehouses.');
dms_warehouse_assert(strpos($invoice_source, '!dms_invoice_manager_can_access_order($order)') !== false, 'The direct admin invoice handler must check object-level warehouse access.');

if (!empty($failures)) {
    fwrite(STDERR, "Warehouse authorization regression failures:\n- " . implode("\n- ", $failures) . "\n");
    exit(1);
}

fwrite(STDOUT, "Warehouse authorization regression checks passed.\n");
