<?php
// Isolated storage simulation. Real database concurrency is covered by the staging integration test.
define('ABSPATH', __DIR__);
define('DB_NAME', 'unit_test');
define('ARRAY_A', 'ARRAY_A');
class WP_REST_Request {
    private $body;
    public function __construct($body) { $this->body = $body; }
    public function get_json_params() { return $this->body; }
}
class WP_Error {
    public $code;
    public function __construct($code, $message = '', $data = array()) { $this->code = $code; }
}
class WP_REST_Response {
    public $data;
    public function __construct($data, $status) { $this->data = $data; }
}
class Layout_Test_DB {
    public $options = 'wp_options', $termmeta = 'wp_termmeta', $last_error = '';
    public $raw, $meta = array(), $backup;
    public function prepare($sql, ...$args) {
        if (count($args) === 1 && is_array($args[0])) { $args = $args[0]; }
        foreach ($args as $arg) {
            $sql = preg_replace('/%[sd]/', is_int($arg) ? (string) $arg : "'" . $arg . "'", $sql, 1);
        }
        return $sql;
    }
    public function get_var($sql) {
        if (strpos($sql, 'information_schema') !== false) { return 'InnoDB'; }
        if (strpos($sql, 'GET_LOCK') !== false || strpos($sql, 'IS_USED_LOCK') !== false || strpos($sql, 'RELEASE_LOCK') !== false) { return '1'; }
        if (strpos($sql, 'SELECT option_value') !== false) { return $this->raw; }
        throw new RuntimeException('Unexpected query');
    }
    public function query($sql) {
        if ($sql === 'START TRANSACTION') { $this->backup = array($this->raw, $this->meta); }
        if ($sql === 'ROLLBACK') { list($this->raw, $this->meta) = $this->backup; }
        return 1;
    }
    public function insert($table, $data) { $this->raw = $data['option_value']; return 1; }
    public function update($table, $data, $where) { $this->raw = $data['option_value']; return 1; }
    public function get_results($sql, $mode) {
        preg_match('/term_id IN \(([^)]+)\)/', $sql, $match);
        $rows = array();
        foreach (explode(',', $match[1]) as $id) {
            if (isset($this->meta[$id])) { $rows[] = array('term_id' => $id, 'meta_value' => $this->meta[$id]); }
        }
        return $rows;
    }
}
$wpdb = new Layout_Test_DB();
function add_action(...$args) {}
function add_filter(...$args) {}
function wp_cache_delete(...$args) {}
function sanitize_text_field($v) { return $v; }
function wp_generate_uuid4() { return uniqid('test-'); }
function current_time($format) { return 'test-time'; }
function maybe_serialize($v) { return serialize($v); }
function maybe_unserialize($v) { return unserialize($v); }
function taxonomy_exists($taxonomy) { return in_array($taxonomy, array('product_cat', 'product_brand'), true); }
function is_wp_error($v) { return $v instanceof WP_Error; }
function absint($v) { return abs((int) $v); }
function update_term_meta($id, $key, $value) {
    if (!empty($GLOBALS['fail_meta'])) { return false; }
    $GLOBALS['wpdb']->meta[$id] = (string) $value;
    return true;
}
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
$wpdb->raw = serialize(array('categories' => array(1, 2), 'brands' => array(2001, 2002),
    'hidden_brands' => array(2002), 'featured_products' => array(71), 'latest_mode' => 'manual'));
$revision = lpco_layout_storage_snapshot(LPCO_APP_LAYOUT_CONFIG_OPTION)['revision'];
$queries = array();
$result = dms_admin_save_term_ordering(new WP_REST_Request(array('scope' => 'categories', 'ids' => array(2, 1), 'storage_revision' => $revision)));
check_order($result instanceof WP_REST_Response, 'Category save failed');
$stored = unserialize($wpdb->raw);
check_order($stored['categories'] === array(2, 1), 'Category order not saved');
check_order($stored['brands'] === array(2001, 2002) && $stored['featured_products'] === array(71), 'Unrelated settings changed');
check_order(!in_array('product_brand', $queries, true), 'Category save queried brands');
$stale = dms_admin_save_term_ordering(new WP_REST_Request(array('scope' => 'brands', 'ids' => array(2002, 2001), 'storage_revision' => $revision)));
check_order($stale instanceof WP_Error && $stale->code === 'layout_conflict', 'Stale write accepted');
$revision = lpco_layout_storage_snapshot(LPCO_APP_LAYOUT_CONFIG_OPTION)['revision'];
$queries = array();
$flushes_before = $GLOBALS['catalog_flushes'] ?? 0;
function lpco_dms_clear_catalog_cache($reason, $product) {
    $GLOBALS['catalog_flushes'] = ($GLOBALS['catalog_flushes'] ?? 0) + 1;
}
$result = dms_admin_save_term_ordering(new WP_REST_Request(array('scope' => 'brands', 'ids' => array(2002, 2001), 'storage_revision' => $revision)));
$stored = unserialize($wpdb->raw);
check_order($result instanceof WP_REST_Response && $stored['brands'] === array(2002, 2001), 'Brand save failed');
check_order($stored['categories'] === array(2, 1) && $stored['hidden_brands'] === array(2002), 'Brand save changed unrelated settings');
check_order(($GLOBALS['catalog_flushes'] ?? 0) === $flushes_before, 'Brand save flushed the product catalog');
check_order(!in_array('product_cat', $queries, true), 'Brand save queried categories');
$before = $wpdb->raw; $meta = $wpdb->meta;
$revision = lpco_layout_storage_snapshot(LPCO_APP_LAYOUT_CONFIG_OPTION)['revision'];
foreach (array(array('scope' => 'brands', 'ids' => array(1)), array('scope' => 'unknown', 'ids' => array(1)),
    array('scope' => 'categories', 'ids' => array(1))) as $body) {
    $result = dms_admin_save_term_ordering(new WP_REST_Request($body));
    check_order($result instanceof WP_Error && $wpdb->raw === $before, 'Invalid or unversioned save accepted');
}
$fail_meta = true;
$result = dms_admin_save_term_ordering(new WP_REST_Request(array('scope' => 'categories', 'ids' => array(1, 2), 'storage_revision' => $revision)));
check_order($result instanceof WP_Error && $wpdb->raw === $before && $wpdb->meta === $meta, 'Failed write was not rolled back');
$fail_meta = false;
$result = dms_admin_save_term_ordering(new WP_REST_Request(array('scope' => 'categories', 'ids' => range(1500, 1), 'storage_revision' => $revision)));
check_order($result instanceof WP_REST_Response && count(unserialize($wpdb->raw)['categories']) === 1500, 'Large category save failed');
echo "Scoped term ordering tests passed.\n";