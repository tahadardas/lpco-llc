<?php
// Run: php tests/test-order-price-guard.php
define('ABSPATH', __DIR__);
function absint($v) { return abs((int) $v); }
class WP_Error { public function __construct(public $code = '', public $message = '', public $data = array()) {} }
$users = array(1 => array('B', ''), 2 => array('A+_$', 'usd'), 3 => array('', ''));
function add_action() {}
function add_filter() {}
function get_user_meta($id, $key) { global $users; return $users[$id]['dms_user_group' === $key ? 0 : 1]; }
function get_post_meta($id) {
    if (!empty($GLOBALS['matrix_override'])) return $GLOBALS['matrix_override'];
    return array(
        'B'    => array('syp_piece' => 100, 'usd_piece' => 0, 'package_pieces_count' => 20),
        'A+_$' => array('syp_piece' => 0, 'usd_piece' => 2.5, 'package_pieces_count' => 20),
    );
}
class P { public function get_status() { return 'publish'; } public function get_price() { return 0; } public function get_regular_price() { return 0; } public function get_parent_id() { return 0; } }
function wc_get_product($id) { return 7 === (int) $id ? new P() : null; }
// The real catalogue resolvers.
require __DIR__ . '/../includes/api/catalog-logic.php';
require __DIR__ . '/../includes/api/order-price-guard.php';

$n = 0;
function check($ok, $label) { global $n; $n++; if (!$ok) { echo "FAIL: $label\n"; exit(1); } }
function line($price, $type = 'piece') { return array(array('product_id' => 7, 'quantity' => 3, 'unit_type' => $type, 'unit_price' => $price, 'unit_pieces' => 999)); }

$r = lpco_dms_apply_server_prices(line(100), 1, 'SYP');
check(is_array($r) && 'syp' === $r['currency'] && 100.0 === $r['items'][0]['unit_price'], 'right price accepted');
check(1 === $r['items'][0]['unit_pieces'], 'device piece count ignored');
$r = lpco_dms_apply_server_prices(line(0.01), 1, 'SYP');
check($r instanceof WP_Error && 'stale_price' === $r->code && 409 === $r->data['status'], 'fake price refused');
$r = lpco_dms_apply_server_prices(line(2000, 'package'), 1, 'SYP');
check(is_array($r) && 20 === $r['items'][0]['unit_pieces'], 'package price is piece price times pieces');
check(lpco_dms_apply_server_prices(line(100, 'package'), 1, 'SYP') instanceof WP_Error, 'piece price cannot buy a package');
$r = lpco_dms_apply_server_prices(array(array('product_id' => 7, 'quantity' => 1, 'unit_type' => 'piece')), 1);
check(is_array($r) && 100.0 === $r['items'][0]['unit_price'], 'missing price filled from server');
$r = lpco_dms_apply_server_prices(line(2.5), 2, 'SYP');
check(is_array($r) && 'usd' === $r['currency'], 'dollar amounts are never labelled as pounds');
check(lpco_dms_apply_server_prices(line(100), 2, 'USD') instanceof WP_Error, "another group's price refused");
$r = lpco_dms_apply_server_prices(line(1), 3, 'SYP');
check($r instanceof WP_Error && 'stale_price' === $r->code, 'an account without a group cannot choose its price');
$r = lpco_dms_apply_server_prices(line(100), 3, 'SYP');
check(is_array($r), 'and pays what the catalogue shows it (first price row)');
$none = lpco_dms_apply_server_prices(line(5), 2, 'SYP');
check($none instanceof WP_Error, 'no price in either currency matches');
$r = lpco_dms_apply_server_prices(array(array('product_id' => 99, 'unit_price' => 1)), 1);
check($r instanceof WP_Error && 'invalid_order_items' === $r->code, 'a product the store no longer sells is refused');
// The app multiplies the group's own piece price by the group's own count, the
// catalogue takes the count from another row when there is no "default" one.
$matrix_override = array(
    'A+_$' => array('syp_piece' => 0, 'usd_piece' => 2.7, 'package_pieces_count' => 72),
    'B'    => array('syp_piece' => 432, 'usd_piece' => 0, 'package_pieces_count' => 71),
);
$r = lpco_dms_apply_server_prices(line(30672, 'package'), 1, 'SYP');
check(is_array($r) && 30672.0 === $r['items'][0]['unit_price'] && 71 === $r['items'][0]['unit_pieces'], "the app's package price of the own group is accepted");
$r = lpco_dms_apply_server_prices(line(31104, 'package'), 1, 'SYP');
check(is_array($r) && 72 === $r['items'][0]['unit_pieces'], "the catalogue's package price is accepted too");
check(lpco_dms_apply_server_prices(line(432, 'package'), 1, 'SYP') instanceof WP_Error, 'still no package for a piece price');
echo "order price guard: OK ($n checks)\n";
