<?php
/**
 * Standalone regression tests for server-authoritative pricing.
 * Run with: php tests/test-pricing-service-cli.php
 */

define('ABSPATH', __DIR__ . '/../');

$mock_users = array(7 => (object) array('ID' => 7));
$mock_user_meta = array(7 => array('dms_user_group' => 'vip', 'dms_user_currency' => 'usd'));
$mock_options = array('dms_price_categories' => array('vip', 'retail'));
$mock_product_meta = array(
    100 => array(
        '_dms_prices' => array(
            'default' => array(
                'syp_piece' => 100,
                'usd_piece' => 2,
                'box_unit_name' => 'قطعة',
                'box_pieces_count' => 1,
                'package_unit_name' => 'طرد',
                'package_pieces_count' => 12,
            ),
            'vip' => array('syp_piece' => 80, 'usd_piece' => 1.5, 'usd_pack' => 15),
        ),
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
function absint($value) { return abs(intval($value)); }
function sanitize_text_field($value) { return trim(strip_tags((string) $value)); }
function apply_filters($hook, $value) { return $value; }
function get_userdata($user_id) { global $mock_users; return $mock_users[$user_id] ?? false; }
function get_user_meta($user_id, $key, $single = false) { global $mock_user_meta; return $mock_user_meta[$user_id][$key] ?? ''; }
function get_option($key, $fallback = null) { global $mock_options; return $mock_options[$key] ?? $fallback; }
function get_post_meta($post_id, $key, $single = false) { global $mock_product_meta; return $mock_product_meta[$post_id][$key] ?? ''; }
function wc_get_price_decimals() { return 2; }

class MockProduct {
    private $id;
    private $parent_id;
	public $stock_checks = array();
	public $allow_backorders = false;
    public function __construct($id, $parent_id = 0) { $this->id = $id; $this->parent_id = $parent_id; }
    public function get_parent_id() { return $this->parent_id; }
    public function get_stock_managed_by_id() { return $this->parent_id > 0 ? $this->parent_id : $this->id; }
    public function get_price() { return '99'; }
    public function get_regular_price() { return '99'; }
    public function is_purchasable() { return true; }
    public function is_in_stock() { return true; }
    public function has_enough_stock($quantity) { $this->stock_checks[] = $quantity; return $this->allow_backorders || $quantity <= 50; }
}
$mock_products = array(100 => new MockProduct(100), 101 => new MockProduct(101, 100));
function wc_get_product($product_id) { global $mock_products; return $mock_products[$product_id] ?? false; }

require_once __DIR__ . '/../includes/modules/pricing/class-dms-pricing-service.php';

$failures = array();
function expect_true($condition, $message) { global $failures; if (!$condition) $failures[] = $message; }

$context = DMS_Pricing_Service::get_user_context(7, false);
expect_true(!is_wp_error($context), 'Expected valid authenticated pricing context.');
expect_true(($context['group'] ?? '') === 'vip', 'Stored price group must be authoritative.');
expect_true(($context['currency'] ?? '') === 'usd', 'Stored currency must be authoritative.');

$piece = DMS_Pricing_Service::preflight_order_items(array(array(
    'product_id' => 100,
    'quantity' => 2,
    'unit_type' => 'piece',
    'unit_price' => 1.50,
)), $context);
expect_true(!is_wp_error($piece), 'Matching piece price should pass.');
expect_true(abs(($piece[0]['unit_price'] ?? 0) - 1.50) < 0.001, 'Piece price must come from vip/USD matrix.');
expect_true(($piece[0]['sale_quantity'] ?? 0) === 2, 'Piece sale quantity must remain visible and unchanged.');
expect_true(($piece[0]['base_stock_quantity'] ?? 0) === 2, 'Piece stock quantity must use the base-piece factor.');

$mock_products[100]->stock_checks = array();
$package = DMS_Pricing_Service::preflight_order_items(array(array(
    'product_id' => 100,
    'variation_id' => 101,
    'quantity' => 1,
    'unit_type' => 'box',
    'unit_price' => 15,
)), $context);
expect_true(!is_wp_error($package), 'Package alias should pass.');
expect_true(($package[0]['unit_type'] ?? '') === 'package', 'Package alias must be canonicalized.');
expect_true(($package[0]['unit_pieces'] ?? 0) === 12, 'Package pieces must come from product metadata.');
expect_true(($package[0]['quantity'] ?? 0) === 1, 'Invoice/order quantity must remain the requested package count.');
expect_true(($package[0]['base_stock_quantity'] ?? 0) === 12, 'One package must consume twelve base stock pieces.');
expect_true($mock_products[100]->stock_checks === array(12), 'WooCommerce stock validation must use the variation stock owner and base quantity.');

$insufficient_package = DMS_Pricing_Service::preflight_order_items(array(array(
    'product_id' => 100,
    'variation_id' => 101,
    'quantity' => 5,
    'unit_type' => 'package',
    'unit_price' => 15,
)), $context);
expect_true(is_wp_error($insufficient_package), 'Package stock must fail when converted base quantity is unavailable.');
expect_true((($insufficient_package->get_error_data()['conflicts'][0]['details']['base_stock_quantity'] ?? 0) === 60), 'Stock conflict must report the converted base quantity.');

$aggregated = DMS_Pricing_Service::preflight_order_items(array(
    array('product_id' => 100, 'quantity' => 30, 'unit_type' => 'piece', 'unit_price' => 1.5),
    array('product_id' => 100, 'quantity' => 25, 'unit_type' => 'piece', 'unit_price' => 1.5),
), $context);
expect_true(is_wp_error($aggregated), 'Shared stock must be checked after quantities from duplicate cart lines are aggregated.');
expect_true((($aggregated->get_error_data()['conflicts'][0]['details']['base_stock_quantity'] ?? 0) === 55), 'Duplicate lines must report their combined base stock quantity.');

$variation_aggregate = DMS_Pricing_Service::preflight_order_items(array(
    array('product_id' => 100, 'quantity' => 30, 'unit_type' => 'piece', 'unit_price' => 1.5),
    array('product_id' => 100, 'variation_id' => 101, 'quantity' => 2, 'unit_type' => 'package', 'unit_price' => 15),
), $context);
expect_true(is_wp_error($variation_aggregate), 'Parent and variation lines sharing inventory must be aggregated.');
expect_true((($variation_aggregate->get_error_data()['conflicts'][0]['details']['base_stock_quantity'] ?? 0) === 54), 'Variation aggregation must include its package conversion factor.');

$mock_products[100]->allow_backorders = true;
$backordered = DMS_Pricing_Service::preflight_order_items(array(
    array('product_id' => 100, 'quantity' => 40, 'unit_type' => 'piece', 'unit_price' => 1.5),
    array('product_id' => 100, 'quantity' => 40, 'unit_type' => 'piece', 'unit_price' => 1.5),
), $context);
expect_true(!is_wp_error($backordered), 'Existing WooCommerce backorder allowance must remain authoritative.');
$mock_products[100]->allow_backorders = false;

class MockOrderItemForStock {
    private $factor;
    public function __construct($factor) { $this->factor = $factor; }
    public function get_meta($key, $single = false) { return $key === '_dms_stock_factor' ? $this->factor : ''; }
}
expect_true(DMS_Pricing_Service::stock_reduction_quantity(2, null, new MockOrderItemForStock(12)) === 24.0, 'WooCommerce reduction must use converted base stock quantity.');
expect_true(DMS_Pricing_Service::stock_reduction_quantity(2, null, new MockOrderItemForStock(1)) === 2, 'Piece stock reduction must remain unchanged.');

$mock_product_meta[100]['_dms_stock_unit'] = 'sale_unit';
expect_true(
    DMS_Pricing_Service::stock_conversion_factor(100, $mock_products[100], 'package', array('package_pieces' => 12, 'piece_pieces' => 1)) === 1,
    'Explicit sale-unit stock products must preserve their existing stock definition.'
);
unset($mock_product_meta[100]['_dms_stock_unit']);

$stale = DMS_Pricing_Service::preflight_order_items(array(array(
    'product_id' => 100,
    'quantity' => 1,
    'unit_type' => 'piece',
    'unit_price' => 0.50,
)), $context);
expect_true(is_wp_error($stale), 'Client price mismatch must fail.');
expect_true(is_wp_error($stale) && $stale->get_error_code() === 'stale_price', 'Mismatch must use stale_price contract.');
expect_true((($stale->get_error_data()['status'] ?? 0) === 409), 'Stale price must return HTTP 409.');

$invalid_unit = DMS_Pricing_Service::preflight_order_items(array(array(
    'product_id' => 100,
    'quantity' => 1,
    'unit_type' => 'client_defined_unit',
    'unit_price' => 1.5,
)), $context);
expect_true(is_wp_error($invalid_unit), 'Unknown unit must fail rather than falling back.');

$invalid_variation = DMS_Pricing_Service::preflight_order_items(array(array(
    'product_id' => 100,
    'variation_id' => 100,
    'quantity' => 1,
    'unit_type' => 'piece',
    'unit_price' => 1.5,
)), $context);
expect_true(is_wp_error($invalid_variation), 'Invalid variation relationship must fail.');

$legacy_meta = DMS_Pricing_Service::legacy_pricing_meta(
    $mock_product_meta[100]['_dms_prices'],
    'vip',
    'usd'
);
expect_true(array_keys($legacy_meta) === array('vip'), 'Legacy metadata must expose only the authorized group.');
expect_true(($legacy_meta['vip']['usd_piece'] ?? 0) === 1.5, 'Legacy metadata must preserve the authorized currency price.');
expect_true(($legacy_meta['vip']['usd_pack'] ?? 0) === 15, 'Legacy metadata must preserve the authorized package price.');
expect_true(($legacy_meta['vip']['package_pieces_count'] ?? 0) === 12, 'Legacy metadata must preserve unit presentation compatibility.');
expect_true(!array_key_exists('syp_piece', $legacy_meta['vip'] ?? array()), 'Legacy metadata must not expose another currency.');
expect_true(strpos(json_encode($legacy_meta), '100') === false, 'Legacy metadata must not expose another group price.');

$guest_meta = DMS_Pricing_Service::legacy_pricing_meta(
    $mock_product_meta[100]['_dms_prices'],
    'default',
    'syp'
);
expect_true(array_keys($guest_meta) === array('default'), 'Guest metadata must remain scoped to the default group.');
expect_true(($guest_meta['default']['syp_piece'] ?? 0) === 100, 'Guest metadata must preserve the default SYP price.');
expect_true(!array_key_exists('usd_piece', $guest_meta['default'] ?? array()), 'Guest metadata must not expose USD prices.');

$catalog_source = file_get_contents(__DIR__ . '/../includes/api/catalog-logic.php');
expect_true(
    substr_count((string) $catalog_source, "'value' => dms_ecom_build_legacy_pricing_meta_payload") === 2,
    'Both V1 catalogue DTO paths must use the scoped pricing compatibility adapter.'
);
expect_true(
    strpos((string) $catalog_source, "'value' => \$dms_prices") === false,
    'V1 catalogue DTOs must never return the raw pricing matrix.'
);

$order_source = file_get_contents(__DIR__ . '/../includes/modules/orders/class-dms-order-service.php');
expect_true(strpos((string) $order_source, "'_dms_base_stock_quantity'") !== false, 'Order item must persist the converted base stock quantity.');
expect_true(strpos((string) $order_source, "set_quantity( \$resolved['quantity'] )") !== false, 'Displayed invoice quantity must remain the sale quantity.');

$bootstrap_source = file_get_contents(__DIR__ . '/../dms-ecom.php');
expect_true(strpos((string) $bootstrap_source, 'DMS_Pricing_Service::register_hooks();') !== false, 'Canonical WooCommerce stock hook must be registered.');

if (!empty($failures)) {
    foreach ($failures as $failure) fwrite(STDERR, "FAIL: {$failure}\n");
    exit(1);
}
echo "PASS: server-authoritative pricing regression suite\n";
exit(0);
