<?php
/**
 * Standalone regression tests for missing and blank JWT secrets.
 * Run with: php tests/test-jwt-secret-fail-closed-cli.php
 */

define('ABSPATH', __DIR__ . '/../');

class WP_Error {
    private $code;
    private $message;
    private $data;
    public function __construct($code, $message, $data = array()) { $this->code = $code; $this->message = $message; $this->data = $data; }
    public function get_error_code() { return $this->code; }
    public function get_error_message() { return $this->message; }
    public function get_error_data() { return $this->data; }
}
function is_wp_error($value) { return $value instanceof WP_Error; }

require_once __DIR__ . '/../includes/api/user-logic.php';

$failures = array();
$missing = dms_ecom_get_jwt_secret();
if (!is_wp_error($missing) || $missing->get_error_code() !== 'jwt_auth_bad_config') {
    $failures[] = 'Missing JWT secret must fail closed with jwt_auth_bad_config.';
}

define('JWT_AUTH_SECRET_KEY', " \t\n ");
$blank = dms_ecom_get_jwt_secret();
if (!is_wp_error($blank) || $blank->get_error_code() !== 'jwt_auth_bad_config') {
    $failures[] = 'Blank JWT secret must fail closed with jwt_auth_bad_config.';
}

if (!empty($failures)) {
    foreach ($failures as $failure) fwrite(STDERR, "FAIL: {$failure}\n");
    exit(1);
}

echo "PASS: missing and blank JWT secrets fail closed\n";
exit(0);
