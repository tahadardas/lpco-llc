<?php
/**
 * Standalone regression tests for authenticated catalogue cache isolation.
 * Run with: php tests/test-cache-isolation-cli.php
 */

define('ABSPATH', __DIR__ . '/../');

class WP_REST_Request {
    private $params;
    public function __construct($params = array()) { $this->params = $params; }
    public function get_params() { return $this->params; }
    public function get_param($key) { return $this->params[$key] ?? null; }
    public function get_route() { return '/dms/v1/products'; }
    public function get_header($key) { return ''; }
}
class WP_HTTP_Response { public function header($key, $value) {} }
function add_action($hook, $callback, $priority = 10, $args = 1) {}
function add_filter($hook, $callback, $priority = 10, $args = 1) {}
function sanitize_key($value) { return preg_replace('/[^a-z0-9_\-]/', '', strtolower((string) $value)); }
function sanitize_text_field($value) { return trim(strip_tags((string) $value)); }
function absint($value) { return abs(intval($value)); }
function wp_json_encode($value) { return json_encode($value); }
function wp_cache_get($key, $group = '') { return false; }
function wp_cache_set($key, $value, $group = '', $ttl = 0) { return true; }
function get_option($key, $fallback = false) { return $fallback; }
function update_option($key, $value, $autoload = null) { return true; }
function get_current_user_id() { return 0; }
// Accounts 10 and 11 are equivalent customers, 1 is a shop manager.
function get_userdata($id) { return (object) array('ID' => $id, 'roles' => array(1 === $id ? 'shop_manager' : 'customer')); }
function user_can($user, $capability) { return 1 === $user->ID; }
function get_user_meta($id, $key, $single = false) { return ''; }

require_once __DIR__ . '/../includes/api/security-helpers.php';

$request = new WP_REST_Request(array('page' => 1, 'per_page' => 20));
$first_user = lpco_dms_auth_cache_key('products', $request, 10, 'A+_$', 'usd');
$second_user = lpco_dms_auth_cache_key('products', $request, 11, 'A+_$', 'usd');
$other_group = lpco_dms_auth_cache_key('products', $request, 10, 'A', 'usd');
$other_currency = lpco_dms_auth_cache_key('products', $request, 10, 'A+_$', 'syp');
$guest = lpco_dms_guest_cache_key('products', $request);

$failures = array();
$manager = lpco_dms_auth_cache_key('products', $request, 1, 'A+_$', 'usd');
$orders_first = lpco_dms_auth_cache_key('orders', $request, 10, 'A+_$', 'usd');
$orders_second = lpco_dms_auth_cache_key('orders', $request, 11, 'A+_$', 'usd');
if ($first_user !== $second_user) $failures[] = 'Equivalent accounts did not share the product list.';
if ($first_user === $manager) $failures[] = 'A shop manager shared the customer product list.';
if ($orders_first === $orders_second) $failures[] = 'Different users shared a private cache key.';
if ($first_user === $other_group) $failures[] = 'Different raw price groups collided after sanitization.';
if ($first_user === $other_currency) $failures[] = 'Different currencies shared one cache key.';
if ($first_user === $guest) $failures[] = 'Guest and authenticated cache keys collided.';
if (strpos($orders_first, 'user_10_ctx_') === false) $failures[] = 'Authenticated cache key is missing the user scope.';
if (strpos($first_user, '_shared_') === false) $failures[] = 'Shared product list would not get the longer lifetime.';
if (strpos($guest, '_guest_') === false) $failures[] = 'Guest cache key is missing the guest scope.';

if (!empty($failures)) {
    foreach ($failures as $failure) fwrite(STDERR, "FAIL: {$failure}\n");
    exit(1);
}
echo "PASS: authenticated cache isolation regression suite\n";
exit(0);
