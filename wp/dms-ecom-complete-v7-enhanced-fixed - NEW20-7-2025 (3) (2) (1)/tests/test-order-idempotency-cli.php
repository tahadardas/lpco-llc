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
function maybe_serialize($value) { return serialize($value); }
function wp_cache_delete($key, $group = '') { return true; }

class MockWpdb {
    public $options = 'wp_options';
    public function prepare($query, ...$args) { return array('query' => $query, 'args' => $args); }
    public function query($prepared) {
        global $mock_options;
        if (!is_array($prepared) || stripos($prepared['query'] ?? '', 'UPDATE ') !== 0) return false;
        list($replacement, $name, $expected) = $prepared['args'];
        if (!array_key_exists($name, $mock_options) || maybe_serialize($mock_options[$name]) !== $expected) return 0;
        $mock_options[$name] = unserialize($replacement);
        return 1;
    }
}
$wpdb = new MockWpdb();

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

$lease_fingerprint = DMS_Order_Idempotency_Store::fingerprint(20, $params);
$lease_claim = DMS_Order_Idempotency_Store::claim(20, 'lease-order-uuid', $lease_fingerprint);
expect_true(($lease_claim['record']['status'] ?? '') === 'PROCESSING', 'New reservation must enter PROCESSING state.');
expect_true(($lease_claim['fencing_token'] ?? 0) === 1, 'First reservation must receive fencing token 1.');
$heartbeat = DMS_Order_Idempotency_Store::heartbeat($lease_claim);
expect_true(is_array($heartbeat) && ($heartbeat['record']['lease_expires_at'] ?? 0) > ($lease_claim['record']['lease_expires_at'] ?? 0), 'Heartbeat must conditionally extend the owned lease.');

$mock_options[$heartbeat['option_name']]['lease_expires_at'] = time() - 1;
$mock_options[$heartbeat['option_name']]['updated_at'] = time() - 400;
$takeover = DMS_Order_Idempotency_Store::claim(20, 'lease-order-uuid', $lease_fingerprint);
expect_true(!is_wp_error($takeover) && ($takeover['fencing_token'] ?? 0) === 2, 'Expired lease must be reclaimed with a higher fencing token.');
expect_true(DMS_Order_Idempotency_Store::heartbeat($heartbeat) === false, 'Stale worker must be fenced out after lease takeover.');
expect_true(DMS_Order_Idempotency_Store::release($takeover) === true, 'Owned failed attempt must become retryable atomically.');
expect_true(($mock_options[$takeover['option_name']]['status'] ?? '') === 'FAILED_RETRYABLE', 'Released reservation must retain FAILED_RETRYABLE recovery state.');

$retry_claim = DMS_Order_Idempotency_Store::claim(20, 'lease-order-uuid', $lease_fingerprint);
expect_true(!is_wp_error($retry_claim) && ($retry_claim['fencing_token'] ?? 0) === 3, 'Retryable reservation must be atomically reclaimed with the next fence.');
$persisted_claim = DMS_Order_Idempotency_Store::order_persisted($retry_claim, 7001);
expect_true(is_array($persisted_claim) && ($persisted_claim['record']['status'] ?? '') === 'ORDER_PERSISTED', 'Saved order must be durably marked before completion.');
$mock_options[$persisted_claim['option_name']]['lease_expires_at'] = time() - 1;
$crash_replay = DMS_Order_Idempotency_Store::claim(20, 'lease-order-uuid', $lease_fingerprint);
expect_true(!is_wp_error($crash_replay) && ($crash_replay['state'] ?? '') === 'order_persisted' && ($crash_replay['order_id'] ?? 0) === 7001, 'Crash recovery must expose the persisted order without creating another one.');
expect_true(DMS_Order_Idempotency_Store::complete($crash_replay, 7001) === true, 'Persisted order recovery must transition atomically to COMPLETED.');
$completed_replay = DMS_Order_Idempotency_Store::claim(20, 'lease-order-uuid', $lease_fingerprint);
expect_true(!is_wp_error($completed_replay) && ($completed_replay['state'] ?? '') === 'completed', 'Completed recovery must replay the original order permanently.');

$terminal_fingerprint = DMS_Order_Idempotency_Store::fingerprint(21, $params);
$terminal_claim = DMS_Order_Idempotency_Store::claim(21, 'terminal-order-uuid', $terminal_fingerprint);
expect_true(DMS_Order_Idempotency_Store::fail_terminal($terminal_claim, 'business_rejected') === true, 'Owned terminal failure must be recorded atomically.');
$terminal_retry = DMS_Order_Idempotency_Store::claim(21, 'terminal-order-uuid', $terminal_fingerprint);
expect_true(is_wp_error($terminal_retry) && $terminal_retry->get_error_code() === 'idempotency_failed_terminal', 'Terminal reservation must never be reclaimed as a new order.');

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
$heartbeat_position = strpos((string) $order_source, 'DMS_Order_Idempotency_Store::heartbeat( $claim )');
$save_position = strpos((string) $order_source, '$order->save();');
$persisted_position = strpos((string) $order_source, 'DMS_Order_Idempotency_Store::order_persisted( $claim, $order->get_id() )');
expect_true($heartbeat_position !== false && $save_position !== false && $heartbeat_position < $save_position, 'Lease ownership must be renewed immediately before order persistence.');
expect_true($persisted_position !== false && $save_position < $persisted_position, 'Saved order must enter ORDER_PERSISTED before completion.');

if (!empty($failures)) {
    foreach ($failures as $failure) fwrite(STDERR, "FAIL: {$failure}\n");
    exit(1);
}
echo "PASS: atomic idempotency regression suite\n";
exit(0);
