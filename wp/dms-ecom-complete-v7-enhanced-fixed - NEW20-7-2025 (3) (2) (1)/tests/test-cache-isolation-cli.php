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
function remove_filter($hook, $callback, $priority = 10) {}
function sanitize_key($value) { return preg_replace('/[^a-z0-9_\-]/', '', strtolower((string) $value)); }
function sanitize_text_field($value) { return trim(strip_tags((string) $value)); }
function absint($value) { return abs(intval($value)); }
function wp_json_encode($value) { return json_encode($value); }
function wp_cache_get($key, $group = '') { return false; }
function wp_cache_set($key, $value, $group = '', $ttl = 0) { return true; }
function get_option($key, $fallback = false) { return $fallback; }
function update_option($key, $value, $autoload = null) { return true; }
function get_current_user_id() { return 0; }

require_once __DIR__ . '/../includes/api/security-helpers.php';

$request = new WP_REST_Request(array('page' => 1, 'per_page' => 20));
$first_user = lpco_dms_auth_cache_key('products', $request, 10, 'A+_$', 'usd');
$second_user = lpco_dms_auth_cache_key('products', $request, 11, 'A+_$', 'usd');
$other_group = lpco_dms_auth_cache_key('products', $request, 10, 'A', 'usd');
$other_currency = lpco_dms_auth_cache_key('products', $request, 10, 'A+_$', 'syp');
$guest = lpco_dms_guest_cache_key('products', $request);

$failures = array();
if ($first_user === $second_user) $failures[] = 'Different users shared one authenticated cache key.';
if ($first_user === $other_group) $failures[] = 'Different raw price groups collided after sanitization.';
if ($first_user === $other_currency) $failures[] = 'Different currencies shared one cache key.';
if ($first_user === $guest) $failures[] = 'Guest and authenticated cache keys collided.';
if (strpos($first_user, 'user_10_ctx_') === false) $failures[] = 'Authenticated cache key is missing the user scope.';
if (strpos($first_user, '_s2_') === false) $failures[] = 'Cache key is missing the response-schema namespace.';

if (!empty($failures)) {
    foreach ($failures as $failure) fwrite(STDERR, "FAIL: {$failure}\n");
    exit(1);
}
echo "PASS: authenticated cache isolation regression suite\n";
exit(0);
