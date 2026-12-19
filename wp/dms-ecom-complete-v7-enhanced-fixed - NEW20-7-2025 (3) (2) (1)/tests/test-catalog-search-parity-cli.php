<?php
// Run: php tests/test-catalog-search-parity-cli.php
// The indexed search must cover what the unindexed search covers.
define('ABSPATH', __DIR__);
function absint($v) { return abs((int) $v); }
function add_action() {}
function add_filter() {}
function get_option() { return 1; }
function get_post_meta() { return ''; }
function get_post_field($field) { return array('post_name' => 'geometry-set', 'post_excerpt' => 'short <b>ruler</b>', 'post_content' => '<p>steel</p><p>compass</p>')[$field] ?? ''; }
function get_the_title() { return 'Geometry box'; }
function dms_ecom_catalog_search_meta_keys() { return array('_sku', 'ean'); }
$wpdb = new class {
    public $posts = 'wp_posts', $prefix = 'wp_', $rows = array(), $sql = '';
    public function replace($table, $row) { $this->rows[] = $row; }
    public function delete() {}
    public function insert() {}
    public function esc_like($v) { return $v; }
    public function prepare($sql, ...$a) { return preg_replace_callback('/%[sd]/', function ($m) use (&$a) { $v = array_shift($a); return '%s' === $m[0] ? "'{$v}'" : (int) $v; }, $sql); }
    public function get_col($sql) { $this->sql = $sql; return array('7'); }
};
require __DIR__ . '/../includes/modules/catalog/class-dms-catalog-read-model.php';

$n = 0;
function check($ok, $label) { global $n; $n++; if (!$ok) { echo "FAIL: $label\n"; exit(1); } }

$write = new ReflectionMethod('DMS_Catalog_Read_Model', 'replace_search_row');
$write->invoke(null, 7, new stdClass(), '2026-01-01 00:00:00', 't', 'i');
$text = $wpdb->rows[0]['search_normalized'];
check(false !== strpos($text, 'ruler'), 'excerpt is searchable');
check(false !== strpos($text, 'steel compass'), 'description is searchable, without tags and without joining words');

$long = str_repeat('word ', 30000);
check(strlen(DMS_Catalog_Read_Model::limit_search_text($long)) <= 60000, 'text fits the TEXT column');

check(array(7) === DMS_Catalog_Read_Model::search_product_ids('compass', 2000), 'returns ids');
check(false !== strpos($wpdb->sql, 'post_date_gmt DESC'), 'newest first, like the unindexed search');
check(false !== strpos($wpdb->sql, 'LIMIT 2000'), 'not cut at 500 results');
DMS_Catalog_Read_Model::search_product_ids('***', 20);
check(false === strpos($wpdb->sql, 'search_normalized LIKE'), 'punctuation alone does not match everything');
echo "catalog search parity: OK ($n checks)\n";
