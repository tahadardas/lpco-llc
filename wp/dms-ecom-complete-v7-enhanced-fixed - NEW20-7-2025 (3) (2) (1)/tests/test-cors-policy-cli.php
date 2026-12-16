<?php
/**
 * Runtime regression checks for the explicit credentialed CORS policy.
 */

define('ABSPATH', __DIR__ . '/');

$GLOBALS['dms_test_settings'] = array(
    'cors_allowed_origins' => array(
        'https://preview.lpco.example:8443/path-is-ignored',
        'https://lpco-llc.com/',
    ),
);
$failures = array();

class WP_REST_Request {}
function add_action() {}
function add_filter() {}
function remove_filter() {}
function wp_parse_url($url) { return parse_url($url); }
function home_url() { return 'https://lpco-llc.com'; }
function site_url() { return 'https://www.lpco-llc.com/wp'; }
function get_option($key, $default = false) {
    return $key === 'dms_app_settings' ? $GLOBALS['dms_test_settings'] : $default;
}
function apply_filters($tag, $value) { return $value; }

function dms_cors_assert($condition, $message) {
    global $failures;
    if (!$condition) {
        $failures[] = $message;
    }
}

$plugin_root = dirname(__DIR__);
require_once $plugin_root . '/includes/api/security-helpers.php';

dms_cors_assert(dms_ecom_cors_origin_from_url('HTTPS://LPCO-LLC.COM:443/path') === 'https://lpco-llc.com', 'Origins must be normalized without paths or default ports.');
dms_cors_assert(dms_ecom_cors_origin_from_url('javascript://lpco-llc.com') === '', 'Non-HTTP schemes must be rejected.');
dms_cors_assert(dms_ecom_cors_origin_from_url("https://lpco-llc.com\r\nX-Test: injected") === '', 'Header injection input must be rejected.');
dms_cors_assert(dms_ecom_is_cors_origin_allowed('https://lpco-llc.com') === true, 'The LPCO production origin must remain allowed.');
dms_cors_assert(dms_ecom_is_cors_origin_allowed('https://www.lpco-llc.com') === true, 'The LPCO www origin must remain allowed.');
dms_cors_assert(dms_ecom_is_cors_origin_allowed('http://localhost:8080') === true, 'The established Flutter Web preview must remain allowed.');
dms_cors_assert(dms_ecom_is_cors_origin_allowed('https://preview.lpco.example:8443') === true, 'An administrator-configured origin must be allowed.');
dms_cors_assert(dms_ecom_is_cors_origin_allowed('https://attacker.example') === false, 'An arbitrary origin must not be reflected.');
dms_cors_assert(dms_ecom_is_cors_origin_allowed('null') === false, 'Opaque null origins must not receive credentialed CORS access.');

$source = file_get_contents($plugin_root . '/includes/api/security-helpers.php');
dms_cors_assert(strpos($source, "remove_filter('rest_pre_serve_request', 'rest_send_cors_headers')") !== false, 'The unrestricted WordPress REST reflector must be removed.');
dms_cors_assert(strpos($source, "header('Access-Control-Allow-Origin: ' . \$origin)") !== false, 'The approved normalized origin must be returned explicitly.');
dms_cors_assert(strpos($source, "header('Access-Control-Allow-Origin: ' . get_http_origin())") === false, 'The raw request origin must never be reflected directly.');

if (!empty($failures)) {
    fwrite(STDERR, "CORS policy regression failures:\n- " . implode("\n- ", $failures) . "\n");
    exit(1);
}

fwrite(STDOUT, "CORS policy regression checks passed.\n");
