<?php
// Isolated tests for scoped ordering saves. No WordPress database is used.
define('ABSPATH', __DIR__);
class WP_REST_Request {
    private $body;
    public function __construct($body) { $this->body = $body; }
    public function get_json_params() { return $this->body; }
}
class WP_Error {
    public $code;
    public function __construct($code, $message, $data) { $this->code = $code; }
}
class WP_REST_Response {
    public $data;
    public function __construct($data, $status) { $this->data = $data; }
}
function add_action(...$args) {}
function add_filter(...$args) {}
function sanitize_text_field($v) { return $v; }
function wp_generate_uuid4() { return 'test-revision'; }
function current_time($format) { return 'test-time'; }
function get_option($key, $default = array()) { return $GLOBALS['stored'] ?? $default; }
function update_option($key, $value, $autoload = false) { $GLOBALS['stored'] = $value; }
function taxonomy_exists($taxonomy) { return in_array($taxonomy, array('product_cat', 'product_brand'), true); }
function is_wp_error($value) { return $value instanceof WP_Error; }
function absint($value) { return abs((int) $value); }
function update_term_meta($id, $key, $value) { $GLOBALS['writes'][] = $id; }
function get_terms($args) {
    $all = $args['taxonomy'] === 'product_cat' ? range(1, 1500) : range(2001, 2010);
    $GLOBALS['queries'][] = $args['taxonomy'];
    return isset($args['include']) ? array_values(array_intersect($all, $args['include'])) : $all;
}
function check_order($condition, $message) {
    if (!$condition) { throw new RuntimeException($message); }
}
require __DIR__ . '/../includes/app-layout-control.php';
require __DIR__ . '/../includes/admin-endpoints.php';
$GLOBALS['stored'] = array('categories' => array(1, 2), 'brands' => array(2001, 2002),
    'hidden_brands' => array(2002), 'featured_products' => array(71), 'latest_mode' => 'manual');
$GLOBALS['writes'] = array();
$GLOBALS['queries'] = array();
$result = dms_admin_save_term_ordering(new WP_REST_Request(array('scope' => 'categories', 'ids' => array(2, 1))));
check_order($result instanceof WP_REST_Response, 'Category save failed');
check_order($stored['categories'] === array(2, 1), 'Category order not saved');
check_order($stored['brands'] === array(2001, 2002) && $stored['featured_products'] === array(71), 'Unrelated settings changed');
check_order(!in_array('product_brand', $queries, true), 'Category save queried brands');
$queries = array();
$result = dms_admin_save_term_ordering(new WP_REST_Request(array('scope' => 'brands', 'ids' => array(2002, 2001))));
check_order($result instanceof WP_REST_Response && $stored['brands'] === array(2002, 2001), 'Brand save failed');
check_order($stored['categories'] === array(2, 1) && $stored['hidden_brands'] === array(2002), 'Brand save changed unrelated settings');
check_order(!in_array('product_cat', $queries, true), 'Brand save queried categories');
$before = $stored;
$result = dms_admin_save_term_ordering(new WP_REST_Request(array('scope' => 'brands', 'ids' => array(1))));
check_order($result instanceof WP_Error && $stored === $before, 'Invalid IDs accepted');
$result = dms_admin_save_term_ordering(new WP_REST_Request(array('scope' => 'unknown', 'ids' => array(1))));
check_order($result instanceof WP_Error && $stored === $before, 'Invalid scope accepted');
$result = dms_admin_save_term_ordering(new WP_REST_Request(array('scope' => 'categories', 'ids' => range(1500, 1))));
check_order($result instanceof WP_REST_Response && count($stored['categories']) === 1500, 'Large category save failed');
echo "Scoped term ordering tests passed.\n";
