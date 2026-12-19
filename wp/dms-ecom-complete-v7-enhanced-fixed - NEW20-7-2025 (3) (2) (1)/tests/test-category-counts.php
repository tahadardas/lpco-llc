<?php
// Run: php tests/test-category-counts.php
define('ABSPATH', __DIR__);
function add_filter() {}
function add_action() {}
function absint($v) { return abs((int) $v); }
function sanitize_key($v) { return strtolower(preg_replace('/[^a-z0-9_\-]/i', '', $v)); }
function taxonomy_exists() { return true; }
function get_term_children($id) { return 1 === $id ? array(2) : array(); }
$meta = array(12 => array('hide_in_app' => 'yes'), 13 => array('show_in_app' => '0'), 14 => array('visibility' => 'hidden'));
function get_post_meta($id, $key) { global $meta; return $meta[$id][$key] ?? ''; }
function has_term() { throw new Exception('per-product term lookups are not expected'); }
$wpdb = new class {
    public $term_taxonomy = 'tt', $term_relationships = 'tr', $posts = 'p', $terms = 't', $queries = 0;
    // Product 15 carries both exclude-from-* terms.
    public function get_col() { $this->queries++; return array('15'); }
    public function prepare($sql) { return $sql; }
    public function get_results() {
        $this->queries++;
        $rows = array();
        // Term 1 holds product 10; its child term 2 holds 10..16; term 3 only a hidden one.
        foreach (array(array(1, 10), array(2, 10), array(2, 11), array(2, 12), array(2, 13), array(2, 14), array(2, 15), array(2, 16), array(3, 12)) as $r) {
            $rows[] = (object) array('term_id' => (string) $r[0], 'ID' => (string) $r[1]);
        }
        return $rows;
    }
};
require __DIR__ . '/../includes/api/catalog-logic.php';

$n = 0;
function check($ok, $label) { global $n; $n++; if (!$ok) { echo "FAIL: $label\n"; exit(1); } }
// Visible in term 2: 10, 11 and 16.
check(3 === dms_ecom_get_visible_term_product_count('product_cat', 1, true), 'children included, shared product counted once, hidden skipped');
check(1 === dms_ecom_get_visible_term_product_count('product_cat', 1, false), 'without children');
check(3 === dms_ecom_get_visible_term_product_count('product_cat', 2, false), 'child term');
check(0 === dms_ecom_get_visible_term_product_count('product_cat', 3, true), 'only hidden products');
check(0 === dms_ecom_get_visible_term_product_count('product_cat', 99, true), 'empty term');
check(2 === $wpdb->queries, 'two queries for all terms');
echo "category counts: OK ($n checks)\n";
