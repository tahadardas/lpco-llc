<?php
/**
 * Standalone regression tests for atomic idempotency state transitions.
 * Run with: php tests/test-order-idempotency-cli.php
 */

define('ABSPATH', __DIR__ . '/../');
$mock_options = array();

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
function absint($value) { return abs(intval($value)); }
function wp_json_encode($value) { return json_encode($value); }
function wp_generate_uuid4() { return 'token-' . bin2hex(random_bytes(8)); }
function add_option($name, $value, $deprecated = '', $autoload = null) { global $mock_options; if (array_key_exists($name, $mock_options)) return false; $mock_options[$name] = $value; return true; }
function get_option($name, $fallback = false) { global $mock_options; return $mock_options[$name] ?? $fallback; }
function update_option($name, $value, $autoload = null) { global $mock_options; $changed = !array_key_exists($name, $mock_options) || $mock_options[$name] !== $value; $mock_options[$name] = $value; return $changed; }

require_once __DIR__ . '/../includes/modules/orders/class-dms-order-idempotency-store.php';

$failures = array();
function expect_true($condition, $message) { global $failures; if (!$condition) $failures[] = $message; }

$params = array(
    'currency' => 'usd',
    'payment_method' => 'cod',
    'line_items' => array(array('product_id' => 10, 'variation_id' => 0, 'quantity' => 2, 'unit_type' => 'piece')),
);
$fingerprint = DMS_Order_Idempotency_Store::fingerprint(7, $params);
$first = DMS_Order_Idempotency_Store::claim(7, 'order-uuid-123', $fingerprint);
expect_true(!is_wp_error($first) && ($first['state'] ?? '') === 'claimed', 'First caller must atomically acquire the reservation.');

$parallel = DMS_Order_Idempotency_Store::claim(7, 'order-uuid-123', $fingerprint);
expect_true(is_wp_error($parallel) && $parallel->get_error_code() === 'order_request_in_progress', 'Parallel caller must not acquire the same reservation.');

$completed = DMS_Order_Idempotency_Store::complete($first, 5001);
expect_true($completed === true, 'Reservation must transition to completed.');

$replay = DMS_Order_Idempotency_Store::claim(7, 'order-uuid-123', $fingerprint);
expect_true(!is_wp_error($replay) && ($replay['state'] ?? '') === 'completed', 'Replay must resolve to the original completed order.');
expect_true(($replay['order_id'] ?? 0) === 5001, 'Replay must retain the original order id.');

$different = $params;
$different['line_items'][0]['quantity'] = 3;
$different_fingerprint = DMS_Order_Idempotency_Store::fingerprint(7, $different);
$misuse = DMS_Order_Idempotency_Store::claim(7, 'order-uuid-123', $different_fingerprint);
expect_true(is_wp_error($misuse) && $misuse->get_error_code() === 'idempotency_key_reused', 'Same key with a different payload must be rejected.');

$other_customer = DMS_Order_Idempotency_Store::claim(8, 'order-uuid-123', DMS_Order_Idempotency_Store::fingerprint(8, $params));
expect_true(!is_wp_error($other_customer) && ($other_customer['state'] ?? '') === 'claimed', 'Reservations must be customer-scoped.');

$business_params = array(
    'currency' => 'usd',
    'payment_method' => 'cod',
    'customer_note' => 'Deliver after noon',
    'billing' => array('first_name' => 'Tuka', 'company' => 'Tuka Library', 'address_1' => 'Street 1', 'city' => 'Damascus'),
    'shipping' => array('first_name' => 'Tuka', 'address_1' => 'Warehouse 2', 'city' => 'Damascus'),
    'meta_data' => array(
        array('key' => 'dms_price_group', 'value' => 'wholesale'),
        array('key' => 'order_phone', 'value' => '0110000000'),
    ),
    'line_items' => array(array(
        'product_id' => 10,
        'variation_id' => 11,
        'quantity' => 2,
        'unit_type' => 'package',
        'unit_price' => 15.0,
        'attributes' => array('size' => 'large', 'color' => 'blue'),
    )),
);
$business_fingerprint = DMS_Order_Idempotency_Store::fingerprint(7, $business_params);

$same_business_params = $business_params;
$same_business_params['line_items'][0]['attributes'] = array('color' => 'blue', 'size' => 'large');
$same_business_params['line_items'][0]['unit_price'] = '15.000000';
expect_true(
    DMS_Order_Idempotency_Store::fingerprint(7, $same_business_params) === $business_fingerprint,
    'Canonical fingerprint must ignore associative key order and equivalent numeric formatting.'
);

foreach (array(
    'billing address' => function ($payload) { $payload['billing']['address_1'] = 'Street 2'; return $payload; },
    'shipping address' => function ($payload) { $payload['shipping']['address_1'] = 'Warehouse 3'; return $payload; },
    'customer note' => function ($payload) { $payload['customer_note'] = 'Deliver tomorrow'; return $payload; },
    'variation attributes' => function ($payload) { $payload['line_items'][0]['attributes']['color'] = 'red'; return $payload; },
    'unit price snapshot' => function ($payload) { $payload['line_items'][0]['unit_price'] = 16; return $payload; },
    'commercial group' => function ($payload) { $payload['meta_data'][0]['value'] = 'vip'; return $payload; },
) as $label => $mutate) {
    expect_true(
        DMS_Order_Idempotency_Store::fingerprint(7, $mutate($business_params)) !== $business_fingerprint,
        "Fingerprint must bind {$label}."
    );
}

$legacy = DMS_Order_Idempotency_Store::legacy_fingerprint(9, $params);
$legacy_claim = DMS_Order_Idempotency_Store::claim(9, 'legacy-order-uuid', $legacy);
expect_true(!is_wp_error($legacy_claim), 'Legacy reservation fixture must be claimable.');
expect_true(DMS_Order_Idempotency_Store::complete($legacy_claim, 6001) === true, 'Legacy reservation fixture must complete.');
$compatible_replay = DMS_Order_Idempotency_Store::claim(
    9,
    'legacy-order-uuid',
    DMS_Order_Idempotency_Store::fingerprint(9, $params),
    array($legacy)
);
expect_true(!is_wp_error($compatible_replay) && ($compatible_replay['order_id'] ?? 0) === 6001, 'Matching legacy fingerprints must recover the original order safely.');

$order_source = file_get_contents(__DIR__ . '/../includes/modules/orders/class-dms-order-service.php');
$fingerprint_position = strpos((string) $order_source, '$fingerprint        = DMS_Order_Idempotency_Store::fingerprint');
$existing_position = strpos((string) $order_source, '$existing_order = self::find_existing_order');
$mismatch_position = strpos((string) $order_source, 'stored_fingerprint !==');
$replay_position = strpos((string) $order_source, 'return self::response( $existing_order, $order_uuid, true );');
expect_true($fingerprint_position !== false && $existing_position !== false && $fingerprint_position < $existing_position, 'Existing-order lookup must have the incoming fingerprint available.');
expect_true($mismatch_position !== false && $replay_position !== false && $mismatch_position < $replay_position, 'Existing order must be fingerprint-checked before replay response.');

if (!empty($failures)) {
    foreach ($failures as $failure) fwrite(STDERR, "FAIL: {$failure}\n");
    exit(1);
}
echo "PASS: atomic idempotency regression suite\n";
exit(0);
