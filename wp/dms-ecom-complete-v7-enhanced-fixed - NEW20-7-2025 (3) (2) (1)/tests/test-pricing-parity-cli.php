<?php
/** What the catalogue and the app show must be orderable. php tests/test-pricing-parity-cli.php */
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
    public function __construct($id, $parent_id = 0) { $this->id = $id; $this->parent_id = $parent_id; }
    public function get_parent_id() { return $this->parent_id; }
    public function get_price() { return '99'; }
    public function get_regular_price() { return '99'; }
    public function is_purchasable() { return true; }
    public function is_in_stock() { return true; }
    public function has_enough_stock($quantity) { return $quantity <= 50; }
}
$mock_products = array(100 => new MockProduct(100), 101 => new MockProduct(101, 100));
function wc_get_product($product_id) { global $mock_products; return $mock_products[$product_id] ?? false; }

require_once __DIR__ . '/../includes/modules/pricing/class-dms-pricing-service.php';

function check($cond, $label) { if (!$cond) { fwrite(STDERR, "FAIL: $label\n"); exit(1); } $GLOBALS['n'] = ($GLOBALS['n'] ?? 0) + 1; }
$mock_product_meta[100]['_dms_prices'] = array(
    'A+_$' => array('syp_piece' => 0, 'usd_piece' => 2.7, 'package_pieces_count' => 72),
    'B'    => array('syp_piece' => 432, 'usd_piece' => 0, 'package_pieces_count' => 71),
);
$mock_options['dms_price_categories'] = array('A+_$', 'B');
function order($price, $type, $group, $currency = 'syp', $requested = '') {
    $context = array('user_id' => 7, 'group' => $group, 'currency' => $currency);
    return DMS_Pricing_Service::preflight_for_currencies(array(array('product_id' => 100, 'quantity' => 1, 'unit_type' => $type, 'unit_price' => $price)), $context, $requested);
}
$r = order(30672, 'package', 'B');
check(!is_wp_error($r) && 71 === $r['items'][0]['unit_pieces'], "the app's package price of the own group");
$r = order(31104, 'package', 'B');
check(!is_wp_error($r) && 72 === $r['items'][0]['unit_pieces'], "the catalogue's package price");
check(is_wp_error(order(432, 'package', 'B')), 'not a package for a piece price');
$r = order(99 * 72, 'package', 'default');
check(!is_wp_error($r), 'an account without a price row orders what the catalogue shows');
$r = order(2.7, 'piece', 'A+_$', 'usd', 'syp');
check(!is_wp_error($r) && 'usd' === $r['currency'], 'a dollar account labelled SYP by the app is ordered in dollars');
$r = order(432, 'piece', 'B', 'syp', 'usd');
check(!is_wp_error($r) && 'syp' === $r['currency'], 'the account currency wins when the price matches it');
$r = order(0.01, 'piece', 'A+_$', 'usd', 'syp');
check(is_wp_error($r) && 'stale_price' === $r->get_error_code(), 'a fake price is refused');

echo "pricing parity: OK ({$GLOBALS['n']} checks)\n";
