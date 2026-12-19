<?php
// Run: php tests/test-product-ordering-clauses.php
define('ABSPATH', __DIR__);
function add_filter() {}
function add_action() {}
function sanitize_key($v) { return strtolower(preg_replace('/[^a-z0-9_\-]/i', '', $v)); }
class WP_Query {
    public function __construct(private array $v = array()) {}
    public function get($k) { return $this->v[$k] ?? ''; }
}
$wpdb = new class {
    public $posts = 'wp_posts';
    public $postmeta = 'wp_postmeta';
    public function prepare($sql, $arg) { return str_replace('%s', "'" . addslashes($arg) . "'", $sql); }
};
require __DIR__ . '/../includes/product-ordering.php';

$n = 0;
function check($ok, $label) { global $n; $n++; if (!$ok) { echo "FAIL: $label\n"; exit(1); } }

$args = dms_apply_product_ordering_args(array('meta_query' => array('s' => array('key' => '_stock_status'))), '_dms_app_order_home');
check($args['meta_query'] === array('s' => array('key' => '_stock_status')), 'no order meta_query is added');
check(!isset(dms_apply_product_ordering_args(array(), '_x')['meta_query']), 'nothing added to empty args');
check(false === $args['suppress_filters'], 'get_posts keeps the ordering filter');

$run = function (array $orderby, string $core = 'core') {
    $q = new WP_Query(array('dms_order_meta_key' => '_dms_app_order_home', 'orderby' => $orderby));
    return dms_product_ordering_posts_clauses(array('join' => '', 'orderby' => $core), $q);
};
$manual = $run(array('dms_order_exists' => 'ASC', 'date' => 'DESC'));
check(false !== strpos($manual['join'], "meta_key = '_dms_app_order_home'"), 'join is limited to the order key');
check(0 === strpos($manual['orderby'], 'MIN(CASE WHEN'), 'manual order first, one value per product');
check('wp_posts.ID' === $manual['groupby'], 'a product with two order rows is listed once');
$stock = $run(array('stock_status' => 'ASC', 'dms_order_exists' => 'ASC'), 'wp_postmeta.meta_value ASC, wp_posts.post_date DESC');
check(0 === strpos($stock['orderby'], 'wp_postmeta.meta_value ASC, MIN(CASE WHEN'), 'stock first, then manual order');
check(false !== strpos($stock['join'], 'LEFT JOIN'), 'stock path joins the order key');
$date = $run(array('date' => 'DESC'));
check(!isset($date['groupby']), 'date sorting is not grouped');
check('' === $date['join'] && 'core' === $date['orderby'], 'date sorting is left alone');

echo "product ordering: OK ($n checks)\n";
