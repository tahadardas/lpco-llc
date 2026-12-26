<?php
/** php tests/test-price-privacy.php */
define('ABSPATH', __DIR__);
$GLOBALS['user'] = 0; $GLOBALS['admin'] = false;
$GLOBALS['meta'] = array(1 => 'B', 2 => 'A+_$', 3 => 'default', 4 => '');
function add_filter() {}
function get_current_user_id() { return $GLOBALS['user']; }
function current_user_can() { return $GLOBALS['admin']; }
function get_user_meta($id) { return $GLOBALS['meta'][$id] ?? ''; }
class WP_REST_Request {
    public $p; private $route;
    function __construct($route, $p = array()) { $this->route = $route; $this->p = $p; }
    function get_route() { return $this->route; }
    function get_param($k) { return $this->p[$k] ?? null; }
    function set_param($k, $v) { $this->p[$k] = $v; }
}
class Res { private $d; function __construct($d) { $this->d = $d; } function get_data() { return $this->d; } function set_data($d) { $this->d = $d; } }
require __DIR__ . '/../includes/api/price-privacy.php';

function check($cond, $label) { if (!$cond) { fwrite(STDERR, "FAIL: $label\n"); exit(1); } $GLOBALS['n'] = ($GLOBALS['n'] ?? 0) + 1; }
function row($syp, $usd) { return array('syp_piece' => $syp, 'usd_piece' => $usd, 'syp_pack' => $syp * 10, 'price' => $syp, 'package_pieces_count' => 10, 'box_unit_name' => 'x', 'show_syp_piece' => true); }
function seen($user, $matrix, $route = '/dms/v1/products-plus') {
    $GLOBALS['user'] = $user;
    $res = new Res(array('data' => array(array('id' => 7, 'meta_data' => array(array('key' => '_dms_prices', 'value' => $matrix))))));
    $out = lpco_dms_hide_other_group_prices($res, null, new WP_REST_Request($route))->get_data();
    return $out['data'][0]['meta_data'][0]['value'];
}
$m = array('A+_$' => row(0, 3), 'A' => row(100, 0), 'B' => row(200, 0), 'C' => row(300, 0));
$presentation = array('package_pieces_count' => 10, 'box_unit_name' => 'x', 'show_syp_piece' => true);

$v = seen(1, $m);
check($v['B'] === $m['B'], 'own row is untouched');
check($v['A'] === $presentation && $v['C'] === $presentation && $v['A+_$'] === $presentation, 'other rows keep names and counts only');
check(array_keys($v) === array_keys($m), 'row order is kept');
$v = seen(0, $m);
check(count(array_filter($v, function ($r) use ($presentation) { return $r === $presentation; })) === 4, 'a visitor gets no price at all');
// The app falls back to default, A+_$, A, B, C for an account whose group has no row.
foreach (array(3, 4) as $uid) { $v = seen($uid, $m); check($v['A+_$'] === $m['A+_$'] && $v['B'] === $presentation, "account $uid keeps the row the app shows it"); }
$v = seen(1, array('default' => row(50, 1), 'A' => row(100, 0)));
check($v['default'] === row(50, 1) && $v['A'] === $presentation, 'default row is the fallback');
check(seen(1, $m, '/wc/v3/products') === $m, 'other namespaces are left alone');
$GLOBALS['admin'] = true; check(seen(1, $m) === $m, 'a shop manager sees everything'); $GLOBALS['admin'] = false;

function asked($user, $group) {
    $GLOBALS['user'] = $user;
    $r = new WP_REST_Request('/dms/v1/products-plus', array('user_group' => $group, 'currency' => 'usd'));
    lpco_dms_pin_price_group(null, null, $r);
    return $r->p['user_group'];
}
check('B' === asked(1, 'A+_$'), 'a customer cannot ask for another group');
check(null === asked(0, 'B'), 'a visitor cannot ask for a group');
$GLOBALS['admin'] = true; check('A' === asked(1, 'A'), 'a shop manager can'); $GLOBALS['admin'] = false;

echo "price privacy: OK ({$GLOBALS['n']} checks)\n";
