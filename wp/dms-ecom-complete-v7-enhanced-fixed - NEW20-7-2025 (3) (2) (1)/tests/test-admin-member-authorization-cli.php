<?php
/**
 * Standalone regression tests for member object authorization and business fields.
 * Run with: php tests/test-admin-member-authorization-cli.php
 */

define('ABSPATH', __DIR__ . '/../');

$mock_current_user_id = 10;
$mock_caps = array(
    'manage_woocommerce' => true,
    'manage_options' => false,
    'create_users' => false,
    'edit_user' => array(),
    'delete_user' => array(),
);
$mock_options = array('dms_price_categories' => array('vip', 'retail'));
$mock_force_member_policy_allow = false;
$mock_user_meta = array(
    20 => array(
        'dms_user_group' => 'legacy-group',
        'dms_user_currency' => 'legacy-currency',
        'dms_account_status' => 'legacy-status',
    ),
);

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
function add_action($hook, $callback, $priority = 10, $accepted_args = 1) {}
function apply_filters($hook, $value) {
    global $mock_force_member_policy_allow;
    if ($hook === 'dms_admin_member_action_allowed' && $mock_force_member_policy_allow) {
        return true;
    }
    return $value;
}
function __($value, $domain = null) { return $value; }
function absint($value) { return abs(intval($value)); }
function sanitize_key($value) { return preg_replace('/[^a-z0-9_\-]/', '', strtolower((string) $value)); }
function sanitize_text_field($value) { return trim(strip_tags((string) $value)); }
function get_current_user_id() { global $mock_current_user_id; return $mock_current_user_id; }
function current_user_can($capability, ...$args) {
    global $mock_caps;
    $configured = $mock_caps[$capability] ?? false;
    if (is_array($configured)) {
        return in_array(absint($args[0] ?? 0), $configured, true);
    }
    return (bool) $configured;
}
function get_option($key, $fallback = false) { global $mock_options; return $mock_options[$key] ?? $fallback; }
function get_user_meta($user_id, $key, $single = false) { global $mock_user_meta; return $mock_user_meta[$user_id][$key] ?? ''; }

require_once __DIR__ . '/../includes/admin-endpoints.php';

$failures = array();
function expect_true($condition, $message) { global $failures; if (!$condition) $failures[] = $message; }

$customer = (object) array('ID' => 20, 'roles' => array('customer'));
$administrator = (object) array('ID' => 1, 'roles' => array('administrator'));
$mixed_role = (object) array('ID' => 21, 'roles' => array('customer', 'administrator'));

expect_true(
    dms_admin_authorize_member_action_v2('update', $customer) === true,
    'Existing manage_woocommerce staff must retain customer-management compatibility.'
);
expect_true(
    is_wp_error(dms_admin_authorize_member_action_v2('update', $administrator)),
    'Shop staff must not edit administrator accounts.'
);
expect_true(
    is_wp_error(dms_admin_authorize_member_action_v2('delete', $mixed_role)),
    'A customer role must not mask a protected elevated role.'
);
$mock_force_member_policy_allow = true;
expect_true(
    is_wp_error(dms_admin_authorize_member_action_v2('update', $administrator)),
    'Compatibility filters must not widen access to administrator accounts.'
);
$mock_force_member_policy_allow = false;
expect_true(
    dms_admin_authorize_member_action_v2('create') === true,
    'Existing manage_woocommerce staff must retain member creation compatibility.'
);

$mock_current_user_id = 1;
$mock_caps['manage_options'] = true;
$mock_caps['manage_woocommerce'] = true;
$mock_caps['edit_user'] = array(1);
$mock_caps['delete_user'] = array(1);
expect_true(
    dms_admin_authorize_member_action_v2('update', $administrator) === true,
    'A top-level administrator with native object capability may edit an administrator.'
);

$valid_create = dms_admin_validate_member_business_fields_v2(array(
    'group' => 'vip',
    'currency' => 'USD',
    'account_status' => 'مؤكد',
), 0, true);
expect_true(!is_wp_error($valid_create), 'Configured group, currency, and status must be accepted.');
expect_true(($valid_create['currency'] ?? '') === 'usd', 'Currency must be canonicalized.');

$invalid_group = dms_admin_validate_member_business_fields_v2(array(
    'group' => 'attacker-group',
    'currency' => 'syp',
    'account_status' => 'جديد',
), 0, true);
expect_true(is_wp_error($invalid_group) && $invalid_group->get_error_code() === 'invalid_price_group', 'Unknown price groups must be rejected.');

$invalid_currency = dms_admin_validate_member_business_fields_v2(array('currency' => 'eur'), 20, false);
expect_true(is_wp_error($invalid_currency) && $invalid_currency->get_error_code() === 'invalid_currency', 'Unknown currencies must be rejected.');

$invalid_status = dms_admin_validate_member_business_fields_v2(array('account_status' => 'elevated'), 20, false);
expect_true(is_wp_error($invalid_status) && $invalid_status->get_error_code() === 'invalid_account_status', 'Unknown account states must be rejected.');

$legacy_unchanged = dms_admin_validate_member_business_fields_v2(array(
    'group' => 'legacy-group',
    'currency' => 'legacy-currency',
    'account_status' => 'legacy-status',
), 20, false);
expect_true(!is_wp_error($legacy_unchanged), 'Unchanged legacy commercial values must remain editable without migration.');

$source = file_get_contents(__DIR__ . '/../includes/admin-endpoints.php');
foreach (array('create', 'update', 'delete') as $action) {
    expect_true(
        strpos((string) $source, "dms_admin_authorize_member_action_v2('{$action}'") !== false,
        "The {$action} member callback must enforce object-level authorization."
    );
}

if (!empty($failures)) {
    foreach ($failures as $failure) fwrite(STDERR, "FAIL: {$failure}\n");
    exit(1);
}

echo "PASS: member object authorization and commercial field validation\n";
exit(0);
