<?php
/**
 * Standalone regression tests for JWT validation and revocation.
 * Run with: php tests/test-jwt-hardening-cli.php
 */

define('ABSPATH', __DIR__ . '/../');
define('JWT_AUTH_SECRET_KEY', 'lpco-test-secret');

$mock_current_user_id = 0;
$mock_users = array(7 => (object) array('ID' => 7));
$mock_user_meta = array(7 => array('dms_jwt_not_before' => 0));

class WP_Error {
    private $code;
    private $message;
    private $data;
    public function __construct($code, $message, $data = array()) { $this->code = $code; $this->message = $message; $this->data = $data; }
    public function get_error_code() { return $this->code; }
    public function get_error_message() { return $this->message; }
    public function get_error_data() { return $this->data; }
}
class WP_REST_Request {
    private $headers;
    public function __construct($headers = array()) { $this->headers = $headers; }
    public function get_header($name) { foreach ($this->headers as $key => $value) if (strtolower($key) === strtolower($name)) return $value; return ''; }
}
function is_wp_error($value) { return $value instanceof WP_Error; }
function absint($value) { return abs(intval($value)); }
function get_userdata($user_id) { global $mock_users; return $mock_users[$user_id] ?? false; }
function get_user_meta($user_id, $key, $single = false) { global $mock_user_meta; return $mock_user_meta[$user_id][$key] ?? ''; }
function wp_set_current_user($user_id) { global $mock_current_user_id; $mock_current_user_id = absint($user_id); }
function get_current_user_id() { global $mock_current_user_id; return $mock_current_user_id; }
function get_bloginfo($key) { return $key === 'url' ? 'https://lpco-llc.com' : ''; }
function untrailingslashit($value) { return rtrim((string) $value, '/\\'); }
function dms_base64url_decode($data) { $data .= str_repeat('=', (4 - strlen($data) % 4) % 4); $decoded = base64_decode(strtr($data, '-_', '+/'), true); return $decoded === false ? '' : $decoded; }
function dms_get_auth_header($request = null) { return $request instanceof WP_REST_Request ? trim((string) $request->get_header('Authorization')) : ''; }

require_once __DIR__ . '/../includes/api/user-logic.php';

function make_jwt($payload, $secret = JWT_AUTH_SECRET_KEY, $header = null) {
    $header = is_array($header) ? $header : array('typ' => 'JWT', 'alg' => 'HS256');
    $encode = function($value) { return rtrim(strtr(base64_encode(json_encode($value)), '+/', '-_'), '='); };
    $header_part = $encode($header);
    $payload_part = $encode($payload);
    $signature = rtrim(strtr(base64_encode(hash_hmac('sha256', $header_part . '.' . $payload_part, $secret, true)), '+/', '-_'), '=');
    return $header_part . '.' . $payload_part . '.' . $signature;
}
function validate_token($token) { global $mock_current_user_id; $mock_current_user_id = 0; return dms_validate_jwt_request(new WP_REST_Request(array('Authorization' => 'Bearer ' . $token))); }

$failures = array();
function expect_true($condition, $message) { global $failures; if (!$condition) $failures[] = $message; }

$now = time();
$valid_payload = array(
    'iss' => 'https://lpco-llc.com',
    'iat' => $now - 10,
    'exp' => $now + (10 * 365 * 86400),
    'data' => array('user' => array('id' => 7)),
);
$valid = validate_token(make_jwt($valid_payload));
expect_true($valid === true && get_current_user_id() === 7, 'Valid long-lived JWT must bind the expected user.');

$tampered = make_jwt($valid_payload, 'wrong-secret');
expect_true(is_wp_error(validate_token($tampered)), 'Tampered signature must be rejected.');

$missing_alg = make_jwt($valid_payload, JWT_AUTH_SECRET_KEY, array('typ' => 'JWT'));
expect_true(is_wp_error(validate_token($missing_alg)), 'JWT without an explicit HS256 algorithm must be rejected.');

$missing_iat = $valid_payload;
unset($missing_iat['iat']);
expect_true(is_wp_error(validate_token(make_jwt($missing_iat))), 'Missing iat must be rejected.');

$expired = $valid_payload;
$expired['exp'] = $now - 1;
expect_true(is_wp_error(validate_token(make_jwt($expired))), 'Expired token must be rejected.');

$wrong_issuer = $valid_payload;
$wrong_issuer['iss'] = 'https://attacker.example';
expect_true(is_wp_error(validate_token(make_jwt($wrong_issuer))), 'Wrong issuer must be rejected.');

$mock_user_meta[7]['dms_jwt_not_before'] = $now;
expect_true(is_wp_error(validate_token(make_jwt($valid_payload))), 'Token issued before password reset must be revoked.');

if (!empty($failures)) {
    foreach ($failures as $failure) fwrite(STDERR, "FAIL: {$failure}\n");
    exit(1);
}
echo "PASS: JWT hardening regression suite\n";
exit(0);
